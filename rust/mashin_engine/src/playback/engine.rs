//! Engine selection and canonical media-session state projection.

use super::local::playback::LocalPlayback;
use super::local::session::{AudioProfileChange, LocalSession};
use super::models::{PlaybackSessionConfiguration, PlaybackTarget};
use super::remote::playback::RemotePlayback;
use super::runtime::PeriodicWorker;
use super::start::{PlaybackStartRequest, StartKind};
use crate::application::events::{ApplicationEvent, EventPublisher};
use crate::domain::identifiers::QueueItemId;
use crate::domain::media::MediaItem;
use crate::playback::backend::PlaybackBackend;
use crate::playback::mode::PlaybackMode;
use crate::playback::models::{MediaSessionState, PlayerState, Queue};
use crate::playback::models::{QueueOption, RepeatMode};
use crate::playback::server::PlaybackConnection;
use crate::playback::server_target::ServerTargetConfiguration;
use rand::seq::SliceRandom;
use std::sync::{Arc, Mutex};

pub(crate) struct PlaybackSessionCheckpoint {
    target: Option<PlaybackTarget>,
    session: Option<Arc<LocalSession>>,
}

impl PlaybackSessionCheckpoint {
    #[cfg(test)]
    pub(crate) fn shares_local_session(&self, other: &Self) -> bool {
        match (&self.session, &other.session) {
            (Some(first), Some(second)) => Arc::ptr_eq(first, second),
            (None, None) => true,
            _ => false,
        }
    }
}

pub(crate) struct PlaybackEngine {
    event_publisher: EventPublisher,
    local: Arc<Mutex<LocalPlayback>>,
    remote: Arc<Mutex<RemotePlayback>>,
    worker: Option<PeriodicWorker>,
    runtime: Option<tokio::runtime::Handle>,
    retired_workers: Vec<tokio::task::JoinHandle<()>>,
    target: Option<PlaybackTarget>,
    media_selection_revision: u64,
    autoplay_revision: u64,
    pending_start: Option<PlaybackStartRequest>,
    has_pending_start_command: bool,
}

impl PlaybackEngine {
    // Construction and configuration; replacements are prepared before releasing the active session.
    pub(crate) fn new(event_publisher: EventPublisher) -> Self {
        Self {
            local: Arc::new(Mutex::new(LocalPlayback::new(event_publisher.clone()))),
            remote: Arc::new(Mutex::new(RemotePlayback::new(event_publisher.clone()))),
            event_publisher,
            worker: None,
            runtime: None,
            retired_workers: Vec::new(),
            target: None,
            media_selection_revision: 0,
            autoplay_revision: 0,
            pending_start: None,
            has_pending_start_command: false,
        }
    }

    pub(crate) fn configure_session(
        &mut self,
        configuration: PlaybackSessionConfiguration,
        connection: Arc<dyn PlaybackConnection>,
        runtime: &tokio::runtime::Handle,
    ) -> Result<(), String> {
        if matches!(&configuration.target, PlaybackTarget::Remote(player) if player.as_str().trim().is_empty())
        {
            return Err("Music Assistant remote player ID is required".into());
        }
        let session = self
            .local
            .lock()
            .map_err(|_| "local playback lock poisoned")?
            .prepare_session(&configuration.local, connection.clone(), runtime)?;
        self.install_session(session, configuration.target, connection)
    }

    // Lifecycle; cancellation precedes backend mutation, completion is joined outside state locks.
    pub(crate) fn restore_session(
        &mut self,
        checkpoint: PlaybackSessionCheckpoint,
        connection: Option<Arc<dyn PlaybackConnection>>,
    ) -> Result<(), String> {
        match (checkpoint.session, checkpoint.target) {
            (Some(session), Some(target)) => self.install_session(
                session,
                target,
                connection.ok_or("playback checkpoint requires its MA connection")?,
            ),
            (None, None) => {
                self.shutdown();
                Ok(())
            }
            _ => Err("incomplete playback checkpoint".into()),
        }
    }

