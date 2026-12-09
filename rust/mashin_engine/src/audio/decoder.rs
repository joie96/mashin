//! Each encoded chunk is a complete FLAC or Ogg-Opus file with independent codec state.
//! Decoding is bounded to one declared chunk, including Opus pre-skip and end trimming.

use super::models::{AudioCodec, AudioFormat};
use crate::audio::buffer::EncodedChunk;
use crate::logging::Logger;
use ffmpeg_next as ffmpeg;
use sha2::{Digest, Sha256};
use std::io::Cursor;
use std::sync::{Arc, OnceLock};

static LOGGER: Logger = Logger::new(module_path!());
static FFMPEG_INITIALIZED: OnceLock<Result<(), String>> = OnceLock::new();

pub(crate) fn decode_chunk(
    chunk: &EncodedChunk,
    format: &AudioFormat,
) -> Result<Arc<[i32]>, String> {
    FFMPEG_INITIALIZED
        .get_or_init(|| {
            ffmpeg::init().map_err(|error| format!("FFmpeg initialization failed: {error:?}"))
        })
        .as_ref()
        .map_err(Clone::clone)?;
    format.validate()?;
    if chunk.payload_offset >= chunk.encoded_bytes.len() {
        return Err("encoded audio payload is empty or out of range".into());
    }
    if chunk.frame_count > format.sample_rate_hz as u64 || chunk.frame_count == 0 {
        return Err("invalid chunk frame count".into());
    }
    let samples = decode_audio(chunk, format).map_err(|(stage, error)| {
        let payload = chunk.payload();
        let avcodec_version = ffmpeg::codec::version();
        LOGGER.error(format_args!(
            "Audio chunk decode rejected: stream_id={} chunk_index={} first_frame={} \
             frame_count={} is_final={} codec={:?} rate_hz={} channels={} payload_bytes={} \
             payload_sha256={:x} libavcodec={}.{}.{} stage={stage}: {error}",
            chunk.stream_id,
            chunk.index,
            chunk.first_frame,
            chunk.frame_count,
            chunk.is_final,
            format.codec,
            format.sample_rate_hz,
            format.channels,
            payload.len(),
            Sha256::digest(payload),
            avcodec_version >> 16,
            (avcodec_version >> 8) & 0xff,
            avcodec_version & 0xff,
        ));
        format!("FFmpeg audio decode failed: {error}")
    })?;
    if samples.len() != chunk.frame_count as usize * format.channels as usize {
        return Err("decoded frame count differs from its header".into());
    }
    Ok(samples.into())
}

