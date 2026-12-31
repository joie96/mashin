//! Mashin commands and metadata are translated here, outside the native audio owner.

use super::models::{
    OutputState, StreamCursor, StreamDescriptor, HEADER_BYTES, MAX_INTEGER, MAX_PAYLOAD_BYTES,
};
use super::protocol::{ControlCommand, ProtocolError, ResumeState, Welcome};
use super::recovery::{RecoveryState, RecoveryTarget};
use crate::audio::buffer::EncodedChunk;
use crate::audio::models::{AudioCommand, AudioState, AudioStream};
use crate::audio::models::{AudioEvent, AudioSnapshot};
use crate::audio::pipeline::AudioPipeline;
use crate::domain::identifiers::{QueueId, QueueItemId};
use crate::logging::Logger;
use std::collections::HashMap;
use std::sync::Arc;
use tokio::sync::{broadcast, watch, Mutex};
use uuid::Uuid;

const LOGGER: Logger = Logger::new("mashin");

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct ReleasedPausedSelection {
    pub(crate) queue_id: QueueId,
    pub(crate) item_id: QueueItemId,
    pub(crate) position_millis: i64,
}

#[derive(Clone, Default)]
struct StreamMetadata {
    descriptors: HashMap<Uuid, StreamDescriptor>,
    released_paused_selection: Option<ReleasedPausedSelection>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct OutputSnapshot {
    pub(crate) resume: ResumeState,
    pub(crate) current: Option<StreamDescriptor>,
    pub(crate) prepared: Option<StreamDescriptor>,
    pub(crate) released_paused_selection: Option<ReleasedPausedSelection>,
    pub(crate) buffer_capacity: usize,
    pub(crate) buffered_duration_millis: u64,
    pub(crate) error: Option<ProtocolError>,
    pub(crate) audible_events: Vec<(u64, AudioEvent)>,
}

#[derive(Clone)]
pub(crate) struct MashinAudioAdapter {
    pipeline: AudioPipeline,
    metadata: Arc<std::sync::Mutex<StreamMetadata>>,
    commands: Arc<Mutex<()>>,
    last_media: Arc<std::sync::Mutex<Option<ControlCommand>>>,
    recovery: watch::Sender<RecoveryState>,
}

impl MashinAudioAdapter {
    // Only the pipeline owns CPAL, decoder state and encoded allocations.
    pub(crate) fn new(
        cache_bytes: usize,
        volume_percent: u8,
        is_muted: bool,
    ) -> Result<Self, String> {
        if cache_bytes < HEADER_BYTES + MAX_PAYLOAD_BYTES {
            return Err("invalid Mashin buffer budget".into());
        }
        Ok(Self {
            pipeline: AudioPipeline::new(cache_bytes, volume_percent, is_muted)?,
            metadata: Arc::new(std::sync::Mutex::new(StreamMetadata::default())),
            commands: Arc::new(Mutex::new(())),
            last_media: Arc::new(std::sync::Mutex::new(None)),
            recovery: watch::channel(RecoveryState::default()).0,
        })
    }

    // The session joins on a blocking executor after receiver/recovery have stopped.
    pub(crate) fn shutdown(&self) -> std::thread::Result<()> {
        self.pipeline.shutdown()
    }