    pub(crate) fn activate(&mut self) -> Result<(), String> {
        self.with_active_backend(|backend| backend.activate())?;
        if self.worker.is_none() {
            self.worker = Some(match self.active_mode() {
                PlaybackMode::Local => PeriodicWorker::for_backend(&self.local),
                PlaybackMode::Remote => PeriodicWorker::for_backend(&self.remote),
            });
        }
        Ok(())
    }

    pub(crate) fn deactivate(&mut self) {
        self.cancel_start();
        self.media_selection_revision = self.media_selection_revision.wrapping_add(1);
        self.retire_presentation_worker();
        self.with_active_backend(|backend| {
            backend.deactivate();
            Ok(())
        })
        .expect("active playback backend must remain accessible during deactivation");
    }

    pub(crate) fn shutdown(&mut self) {
        self.cancel_start();
        self.media_selection_revision = self.media_selection_revision.wrapping_add(1);
        self.retire_presentation_worker();
        self.local
            .lock()
            .expect("local playback lock poisoned")
            .shutdown();
        self.remote
            .lock()
            .expect("remote playback lock poisoned")
            .shutdown();
        self.target = None;
    }

    // Both targets retain stopped workers, including the mode no longer selected.
    pub(crate) fn take_retired_workers(&mut self) -> Vec<tokio::task::JoinHandle<()>> {
        let mut workers = std::mem::take(&mut self.retired_workers);
        workers.extend(
            self.local
                .lock()
                .unwrap_or_else(|error| error.into_inner())
                .take_retired_workers(),
        );
        workers.extend(
            self.remote
                .lock()
                .unwrap_or_else(|error| error.into_inner())
                .take_retired_workers(),
        );
        workers
    }

    // Queue commands.
    pub(crate) fn reserve_media_selection(&mut self) -> u64 {
        self.media_selection_revision = self.media_selection_revision.wrapping_add(1);
        self.media_selection_revision
    }

    pub(crate) fn queue_play_media(
        &mut self,
        mut media_items: Vec<MediaItem>,
        option: QueueOption,
        mut start_item: Option<usize>,
        mut shuffle: bool,
    ) -> Result<(), String> {
        if matches!(option, QueueOption::Play | QueueOption::Replace) {
            self.reserve_media_selection();
        }
        let is_starting =
            matches!(option, QueueOption::Play | QueueOption::Replace) && !media_items.is_empty();
        if is_starting {
            start_item = prepare_start_selection(&mut media_items, start_item, shuffle)?;
            shuffle = false;
        }
        if is_starting
            && self
                .pending_start
                .as_ref()
                .is_none_or(|request| !request.is_pending())
        {
            self.begin_start(StartKind::Media)?;
        } else if matches!(option, QueueOption::Play | QueueOption::Replace)
            && media_items.is_empty()
        {
            self.cancel_start();
        }
        if is_starting {
            self.set_requested_media(media_items[0].clone());
        }
        let result = self.with_active_backend(|engine| {
            engine.queue_play_media(media_items, option, start_item, shuffle)
        });
        if is_starting {
            if result.is_ok() {
                self.has_pending_start_command = true;
            } else {
                self.cancel_start();
            }
        }
        result
    }

    pub(crate) fn move_queue_item(
        &mut self,
        item_id: QueueItemId,
        position_shift: i32,
    ) -> Result<(), String> {
        self.with_active_backend(|engine| engine.move_queue_item(item_id, position_shift))
    }

    pub(crate) fn move_queue_item_to_end(&mut self, item_id: QueueItemId) -> Result<(), String> {
        self.with_active_backend(|engine| engine.move_queue_item_to_end(item_id))
    }

    pub(crate) fn delete_queue_items(&mut self, item_ids: Vec<QueueItemId>) -> Result<(), String> {
        self.with_active_backend(|engine| engine.delete_queue_items(item_ids))
    }