fn decode_audio(
    chunk: &EncodedChunk,
    format: &AudioFormat,
) -> Result<Vec<i32>, (&'static str, ffmpeg::Error)> {
    let io = ffmpeg::format::context::StreamIo::from_read_seek(Cursor::new(chunk.payload().to_vec()))
        .map_err(|error| ("create_input_io", error))?;
    let mut options = ffmpeg::Dictionary::new();
    options.set("format_whitelist", "flac,ogg");
    options.set("codec_whitelist", "flac,opus");
    options.set("err_detect", "crccheck+bitstream+explode");
    let mut input = ffmpeg::format::input_from_stream(io, None, Some(options))
        .map_err(|error| ("open_input", error))?;
    if input.nb_streams() != 1 {
        return Err(("validate_stream", ffmpeg::Error::InvalidData));
    }
    let stream = input
        .stream(0)
        .ok_or(("validate_stream", ffmpeg::Error::StreamNotFound))?;
    let parameters = stream.parameters();
    let expected_codec = match format.codec {
        AudioCodec::Flac => ffmpeg::codec::Id::FLAC,
        AudioCodec::Opus => ffmpeg::codec::Id::OPUS,
    };
    if parameters.id() != expected_codec
        || (format.codec == AudioCodec::Flac
            && unsafe { (*parameters.as_ptr()).bits_per_raw_sample } != 16)
    {
        return Err(("validate_codec", ffmpeg::Error::InvalidData));
    }
    let mut context = ffmpeg::codec::context::Context::from_parameters(parameters)
        .map_err(|error| ("create_decoder", error))?
        .decoder();
    context.set_packet_time_base(stream.time_base());
    context.check(ffmpeg::codec::decoder::Check::CRC | ffmpeg::codec::decoder::Check::EXPLODE);
    let mut decoder = context.audio().map_err(|error| ("open_decoder", error))?;
    if decoder.rate() != format.sample_rate_hz || decoder.channels() != u16::from(format.channels) {
        return Err(("validate_format", ffmpeg::Error::InvalidData));
    }
    let mut converter = ffmpeg::software::resampling::Context::get(
        decoder.format(),
        decoder.channel_layout(),
        decoder.rate(),
        ffmpeg::format::Sample::I32(ffmpeg::format::sample::Type::Packed),
        decoder.channel_layout(),
        decoder.rate(),
    )
    .map_err(|error| ("create_converter", error))?;
    let expected = chunk.frame_count as usize * usize::from(format.channels);
    let mut samples = Vec::with_capacity(expected);
    loop {
        let mut packet = ffmpeg::Packet::empty();
        match packet.read(&mut input) {
            Ok(()) => {
                if packet.stream() != 0 || packet.is_corrupt() {
                    return Err(("validate_packet", ffmpeg::Error::InvalidData));
                }
                decoder
                    .send_packet(&packet)
                    .map_err(|error| ("send_packet", error))?;
                receive_samples(&mut decoder, &mut converter, format, expected, &mut samples)
                    .map_err(|error| ("receive_samples", error))?;
            }
            Err(ffmpeg::Error::Eof) => break,
            Err(error) => return Err(("read_packet", error)),
        }
    }
    decoder.send_eof().map_err(|error| ("send_eof", error))?;
    receive_samples(&mut decoder, &mut converter, format, expected, &mut samples)
        .map_err(|error| ("drain_decoder", error))?;
    Ok(samples)
}

fn receive_samples(
    decoder: &mut ffmpeg::decoder::Audio,
    converter: &mut ffmpeg::software::resampling::Context,
    format: &AudioFormat,
    expected: usize,
    samples: &mut Vec<i32>,
) -> Result<(), ffmpeg::Error> {
    loop {
        let mut decoded = ffmpeg::frame::Audio::empty();
        match decoder.receive_frame(&mut decoded) {
            Ok(()) => {
                if decoded.samples() == 0 {
                    continue;
                }
                if decoded.rate() != format.sample_rate_hz
                    || decoded.channels() != u16::from(format.channels)
                    || decoded.format() != converter.input().format
                    || decoded.channel_layout() != converter.input().channel_layout
                    || samples.len() + decoded.samples() * usize::from(format.channels) > expected
                {
                    return Err(ffmpeg::Error::InvalidData);
                }
                let mut converted = ffmpeg::frame::Audio::empty();
                if converter.run(&decoded, &mut converted)?.is_some() {
                    return Err(ffmpeg::Error::InvalidData);
                }
                if converted.samples() > 0 {
                    samples.extend_from_slice(converted.plane::<i32>(0));
                }
            }
            Err(ffmpeg::Error::Eof) => return Ok(()),
            Err(ffmpeg::Error::Other { errno }) if errno == ffmpeg::error::EAGAIN => return Ok(()),
            Err(error) => return Err(error),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::audio::models::test_format;

    #[test]
    fn malformed_payload_fails_at_input_open_without_changing_reported_error() {
        let format = test_format();
        let chunk = EncodedChunk {
            stream_id: uuid::Uuid::new_v4(),
            index: 7,
            first_frame: 6 * u64::from(format.sample_rate_hz),
            frame_count: u64::from(format.sample_rate_hz),
            is_final: false,
            encoded_bytes: Arc::from(&b"headerinvalid audio"[..]),
            payload_offset: 6,
        };
        let (stage, error) = {
            let reported = decode_chunk(&chunk, &format).unwrap_err();
            let (stage, error) = decode_audio(&chunk, &format).unwrap_err();
            assert_eq!(reported, format!("FFmpeg audio decode failed: {error}"));
            (stage, error)
        };
        assert_eq!((stage, error), ("open_input", ffmpeg::Error::InvalidData));
    }
}