    // Metadata must already exist when the worker publishes a newly accepted stream.
    pub(crate) async fn execute(&self, command: ControlCommand) -> Result<OutputSnapshot, String> {
        let _command = self.commands.lock().await;
        let target = self.recovery.borrow().target.clone();
        let replacement = match &command {
            ControlCommand::SetMedia {
                current: Some(stream),
                ..
            } if target.as_ref().is_some_and(|target| {
                stream.playback.queue_id == target.playback.queue_id
                    && stream.playback.queue_item_id == target.playback.queue_item_id
            }) =>
            {
                Some(stream.stream_id)
            }
            _ => None,
        };
        let replaces_playback = matches!(
            &command,
            ControlCommand::SetMedia { .. } | ControlCommand::Stop { .. }
        );
        let announcement = if let ControlCommand::SetMedia { media_revision, .. } = &command {
            let mut normalized = command.clone();
            if let ControlCommand::SetMedia { command_id, .. } = &mut normalized {
                *command_id = 0;
            }
            let previous = self
                .last_media
                .lock()
                .map_err(|_| "Mashin media lock poisoned")?;
            if previous.as_ref().is_some_and(|previous| matches!(previous, ControlCommand::SetMedia { media_revision: revision, .. } if revision == media_revision) && previous != &normalized) {
                return Err("Mashin media revision changed payload".into());
            }
            Some(normalized)
        } else {
            None
        };
        let mut descriptors = Vec::new();
        let audio = match command {
            ControlCommand::SetMedia {
                current,
                prepared,
                media_revision,
                initial_output_state,
                ..
            } => {
                if media_revision == 0 || media_revision > MAX_INTEGER {
                    return Err("invalid Mashin media revision".into());
                }
                for stream in current.iter().chain(prepared.iter()) {
                    stream.validate()?;
                    descriptors.push(stream.clone());
                }
                AudioCommand::SetMedia {
                    current: current.as_ref().map(audio_stream),
                    prepared: prepared.as_ref().map(audio_stream),
                    media_revision,
                    initial_output_state: match if target.as_ref().is_some_and(|target| {
                        target.is_paused
                            && current.as_ref().is_some_and(|stream| {
                                stream.playback.queue_id == target.playback.queue_id
                                    && stream.playback.queue_item_id
                                        == target.playback.queue_item_id
                            })
                    }) {
                        OutputState::Paused
                    } else {
                        initial_output_state
                    } {
                        OutputState::Playing => AudioState::Playing,
                        OutputState::Paused => AudioState::Paused,
                        _ => return Err("invalid Mashin initial output state".into()),
                    },
                }
            }
            ControlCommand::Play { stream_id, .. } => AudioCommand::Play { stream_id },
            ControlCommand::Pause { stream_id, .. } => AudioCommand::Pause { stream_id },
            ControlCommand::Stop { stream_id, .. } => AudioCommand::Stop { stream_id },
            ControlCommand::SetVolume { volume_percent, .. } => {
                AudioCommand::SetVolume { volume_percent }
            }
            ControlCommand::SetMute { is_muted, .. } => AudioCommand::SetMute { is_muted },
            ControlCommand::StateRequest { .. } => return Ok(self.snapshot()),
        };
        let previous = {
            let mut metadata = self
                .metadata
                .lock()
                .map_err(|_| "Mashin metadata lock poisoned")?;
            if descriptors.iter().any(|stream| {
                metadata
                    .descriptors
                    .get(&stream.stream_id)
                    .is_some_and(|previous| previous != stream)
            }) {
                return Err("Mashin stream metadata is immutable".into());
            }
            let previous = metadata.clone();
            for stream in descriptors {
                metadata.descriptors.insert(stream.stream_id, stream);
            }
            if replaces_playback {
                metadata.released_paused_selection = match &audio {
                    AudioCommand::Stop {
                        stream_id: Some(id),
                    } => released_paused_selection(&self.pipeline.snapshot(), &metadata, *id),
                    _ => None,
                };
            }
            previous
        };
        let changes_pause = matches!(
            audio,
            AudioCommand::Play { .. } | AudioCommand::Pause { .. }
        );
        if let Err(error) = self.pipeline.execute(audio).await {
            *self
                .metadata
                .lock()
                .map_err(|_| "Mashin metadata lock poisoned")? = previous;
            return Err(error);
        }
        if let Some(announcement) = announcement {
            *self
                .last_media
                .lock()
                .map_err(|_| "Mashin media lock poisoned")? = Some(announcement);
        }
        if replaces_playback {
            self.recovery.send_modify(|state| {
                if let Some(stream_id) = replacement {
                    state.replacement_stream_id = Some(stream_id);
                    state.revision = state.revision.wrapping_add(1);
                } else {
                    state.cancel();
                    state.is_stopped = self.pipeline.snapshot().current.is_none();
                    state.is_paused = None;
                }
            });
        } else if changes_pause {
            self.recovery.send_modify(|state| {
                state.is_paused =
                    Some(self.pipeline.snapshot().status.output_state == AudioState::Paused)
            });
        }
        let mut metadata = self
            .metadata
            .lock()
            .map_err(|_| "Mashin metadata lock poisoned")?;
        if replaces_playback && metadata.released_paused_selection.is_some() {
            LOGGER.debug("Provider stopped paused audio; retaining the resumable queue selection");
        }
        let snapshot = self.pipeline.snapshot();
        metadata.descriptors.retain(|id, _| {
            snapshot
                .current
                .as_ref()
                .is_some_and(|stream| stream.stream_id == *id)
                || snapshot
                    .prepared
                    .as_ref()
                    .is_some_and(|stream| stream.stream_id == *id)
        });
        Ok(project(snapshot, &metadata))
    }

