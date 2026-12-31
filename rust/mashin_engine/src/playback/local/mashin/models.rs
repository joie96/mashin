//! Immutable V1 stream identities and formats shared by transport, cache, and decoder.

use crate::domain::identifiers::{PlayerId, QueueId, QueueItemId};
use crate::domain::settings::AudioProfileId;
use serde::{Deserialize, Serialize};
use uuid::Uuid;

pub(crate) const MAX_INTEGER: u64 = 9_007_199_254_740_991;
pub(crate) const HEADER_BYTES: usize = 41;
pub(crate) const MAX_PAYLOAD_BYTES: usize = 262_144;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum OutputState {
    Idle,
    Buffering,
    Playing,
    Paused,
    Ended,
    Error,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(crate) enum Container {
    Flac,
    Ogg,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(crate) enum Codec {
    Flac,
    Opus,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct OutputFormat {
    pub(crate) profile_id: AudioProfileId,
    pub(crate) container: Container,
    pub(crate) codec: Codec,
    pub(crate) sample_rate_hz: u32,
    pub(crate) bit_depth: Option<u8>,
    pub(crate) channels: u8,
    pub(crate) target_bitrate_bps: Option<u32>,
    pub(crate) uses_vbr: bool,
}

impl OutputFormat {
    // Protocol-specific profile validation stays at the receiver boundary.
    pub(crate) fn audio_format(&self) -> crate::audio::models::AudioFormat {
        crate::audio::models::AudioFormat {
            codec: match self.codec {
                Codec::Flac => crate::audio::models::AudioCodec::Flac,
                Codec::Opus => crate::audio::models::AudioCodec::Opus,
            },
            sample_rate_hz: self.sample_rate_hz,
            channels: self.channels,
            bit_depth: self.bit_depth,
        }
    }

    pub(crate) fn validate(&self) -> Result<(), String> {
        let valid = match self.profile_id {
            AudioProfileId::Flac => {
                self.container == Container::Flac
                    && self.codec == Codec::Flac
                    && matches!(self.sample_rate_hz, 44_100 | 48_000)
                    && self.bit_depth == Some(16)
                    && matches!(self.channels, 1 | 2)
                    && self.target_bitrate_bps.is_none()
                    && !self.uses_vbr
            }
            profile => {
                self.container == Container::Ogg
                    && self.codec == Codec::Opus
                    && self.sample_rate_hz == 48_000
                    && self.bit_depth.is_none()
                    && self.channels == 2
                    && self.target_bitrate_bps == profile.bitrate()
                    && self.uses_vbr
            }
        };
        if valid {
            Ok(())
        } else {
            Err("invalid Mashin output format".into())
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PlaybackIdentity {
    pub(crate) player_id: PlayerId,
    pub(crate) queue_id: QueueId,
    pub(crate) queue_item_id: QueueItemId,
    pub(crate) queue_session_id: String,
    pub(crate) playback_generation: u64,
    pub(crate) playback_instance_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct StreamDescriptor {
    #[serde(deserialize_with = "deserialize_stream_id")]
    pub(crate) stream_id: Uuid,
    pub(crate) playback: PlaybackIdentity,
    pub(crate) output_format: OutputFormat,
    pub(crate) media_start_position_millis: u64,
    pub(crate) duration_millis: Option<u64>,
}

impl StreamDescriptor {
    // The provider's start offset and the device's frame cursor share one media timeline.
    pub(crate) fn position_millis(&self, position_frame: u64) -> i64 {
        self.media_start_position_millis.saturating_add(
            position_frame.saturating_mul(1000) / u64::from(self.output_format.sample_rate_hz),
        ) as i64
    }

    pub(crate) fn validate(&self) -> Result<(), String> {
        self.output_format.validate()?;
        if self.stream_id.get_version_num() != 4
            || self.stream_id.get_variant() != uuid::Variant::RFC4122
            || self.playback.playback_generation > MAX_INTEGER
            || self.media_start_position_millis > MAX_INTEGER
            || self
                .duration_millis
                .is_some_and(|duration| duration > MAX_INTEGER)
            || self.playback.player_id.0.is_empty()
            || self.playback.queue_id.0.is_empty()
            || self.playback.queue_item_id.0.is_empty()
            || self.playback.queue_session_id.is_empty()
            || self.playback.playback_instance_id.is_empty()
        {
            return Err("invalid Mashin stream descriptor".into());
        }
        Ok(())
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct StreamCursor {
    #[serde(deserialize_with = "deserialize_stream_id")]
    pub(crate) stream_id: Uuid,
    pub(crate) next_chunk_index: u64,
}

fn deserialize_stream_id<'de, Deserializer: serde::Deserializer<'de>>(
    deserializer: Deserializer,
) -> Result<Uuid, Deserializer::Error> {
    let value = String::deserialize(deserializer)?;
    let identifier = Uuid::parse_str(&value).map_err(serde::de::Error::custom)?;
    if identifier.get_version_num() != 4
        || identifier.get_variant() != uuid::Variant::RFC4122
        || identifier.to_string() != value
    {
        return Err(serde::de::Error::custom(
            "Mashin requires a canonical UUIDv4",
        ));
    }
    Ok(identifier)
}

#[cfg(test)]
pub(crate) fn test_stream() -> StreamDescriptor {
    StreamDescriptor {
        stream_id: Uuid::new_v4(),
        playback: PlaybackIdentity {
            player_id: PlayerId("player".into()),
            queue_id: QueueId("queue".into()),
            queue_item_id: QueueItemId("item".into()),
            queue_session_id: "session".into(),
            playback_generation: 1,
            playback_instance_id: "instance".into(),
        },
        output_format: OutputFormat {
            profile_id: AudioProfileId::Flac,
            container: Container::Flac,
            codec: Codec::Flac,
            sample_rate_hz: 48000,
            bit_depth: Some(16),
            channels: 2,
            target_bitrate_bps: None,
            uses_vbr: false,
        },
        media_start_position_millis: 0,
        duration_millis: Some(180000),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_noncanonical_stream_identifiers() {
        let stream = test_stream();
        let mut payload = serde_json::to_value(&stream).unwrap();
        payload["stream_id"] = serde_json::json!(stream.stream_id.to_string().to_uppercase());
        assert!(serde_json::from_value::<StreamDescriptor>(payload).is_err());
    }
}