    pub(crate) fn select_queue_item(&mut self, item_id: QueueItemId) -> Result<(), String> {
        let media = self
            .queue()
            .items
            .iter()
            .find(|item| item.queue_item_id == item_id)
            .and_then(|item| item.media_item.clone());
        self.media_selection_revision = self.media_selection_revision.wrapping_add(1);
        self.begin_start(StartKind::Media)?;
        if let Some(media) = media {
            self.set_requested_media(media);
        }
        let result = self.with_active_backend(|engine| engine.select_queue_item(item_id));
        if result.is_ok() {
            self.has_pending_start_command = true;
        } else {
            self.cancel_start();
        }
        result
    }

    pub(crate) fn play_queue_index(&mut self, index: usize) -> Result<(), String> {
        let media = self
            .queue()
            .items
            .get(index)
            .and_then(|item| item.media_item.clone());
        self.media_selection_revision = self.media_selection_revision.wrapping_add(1);
        self.begin_start(StartKind::Media)?;
        if let Some(media) = media {
            self.set_requested_media(media);
        }
        let result = self.with_active_backend(|engine| engine.play_queue_index(index));
        if result.is_ok() {
            self.has_pending_start_command = true;
        } else {
            self.cancel_start();
        }
        result
    }

    // Playback transport.
    pub(crate) fn transport_play(&mut self) -> Result<(), String> {
        self.begin_start(StartKind::Resume)?;
        let result = self.with_active_backend(|engine| engine.transport_play());
        if result.is_ok() {
            self.has_pending_start_command = true;
        } else {
            self.cancel_start();
        }
        result
    }

    pub(crate) fn transport_pause(&mut self) -> Result<(), String> {
        self.cancel_start();
        self.with_active_backend(|engine| engine.transport_pause())
    }

    pub(crate) fn transport_stop(&mut self) {
        self.cancel_start();
        self.media_selection_revision = self.media_selection_revision.wrapping_add(1);
        let _ = self.with_active_backend(|engine| {
            engine.transport_stop();
            Ok(())
        });
    }

    pub(crate) fn transport_next(&mut self) -> Result<(), String> {
        self.with_active_backend(|engine| engine.transport_next())
    }

    pub(crate) fn transport_previous(&mut self) -> Result<(), String> {
        self.with_active_backend(|engine| engine.transport_previous())
    }

    pub(crate) fn transport_seek(&mut self, seconds: f64) -> Result<(), String> {
        self.with_active_backend(|engine| engine.transport_seek(seconds))
    }

    // Playback preferences and committed session settings.
    pub(crate) fn set_volume(&mut self, volume: u8) {
        let _ = self.with_active_backend(|engine| {
            engine.set_volume(volume);
            Ok(())
        });
    }

    pub(crate) fn set_muted(&mut self, muted: bool) {
        let _ = self.with_active_backend(|engine| {
            engine.set_muted(muted);
            Ok(())
        });
    }

    pub(crate) fn set_shuffle(&mut self, enabled: bool) {
        let _ = self.with_active_backend(|engine| {
            engine.set_shuffle(enabled);
            Ok(())
        });
    }

    pub(crate) fn set_repeat_mode(&mut self, mode: RepeatMode) {
        let _ = self.with_active_backend(|engine| {
            engine.set_repeat_mode(mode);
            Ok(())
        });
    }

    pub(crate) fn set_autoplay(&mut self, is_enabled: bool) {
        self.autoplay_revision = self.autoplay_revision.wrapping_add(1);
        let _ = self.with_active_backend(|engine| {
            engine.set_autoplay(is_enabled);
            Ok(())
        });
    }