    // Serialize against provider commands so an explicit app stop clears any retained selection.
    pub(crate) async fn execute_local(&self, command: AudioCommand) -> Result<(), String> {
        let _command = self.commands.lock().await;
        let is_stop = matches!(command, AudioCommand::Stop { .. });
        self.pipeline.execute(command).await?;
        if is_stop {
            *self
                .metadata
                .lock()
                .map_err(|_| "Mashin metadata lock poisoned")? = StreamMetadata::default();
        }
        Ok(())
    }

    // Rejection frees unusable audio without turning the user's intent into a local stop.
    pub(crate) async fn reject_retained_playback(&self) -> Result<(), String> {
        let _command = self.commands.lock().await;
        let mut target = RecoveryTarget::from_snapshot(&self.snapshot());
        self.recovery.send_modify(|state| {
            if !state.is_stopped {
                if let (Some(target), Some(is_paused)) = (&mut target, state.is_paused) {
                    target.is_paused = is_paused;
                }
                if state.target.is_none() {
                    state.retry_revision = state.retry_revision.wrapping_add(1);
                }
                if target.is_some() {
                    state.target = target;
                }
                state.replacement_stream_id = None;
                state.revision = state.revision.wrapping_add(1);
            }
        });
        self.pipeline
            .execute(AudioCommand::Stop { stream_id: None })
            .await?;
        self.metadata
            .lock()
            .map_err(|_| "Mashin metadata lock poisoned")?
            .descriptors
            .clear();
        Ok(())
    }

    // A replacement is recovered only when it has usable audio, not merely a media ACK.
    pub(crate) fn confirm_recovery(&self) {
        let snapshot = self.snapshot();
        self.recovery.send_if_modified(|state| {
            if state.replacement_stream_id.is_some()
                && state.replacement_stream_id == snapshot.resume.current_stream_id
                && (snapshot.resume.output_state == OutputState::Playing
                    || (snapshot.resume.output_state == OutputState::Paused
                        && snapshot.buffered_duration_millis > 0))
            {
                state.cancel();
                return true;
            }
            false
        });
    }

    // Invalidate queued requests synchronously, before a UI command's asynchronous execution.
    pub(crate) fn cancel_recovery(&self) {
        self.recovery.send_modify(RecoveryState::cancel);
    }

    pub(crate) fn recovery(&self) -> watch::Receiver<RecoveryState> {
        self.recovery.subscribe()
    }

    pub(crate) fn authorize_local_command(&self, command: &AudioCommand) -> bool {
        let has_recovery = self.recovery.borrow().target.is_some();
        match command {
            AudioCommand::Play { .. } => self.recovery.send_modify(|state| state.set_paused(false)),
            AudioCommand::Pause { .. } => self.recovery.send_modify(|state| state.set_paused(true)),
            AudioCommand::Stop { .. } => self.recovery.send_modify(|state| {
                state.cancel();
                state.is_stopped = true;
            }),
            AudioCommand::SetVolume { .. } | AudioCommand::SetMute { .. } => {}
            _ => self.cancel_recovery(),
        }
        has_recovery
            && self.pipeline.snapshot().current.is_none()
            && matches!(
                command,
                AudioCommand::Play { .. } | AudioCommand::Pause { .. }
            )
    }