    pub(crate) fn prepare_audio_profile_change(
        &self,
        profile: crate::domain::settings::AudioProfileId,
    ) -> Result<AudioProfileChange, String> {
        self.local
            .lock()
            .map_err(|_| "local playback lock poisoned")?
            .session()
            .as_ref()
            .map(|session| LocalSession::prepare_audio_profile_change(session, profile))
            .ok_or_else(|| "local session is not configured".into())
    }

    // Identity validation and application persistence commit atomically under the caller's lock.
    pub(crate) fn commit_audio_profile_change(
        &mut self,
        change: &AudioProfileChange,
        persist: impl FnOnce(crate::domain::settings::AudioProfileId) -> Result<(), String>,
    ) -> Result<(), String> {
        if !self
            .local
            .lock()
            .map_err(|_| "local playback lock poisoned")?
            .session()
            .as_ref()
            .is_some_and(|session| change.belongs_to(session))
        {
            return Err("session changed during profile request".into());
        }
        change.commit(persist)
    }

    pub(crate) fn take_pending_commands(
        &mut self,
    ) -> Result<Vec<crate::playback::backend::PlaybackCommand>, String> {
        let commands = self.with_active_backend(|engine| Ok(engine.take_pending_commands()))?;
        if !self.has_pending_start_command {
            return Ok(commands);
        }
        self.has_pending_start_command = false;
        let Some(request) = self.pending_start.take() else {
            return Ok(commands);
        };
        Ok(vec![Box::pin(async move {
            let result = tokio::time::timeout(std::time::Duration::from_secs(30), async move {
                for command in commands {
                    command.await?;
                }
                Ok(())
            })
            .await
            .unwrap_or_else(|_| Err("Playback start timed out".into()));
            request.complete(result.is_ok());
            result
        })])
    }

    // Publish intent before I/O while keeping the native/server state authoritative.
    pub(crate) fn begin_start(&mut self, kind: StartKind) -> Result<PlaybackStartRequest, String> {
        let (start, observation) = self.with_active_backend(|backend| {
            Ok((backend.start_presentation(), backend.start_observation()))
        })?;
        let request = PlaybackStartRequest::begin(start, kind, observation);
        self.pending_start = Some(request.clone());
        self.has_pending_start_command = false;
        self.event_publisher
            .publish(ApplicationEvent::PlayerStateChanged {
                player_state: self.player_state(),
            });
        Ok(request)
    }

    pub(crate) fn set_requested_media(&self, media: MediaItem) {
        if let Some(request) = &self.pending_start {
            request.set_requested_media(media);
            self.event_publisher
                .publish(ApplicationEvent::PlayerStateChanged {
                    player_state: self.player_state(),
                });
        }
    }

    pub(crate) fn cancel_start(&mut self) {
        self.pending_start = None;
        self.has_pending_start_command = false;
        let _ = self.with_active_backend(|backend| {
            backend
                .start_presentation()
                .lock()
                .expect("playback start lock poisoned")
                .cancel();
            Ok(())
        });
    }

    // Snapshots, request identity and checkpoints retaining native ownership for persistence rollback.
    pub(crate) fn autoplay_revision(&self) -> u64 {
        self.autoplay_revision
    }

    pub(crate) fn media_selection_revision(&self) -> u64 {
        self.media_selection_revision
    }

    pub(crate) fn active_mode(&self) -> PlaybackMode {
        match self.target {
            Some(PlaybackTarget::Remote(_)) => PlaybackMode::Remote,
            _ => PlaybackMode::Local,
        }
    }

    pub(crate) fn queue(&self) -> Queue {
        self.with_active_backend(|backend| Ok(backend.queue()))
            .expect("active playback backend must remain accessible for queue reads")
    }

    pub(crate) fn player_state(&self) -> PlayerState {
        let mut player_state = self
            .with_active_backend(|backend| Ok(backend.player_state()))
            .expect("active playback backend must remain accessible for state reads");
        player_state.active_mode = self.active_mode();
        player_state
    }

    pub(crate) fn media_session_state(&self) -> MediaSessionState {
        let mut state = self
            .with_active_backend(|backend| Ok(backend.media_session_state()))
            .expect("active playback backend must remain accessible for session reads");
        state.player_state.active_mode = self.active_mode();
        state
    }

    pub(crate) fn local_player_id(&self) -> Option<String> {
        self.local
            .lock()
            .expect("local playback lock poisoned")
            .registered_player_id()
    }

    pub(crate) fn checkpoint(&self) -> PlaybackSessionCheckpoint {
        PlaybackSessionCheckpoint {
            target: self.target.clone(),
            session: self
                .local
                .lock()
                .expect("local playback lock poisoned")
                .session(),
        }
    }

    // Session installation and fixed-backend dispatch; no extensible registry or erased ownership.
    fn retire_presentation_worker(&mut self) {
        if let Some(worker) = self.worker.take() {
            self.retired_workers.push(
                worker.shutdown(
                    self.runtime
                        .as_ref()
                        .expect("active presentation worker requires a configured runtime"),
                ),
            );
        }
    }

    fn install_session(
        &mut self,
        session: Arc<LocalSession>,
        target: PlaybackTarget,
        connection: Arc<dyn PlaybackConnection>,
    ) -> Result<(), String> {
        let runtime = session.runtime().clone();
        self.deactivate();
        self.runtime = Some(runtime.clone());
        {
            let mut local = self
                .local
                .lock()
                .map_err(|_| "local playback lock poisoned")?;
            if !local
                .session()
                .as_ref()
                .is_some_and(|current| Arc::ptr_eq(current, &session))
            {
                local.configure(session);
            }
        }
        match &target {
            PlaybackTarget::Local => {
                self.remote
                    .lock()
                    .map_err(|_| "remote playback lock poisoned")?
                    .shutdown();
            }
            PlaybackTarget::Remote(player_id) => {
                self.remote
                    .lock()
                    .map_err(|_| "remote playback lock poisoned")?
                    .configure(ServerTargetConfiguration {
                        player_id: player_id.clone(),
                        mode: PlaybackMode::Remote,
                        connection,
                        runtime,
                    })?;
            }
        }
        self.target = Some(target);
        self.activate()
    }

    fn with_active_backend<T>(
        &self,
        operation: impl FnOnce(&mut dyn PlaybackBackend) -> Result<T, String>,
    ) -> Result<T, String> {
        match self.active_mode() {
            PlaybackMode::Local => operation(
                &mut *self
                    .local
                    .lock()
                    .map_err(|_| "local playback lock poisoned")?,
            ),
            PlaybackMode::Remote => operation(
                &mut *self
                    .remote
                    .lock()
                    .map_err(|_| "remote playback lock poisoned")?,
            ),
        }
    }
}

impl Drop for PlaybackEngine {
    fn drop(&mut self) {
        self.shutdown();
    }
}