    // Serialize local seeks against provider commands, retaining immutable descriptor provenance.
    pub(crate) async fn seek_cached(
        &self,
        stream_id: Uuid,
        position_millis: u64,
    ) -> Result<bool, String> {
        let _command = self.commands.lock().await;
        let snapshot = self.snapshot();
        let stream = snapshot
            .current
            .as_ref()
            .filter(|stream| stream.stream_id == stream_id)
            .ok_or("Mashin playback changed before local seek")?;
        if snapshot.resume.output_revision >= MAX_INTEGER {
            return Err("Mashin output revision exhausted".into());
        }
        let Some(position_frame) = seek_position_frame(stream, position_millis)? else {
            return Ok(false);
        };
        self.pipeline.seek_cached(stream_id, position_frame).await
    }

    pub(crate) async fn retain(&self, chunk: EncodedChunk) -> Result<OutputSnapshot, String> {
        self.pipeline.retain(chunk).await?;
        Ok(self.snapshot())
    }

    pub(crate) async fn reconcile(
        &self,
        welcome: Welcome,
        offered: &OutputSnapshot,
    ) -> Result<OutputSnapshot, String> {
        let _command = self.commands.lock().await;
        let mut snapshot = offered.clone();
        welcome.limits.validate()?;
        let mut profiles = welcome.audio_profiles.clone();
        profiles.sort_by_key(|profile| format!("{profile:?}"));
        profiles.dedup();
        if profiles.len() != 5
            || welcome.player_id.is_empty()
            || welcome.audio_binding_id.is_empty()
            || !matches!(
                welcome.desired_output_state,
                OutputState::Idle | OutputState::Playing | OutputState::Paused
            )
            || welcome.media_revision > MAX_INTEGER
        {
            return Err("invalid Mashin welcome".into());
        }
        if welcome.current_stream.as_ref().map(|state| &state.stream) != snapshot.current.as_ref() {
            return Err(format!(
                "Mashin current stream descriptor changed during handshake: client={:?}, server={:?}",
                snapshot.current.as_ref().map(|stream| stream.stream_id),
                welcome
                    .current_stream
                    .as_ref()
                    .map(|state| state.stream.stream_id),
            ));
        }
        if welcome.prepared_next.as_ref().map(|state| &state.stream) != snapshot.prepared.as_ref() {
            return Err(format!(
                "Mashin prepared stream descriptor changed during handshake: client={:?}, server={:?}",
                snapshot.prepared.as_ref().map(|stream| stream.stream_id),
                welcome
                    .prepared_next
                    .as_ref()
                    .map(|state| state.stream.stream_id),
            ));
        }
        if welcome.media_revision != snapshot.resume.media_revision {
            if snapshot.current.is_none()
                && snapshot.prepared.is_none()
                && snapshot.resume.output_state == OutputState::Idle
                && welcome.desired_output_state == OutputState::Idle
            {
                let reconciled = self
                    .pipeline
                    .reconcile_idle_revision(welcome.media_revision)
                    .await?;
                *self
                    .last_media
                    .lock()
                    .map_err(|_| "Mashin media lock poisoned")? = None;
                let metadata = self
                    .metadata
                    .lock()
                    .map_err(|_| "Mashin metadata lock poisoned")?;
                snapshot = project(reconciled, &metadata);
            } else {
                return Err(format!(
                    "Mashin media revision changed during handshake: client={}, server={}",
                    snapshot.resume.media_revision, welcome.media_revision,
                ));
            }
        }
        for state in welcome
            .current_stream
            .iter()
            .chain(welcome.prepared_next.iter())
        {
            state.stream.validate()?;
            let cursor = snapshot
                .resume
                .received_streams
                .iter()
                .find(|cursor| cursor.stream_id == state.stream.stream_id)
                .ok_or("Mashin stream cursor missing")?;
            if state.next_received_chunk_index != cursor.next_chunk_index
                || state.next_produced_chunk_index < cursor.next_chunk_index
                || state.next_produced_chunk_index > MAX_INTEGER
                || state
                    .final_frame_count
                    .is_some_and(|frames| frames > MAX_INTEGER)
            {
                return Err("Mashin server did not reconcile retained chunks".into());
            }
        }
        Ok(self.snapshot())
    }