// Prepare once so the displayed selection and the pinned MA start are identical.
fn prepare_start_selection(
    media: &mut Vec<MediaItem>,
    start_item: Option<usize>,
    shuffle: bool,
) -> Result<Option<usize>, String> {
    let selected = start_item
        .map(|index| {
            media
                .get(index)
                .cloned()
                .ok_or_else(|| "start item is outside the media request".to_string())
        })
        .transpose()?;
    if shuffle {
        media.shuffle(&mut rand::rng());
    }
    if let Some(selected) = selected {
        let index = media
            .iter()
            .position(|item| item == &selected)
            .expect("selected media remains in the request");
        let selected = media.remove(index);
        media.insert(0, selected);
    }
    Ok(media.first().and_then(|item| {
        if matches!(item, MediaItem::Track(_)) {
            Some(0)
        } else {
            start_item
        }
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::data::music_assistant::connection::MusicAssistantConnection;

    use crate::domain::session::{AccessToken, MusicAssistantServerUrl};
    use crate::domain::settings::{
        LogLevelPreference, SelectedOutput, SessionConfig, ThemePreference,
    };
    use crate::playback::local::session::LocalSessionConfiguration;

    #[test]
    fn start_selection_preserves_track_taps_and_pins_the_selected_item() {
        let track = |id: &str| {
            serde_json::from_value::<MediaItem>(serde_json::json!({
                "media_type": "track", "item_id": id, "provider": "source", "name": id,
            }))
            .unwrap()
        };
        let mut media = vec![track("chosen"), track("following")];
        assert_eq!(
            prepare_start_selection(&mut media, None, false).unwrap(),
            Some(0)
        );
        assert_eq!(media[0], track("chosen"));
        assert_eq!(media[1], track("following"));
        for _ in 0..20 {
            let mut media = vec![track("before"), track("chosen"), track("following")];
            assert_eq!(
                prepare_start_selection(&mut media, Some(1), true).unwrap(),
                Some(0)
            );
            assert_eq!(media[0], track("chosen"));
            assert_eq!(media.len(), 3);
        }
        assert!(prepare_start_selection(&mut media, Some(2), false).is_err());
    }

    #[test]
    fn shuffle_start_selection_returns_the_first_of_the_once_shuffled_batch() {
        let mut media: Vec<MediaItem> = (0..10).map(|index| serde_json::from_value(serde_json::json!({
            "media_type": "track", "item_id": index.to_string(), "provider": "source", "name": "Track",
        })).unwrap()).collect();
        let original = media.clone();
        assert_eq!(
            prepare_start_selection(&mut media, None, true).unwrap(),
            Some(0)
        );
        assert_eq!(media.len(), original.len());
        assert!(original.iter().all(|item| media.contains(item)));
    }

    fn configuration() -> (PlaybackSessionConfiguration, Arc<dyn PlaybackConnection>) {
        let persisted = SessionConfig {
            music_assistant_url: MusicAssistantServerUrl("http://127.0.0.1:1".into()),
            access_token: Some(AccessToken("test-token".into())),
            user_id: None,
            username: "test".into(),
            selected_output: SelectedOutput::Local,
            local: crate::domain::settings::default_local_output("Mashin (Test)".into()),
            volume: 30,
            theme: Some(ThemePreference::Dark),
            accent_color: crate::domain::settings::AccentColorPreference::default(),
            log_level: LogLevelPreference::Info,
            selected_remote_player_ids: Vec::new(),
            preferred_provider: None,
        };
        let connection = Arc::new(
            MusicAssistantConnection::new(
                persisted.music_assistant_url.clone(),
                persisted.access_token.clone(),
            )
            .unwrap(),
        );
        (
            PlaybackSessionConfiguration {
                local: LocalSessionConfiguration {
                    device_id: persisted.local.device_id,
                    client_name: persisted.local.client_name,
                    cache_bytes: 1_048_576,
                    audio_profile: persisted.local.audio_profile,
                    volume: 30,
                },
                target: PlaybackTarget::Local,
            },
            connection,
        )
    }

    #[test]
    fn checkpoint_restores_native_identity_after_reconfiguration() {
        let runtime = tokio::runtime::Runtime::new().unwrap();
        let (mut configuration, hub) = configuration();
        let mut engine =
            PlaybackEngine::new(crate::application::events::EventPublisher::new(|_| {}));
        engine
            .configure_session(configuration.clone(), hub.clone(), runtime.handle())
            .unwrap();
        let local = engine.checkpoint();
        let checkpoint = engine.checkpoint();
        configuration.local.cache_bytes *= 2;
        engine
            .configure_session(configuration, hub.clone(), runtime.handle())
            .unwrap();
        assert!(!engine.checkpoint().shares_local_session(&local));
        engine.restore_session(checkpoint, Some(hub)).unwrap();
        assert!(engine.checkpoint().shares_local_session(&local));
        engine.shutdown();
        assert!(!engine.checkpoint().shares_local_session(&local));
    }
}