    // Snapshots keep presentation metadata separate from the wire resume state.
    pub(crate) fn snapshot(&self) -> OutputSnapshot {
        let metadata = self.metadata.lock().expect("Mashin metadata lock poisoned");
        project(self.pipeline.snapshot(), &metadata)
    }
    pub(crate) fn subscribe(&self) -> broadcast::Receiver<AudioEvent> {
        self.pipeline.subscribe()
    }
}

// A provider Stop releases the paused stream (e.g. on MA's timeout), not its queue selection.
fn released_paused_selection(
    snapshot: &AudioSnapshot,
    metadata: &StreamMetadata,
    stream_id: Uuid,
) -> Option<ReleasedPausedSelection> {
    if snapshot.status.output_state != AudioState::Paused
        || snapshot.status.current_stream_id != Some(stream_id)
    {
        return None;
    }
    let stream = metadata.descriptors.get(&stream_id)?;
    Some(ReleasedPausedSelection {
        queue_id: stream.playback.queue_id.clone(),
        item_id: stream.playback.queue_item_id.clone(),
        position_millis: stream.position_millis(snapshot.status.position_frame),
    })
}

fn seek_position_frame(
    stream: &StreamDescriptor,
    position_millis: u64,
) -> Result<Option<u64>, String> {
    if position_millis % 1000 != 0 {
        return Err("Mashin cached seek must start at a whole second".into());
    }
    if stream
        .duration_millis
        .is_some_and(|duration| position_millis >= duration)
    {
        return Ok(None);
    }
    let Some(relative_millis) = position_millis.checked_sub(stream.media_start_position_millis)
    else {
        return Ok(None);
    };
    relative_millis
        .checked_mul(u64::from(stream.output_format.sample_rate_hz))
        .map(|frames| frames / 1000)
        .filter(|frames| *frames <= MAX_INTEGER)
        .map(Some)
        .ok_or_else(|| "Mashin seek position exhausted".into())
}

fn audio_stream(stream: &StreamDescriptor) -> AudioStream {
    AudioStream {
        stream_id: stream.stream_id,
        output_format: stream.output_format.audio_format(),
    }
}

// Device mutations retain internal revisions, but the wire revision belongs to a stream.
fn project(snapshot: AudioSnapshot, metadata: &StreamMetadata) -> OutputSnapshot {
    let state = snapshot.status;
    OutputSnapshot {
        released_paused_selection: if snapshot.current.is_none() {
            metadata.released_paused_selection.clone()
        } else {
            None
        },
        resume: ResumeState {
            activation: snapshot
                .activation
                .map(|activation| super::protocol::PreparedActivation {
                    previous_stream_id: activation.previous_stream_id,
                    stream_id: activation.stream_id,
                    media_revision: activation.media_revision,
                    previous_position_frame: activation.previous_position_frame,
                }),
            current_stream_id: state.current_stream_id,
            output_revision: if state.current_stream_id.is_some() {
                state.output_revision
            } else {
                0
            },
            output_state: match state.output_state {
                AudioState::Idle => OutputState::Idle,
                AudioState::Buffering => OutputState::Buffering,
                AudioState::Playing => OutputState::Playing,
                AudioState::Paused => OutputState::Paused,
                AudioState::Ended => OutputState::Ended,
                AudioState::Error => OutputState::Error,
            },
            position_frame: state.position_frame,
            volume_percent: state.volume_percent,
            is_muted: state.is_muted,
            media_revision: state.media_revision,
            received_streams: state
                .received_streams
                .into_iter()
                .map(|cursor| StreamCursor {
                    stream_id: cursor.stream_id,
                    next_chunk_index: cursor.next_chunk_index,
                })
                .collect(),
        },
        current: snapshot
            .current
            .and_then(|stream| metadata.descriptors.get(&stream.stream_id).cloned()),
        prepared: snapshot
            .prepared
            .and_then(|stream| metadata.descriptors.get(&stream.stream_id).cloned()),
        buffer_capacity: snapshot
            .buffer_capacity
            .saturating_sub(HEADER_BYTES)
            .min(MAX_PAYLOAD_BYTES),
        buffered_duration_millis: snapshot.buffered_duration_millis,
        error: snapshot.error.map(|message| ProtocolError {
            code: "media_unsupported".into(),
            message,
            is_retryable: false,
            retry_after_millis: None,
        }),
        audible_events: snapshot.audible_events,
    }
}

#[cfg(test)]
mod tests {
    use super::super::models::test_stream;
    use super::super::protocol::ProtocolLimits;
    use super::*;
    use crate::domain::settings::AudioProfileId;

    #[test]
    fn cached_seek_uses_descriptor_origin_and_bounds() {
        let mut stream = test_stream();
        stream.media_start_position_millis = 150_000;
        assert_eq!(seek_position_frame(&stream, 149_000).unwrap(), None);
        assert_eq!(seek_position_frame(&stream, 150_000).unwrap(), Some(0));
        assert_eq!(
            seek_position_frame(&stream, 160_000).unwrap(),
            Some(480_000)
        );
        assert_eq!(seek_position_frame(&stream, 180_000).unwrap(), None);
        assert!(seek_position_frame(&stream, 160_001).is_err());
        stream.output_format.sample_rate_hz = 44_100;
        assert_eq!(
            seek_position_frame(&stream, 160_000).unwrap(),
            Some(441_000)
        );
        stream.duration_millis = None;
        assert!(seek_position_frame(&stream, MAX_INTEGER / 1000 * 1000).is_err());
    }

    #[tokio::test]
    async fn cached_seek_miss_and_stale_identity_leave_output_unchanged() {
        let output = MashinAudioAdapter::new(1_048_576, 30, false).unwrap();
        let stream = test_stream();
        output
            .execute(ControlCommand::SetMedia {
                command_id: 1,
                current: Some(stream.clone()),
                prepared: None,
                media_revision: 1,
                initial_output_state: OutputState::Paused,
            })
            .await
            .unwrap();
        let before = output.snapshot();
        assert!(!output.seek_cached(stream.stream_id, 40_000).await.unwrap());
        assert_eq!(output.snapshot(), before);
        assert!(output.seek_cached(Uuid::new_v4(), 40_000).await.is_err());
        assert_eq!(output.snapshot(), before);
    }

    #[tokio::test]
    async fn accepted_audio_state_always_has_immutable_protocol_metadata() {
        let output = MashinAudioAdapter::new(1_048_576, 30, false).unwrap();
        let stream = test_stream();
        let accepted = output
            .execute(ControlCommand::SetMedia {
                command_id: 1,
                current: Some(stream.clone()),
                prepared: None,
                media_revision: 1,
                initial_output_state: OutputState::Paused,
            })
            .await
            .unwrap();
        assert_eq!(accepted.current, Some(stream.clone()));
        let mut changed = stream.clone();
        changed.playback.queue_item_id.0 = "different".into();
        assert!(output
            .execute(ControlCommand::SetMedia {
                command_id: 2,
                current: Some(changed),
                prepared: None,
                media_revision: 2,
                initial_output_state: OutputState::Paused,
            })
            .await
            .is_err());
        assert_eq!(output.snapshot(), accepted);
        assert_eq!(output.snapshot().current, Some(stream));
    }

    fn idle_welcome(media_revision: u64) -> Welcome {
        Welcome {
            player_id: "mashin-test".into(),
            provider_version: "1".into(),
            server_revision: "test".into(),
            limits: ProtocolLimits::default(),
            audio_profiles: AudioProfileId::ALL.to_vec(),
            selected_audio_profile: AudioProfileId::Flac,
            audio_binding_id: "test-binding".into(),
            current_stream: None,
            desired_output_state: OutputState::Idle,
            media_revision,
            prepared_next: None,
        }
    }
}
