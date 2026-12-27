//! Server-authoritative queue projection shared by local and remote playback adapters.
//! The worker owns snapshot ordering; callers can only issue MA commands or read snapshots.

use crate::domain::identifiers::{PlayerId, QueueId, QueueItemId};
use crate::logging::Logger;
use crate::playback::mode::PlaybackMode;
use crate::playback::models::PlayState;
use crate::playback::models::{MediaSessionState, PlaybackConnectionState, PlayerState, Queue};
use crate::playback::queue_projection::{QueueProjection, QueueSnapshotRequest};
use crate::playback::server::PlaybackServer;
use crate::playback::server::ServerEvent;
use crate::playback::server::{ServerPlayer, ServerQueue};
use std::sync::{Arc, Mutex};
use std::time::{Instant, SystemTime, UNIX_EPOCH};
use tokio::sync::{broadcast, Notify};
use tokio::task::JoinHandle;

static LOGGER: Logger = Logger::new(module_path!());

struct QueueState {
    projection: QueueProjection,
    player: Option<ServerPlayer>,
    position: Option<RemotePosition>,
    player_revision: u64,
    is_connected: bool,
    connection_revision: u64,
    is_mutating: bool,
}

struct QueueSnapshot {
    queue: Queue,
    player: ServerPlayer,
    position: Option<RemotePosition>,
    requested_at: Instant,
}

struct RemotePosition {
    item_id: QueueItemId,
    duration_millis: Option<i64>,
    seconds: f64,
    sampled_at: Instant,
    speed: f64,
    is_playing: bool,
}

impl RemotePosition {
    // Translate server wall time once, then advance only against the monotonic clock.
    fn from_queue(queue: &ServerQueue, now: Instant, unix_seconds: f64) -> Option<Self> {
        let item = queue.current_item.as_ref()?;
        let speed = queue
            .playback_speed
            .filter(|speed| speed.is_finite() && *speed > 0.0)
            .unwrap_or(1.0);
        let is_playing = queue.state == PlayState::Playing;
        let age = queue
            .elapsed_time_last_updated
            .filter(|timestamp| timestamp.is_finite() && *timestamp > 0.0)
            .filter(|_| is_playing)
            .map_or(0.0, |timestamp| (unix_seconds - timestamp).max(0.0));
        queue.elapsed_time.is_finite().then(|| Self {
            item_id: item.queue_item_id.clone(),
            duration_millis: item
                .duration
                .filter(|duration| *duration > 0)
                .map(|duration| i64::from(duration) * 1000),
            seconds: queue.elapsed_time.max(0.0) + age * speed,
            sampled_at: now,
            speed,
            is_playing,
        })
    }

    fn seek(&mut self, seconds: f64, now: Instant) {
        if seconds.is_finite() {
            self.seconds = seconds.max(0.0);
            self.sampled_at = now;
        }
    }

    fn freeze(&mut self, now: Instant) {
        self.seconds = self.seconds_at(now);
        self.sampled_at = now;
        self.is_playing = false;
    }

    fn seconds_at(&self, now: Instant) -> f64 {
        self.seconds
            + if self.is_playing {
                now.saturating_duration_since(self.sampled_at).as_secs_f64() * self.speed
            } else {
                0.0
            }
    }

    fn millis_at(&self, now: Instant, duration_millis: Option<i64>) -> i64 {
        let millis = (self.seconds_at(now) * 1000.0) as i64;
        duration_millis
            .filter(|duration| *duration > 0)
            .map_or(millis, |duration| millis.min(duration))
    }
}

pub(crate) struct QueueController {
    state: Arc<Mutex<QueueState>>,
    refresh_requested: Arc<Notify>,
    worker: Option<JoinHandle<()>>,
}

pub(crate) struct QueueMutation {
    state: Arc<Mutex<QueueState>>,
    refresh_requested: Arc<Notify>,
    connection_revision: u64,
    queue_id: QueueId,
}

impl QueueMutation {
    // Commands remain bound to the connection and queue selected when the batch began.
    pub(crate) fn check_connection(&self) -> Result<(), String> {
        let state = self.state.lock().map_err(|_| "queue state lock poisoned")?;
        if !state.is_connected
            || state.connection_revision != self.connection_revision
            || state.projection.queue().queue_id != self.queue_id
        {
            return Err("queue deletion interrupted by a connection or queue change".into());
        }
        Ok(())
    }

    pub(crate) fn queue_id(&self) -> &QueueId {
        &self.queue_id
    }
}

impl Drop for QueueMutation {
    // Cancellation and partial failures must also resume snapshot loading.
    fn drop(&mut self) {
        let mut state = self.state.lock().unwrap_or_else(|error| error.into_inner());
        state.is_mutating = false;
        state.projection.invalidate();
        self.refresh_requested.notify_one();
    }
}

impl QueueController {
    // Construction and native lifetime.
    pub(crate) fn new(
        runtime: &tokio::runtime::Handle,
        client: Arc<dyn PlaybackServer>,
        events: broadcast::Receiver<ServerEvent>,
        player_id: PlayerId,
        mode: PlaybackMode,
        is_connected: bool,
    ) -> Self {
        let state = Arc::new(Mutex::new(QueueState {
            projection: QueueProjection::new(QueueId(player_id.0.clone())),
            player: None,
            position: None,
            player_revision: 0,
            is_connected,
            connection_revision: 0,
            is_mutating: false,
        }));
        let refresh_requested = Arc::new(Notify::new());
        let worker = runtime.spawn(run_projection(
            client,
            events,
            player_id,
            mode,
            state.clone(),
            refresh_requested.clone(),
        ));
        Self {
            state,
            refresh_requested,
            worker: Some(worker),
        }
    }

    // The target retains the handle until the application joins outside playback locks.
    pub(crate) fn shutdown(mut self) -> JoinHandle<()> {
        self.stop_worker()
            .expect("queue worker is owned until shutdown")
    }

    // Batch mutations defer server snapshots without changing local playback authority.
    pub(crate) fn begin_mutation(&self) -> Result<QueueMutation, String> {
        let mut state = self.state.lock().map_err(|_| "queue state lock poisoned")?;
        if !state.is_connected || !state.projection.is_synchronized() || state.is_mutating {
            return Err("remote queue is synchronizing".into());
        }
        let mutation = QueueMutation {
            state: self.state.clone(),
            refresh_requested: self.refresh_requested.clone(),
            connection_revision: state.connection_revision,
            queue_id: state.projection.queue().queue_id.clone(),
        };
        state.is_mutating = true;
        state.projection.invalidate();
        Ok(mutation)
    }

    // Deferred media requests must not outlive their playback connection.
    pub(crate) fn guard_media_request(
        &self,
    ) -> Result<impl Fn() -> Result<(), String> + use<>, String> {
        let state = self.state.clone();
        let connection_revision = {
            let state = state.lock().map_err(|_| "queue state lock poisoned")?;
            if !state.is_connected || state.is_mutating {
                return Err("remote queue is not ready for a media request".into());
            }
            state.connection_revision
        };
        Ok(move || {
            let state = state.lock().map_err(|_| "queue state lock poisoned")?;
            if !state.is_connected
                || state.is_mutating
                || state.connection_revision != connection_revision
            {
                return Err("remote queue changed before the media request was sent".into());
            }
            Ok(())
        })
    }

    // Read-only projections.
    pub(crate) fn queue(&self) -> Queue {
        self.state
            .lock()
            .unwrap_or_else(|error| error.into_inner())
            .projection
            .queue()
            .clone()
    }

    pub(crate) fn remote_player_state(&self) -> PlayerState {
        let state = self.state.lock().unwrap_or_else(|error| error.into_inner());
        project_remote_player(&state)
    }

    pub(crate) fn local_bootstrap_snapshot(&self) -> Option<MediaSessionState> {
        let state = self.state.lock().unwrap_or_else(|error| error.into_inner());
        (state.is_connected && state.projection.is_synchronized())
            .then(|| project_local_bootstrap(&state))
    }

    pub(crate) fn is_synchronized(&self) -> bool {
        self.state
            .lock()
            .unwrap_or_else(|error| error.into_inner())
            .projection
            .is_synchronized()
    }

    pub(crate) fn revision(&self) -> (QueueSnapshotRequest, bool) {
        let state = self.state.lock().unwrap_or_else(|error| error.into_inner());
        (
            state.projection.begin_snapshot(),
            state.projection.is_synchronized(),
        )
    }

    // Invalidate outstanding mutations before requesting worker cancellation.
    fn stop_worker(&mut self) -> Option<JoinHandle<()>> {
        let worker = self.worker.take()?;
        let mut state = self.state.lock().unwrap_or_else(|error| error.into_inner());
        state.is_connected = false;
        state.connection_revision = state.connection_revision.wrapping_add(1);
        state.projection.invalidate();
        worker.abort();
        Some(worker)
    }
}

impl Drop for QueueController {
    fn drop(&mut self) {
        self.stop_worker();
    }
}

// Events continue to invalidate the request while pagination is in flight.
async fn run_projection(
    client: Arc<dyn PlaybackServer>,
    mut events: broadcast::Receiver<ServerEvent>,
    player_id: PlayerId,
    mode: PlaybackMode,
    state: Arc<Mutex<QueueState>>,
    refresh_requested: Arc<Notify>,
) {
    let mut snapshot: Option<
        futures_util::future::BoxFuture<
            'static,
            (QueueSnapshotRequest, u64, Result<QueueSnapshot, String>),
        >,
    > = None;
    let mut retry_at = tokio::time::Instant::now();
    let mut last_snapshot_error = None;
    loop {
        let should_refresh = {
            let state = state.lock().unwrap_or_else(|error| error.into_inner());
            state.is_connected && !state.is_mutating && !state.projection.is_synchronized()
        };
        if snapshot.is_none() && should_refresh && tokio::time::Instant::now() >= retry_at {
            let (request, player_revision) = {
                let state = state.lock().unwrap_or_else(|error| error.into_inner());
                (state.projection.begin_snapshot(), state.player_revision)
            };
            let client = client.clone();
            let player_id = player_id.clone();
            snapshot = Some(Box::pin(async move {
                (
                    request,
                    player_revision,
                    load_snapshot(client.as_ref(), &player_id, mode).await,
                )
            }));
        }
        tokio::select! {
            biased;
            event = events.recv() => {
                let mut state = state.lock().unwrap_or_else(|error| error.into_inner());
                match event {
                    Ok(ServerEvent::Connected) => {
                        state.connection_revision += 1;
                        state.is_connected = true;
                        state.projection.invalidate();
                    }
                    Ok(ServerEvent::Disconnected) => {
                        state.connection_revision += 1;
                        state.is_connected = false;
                        if let Some(position) = state.position.as_mut() { position.freeze(Instant::now()); }
                        state.projection.invalidate();
                    }
                    Ok(ServerEvent::QueueRemoved(queue_id))
                        if queue_id == state.projection.queue().queue_id => {
                            state.position = None;
                            state.projection.invalidate();
                        }
                    Ok(ServerEvent::QueueItemsUpdated(queue_id))
                        if queue_id == state.projection.queue().queue_id => state.projection.invalidate(),
                    Ok(ServerEvent::QueueUpdated(queue))
                        if queue.queue_id == state.projection.queue().queue_id => {
                            if mode == PlaybackMode::Remote && state.is_connected {
                                state.position = observe_position(&queue);
                            }
                            state.projection.invalidate();
                        }
                    Ok(ServerEvent::PlayerUpdated(player)) if player.player_id == player_id => {
                        state.player_revision += 1;
                        let has_changed_source = state.player.as_ref().map(|previous| &previous.active_source) != Some(&player.active_source);
                        if has_changed_source && state.player.is_some() {
                            state.position = None;
                        }
                        state.player = Some(player);
                        if has_changed_source {
                            state.projection.invalidate();
                        }
                    }
                    Ok(ServerEvent::PlayerRemoved(removed)) if removed == player_id => {
                        state.player_revision += 1;
                        state.player = None;
                        state.position = None;
                        state.projection.invalidate();
                    }
                    Ok(ServerEvent::QueueTimeUpdated { queue_id, elapsed_seconds })
                        if queue_id == state.projection.queue().queue_id => {
                            if mode == PlaybackMode::Local {
                                state.player_revision += 1;
                                if let Some(player) = state.player.as_mut() { player.elapsed_time = Some(elapsed_seconds); }
                            } else if state.is_connected {
                                if let Some(position) = state.position.as_mut() { position.seek(elapsed_seconds, Instant::now()); }
                            }
                        }
                    Err(broadcast::error::RecvError::Lagged(_)) => {
                        state.connection_revision += 1;
                        if let Some(position) = state.position.as_mut() { position.freeze(Instant::now()); }
                        state.projection.invalidate();
                    }
                    Err(broadcast::error::RecvError::Closed) => {
                        state.connection_revision += 1;
                        state.is_connected = false;
                        if let Some(position) = state.position.as_mut() { position.freeze(Instant::now()); }
                        state.projection.invalidate();
                        break;
                    }
                    _ => {}
                }
            }
            result = async { snapshot.as_mut().unwrap().await }, if snapshot.is_some() => {
                snapshot = None;
                match result {
                    (request, player_revision, Ok(response)) => {
                        last_snapshot_error = None;
                        let mut state = state.lock().unwrap_or_else(|error| error.into_inner());
                        if !state.is_connected || request != state.projection.begin_snapshot() {
                            continue;
                        }
                        if response.queue.queue_id != state.projection.queue().queue_id {
                            state.position = None;
                            state.projection.select_queue(response.queue.queue_id.clone());
                        } else if state.is_connected && state.projection.apply_snapshot(request, response.queue) {
                            if state.position.as_ref().is_none_or(|current| {
                                response.requested_at >= current.sampled_at
                            }) {
                                state.position = response.position;
                            }
                            if state.player_revision == player_revision {
                                state.player = Some(response.player);
                            }
                        }
                    }
                    (_, _, Err(error)) => {
                        if last_snapshot_error.as_ref() != Some(&error) {
                            LOGGER.warn(format!("Queue snapshot failed: {error}"));
                            last_snapshot_error = Some(error);
                        }
                        retry_at = tokio::time::Instant::now() + std::time::Duration::from_secs(2);
                    }
                }
            }
            _ = tokio::time::sleep_until(retry_at), if snapshot.is_none() && should_refresh => {}
            _ = refresh_requested.notified() => {}
        }
    }
}

async fn load_snapshot(
    client: &dyn PlaybackServer,
    player_id: &PlayerId,
    mode: PlaybackMode,
) -> Result<QueueSnapshot, String> {
    let requested_at = Instant::now();
    let metadata = client.get_active_queue(player_id).await?;
    let metadata = metadata.ok_or_else(|| "MA player has no active queue".to_string())?;
    let position = (mode == PlaybackMode::Remote)
        .then(|| observe_position(&metadata))
        .flatten();
    let player = client.get_player(player_id).await?;
    let mut items = Vec::new();
    loop {
        let page = client
            .get_queue_items(&metadata.queue_id.0, 500, items.len() as u32)
            .await?;
        let has_more = page.len() == 500;
        items.extend(page);
        if !has_more {
            break;
        }
    }
    Ok(QueueSnapshot {
        queue: Queue {
            queue_id: metadata.queue_id,
            items,
            current_index: metadata.current_index,
            shuffle_enabled: metadata.shuffle_enabled,
            repeat_mode: metadata.repeat_mode,
            autoplay_enabled: metadata.autoplay_enabled,
        },
        player,
        position,
        requested_at,
    })
}

fn observe_position(queue: &ServerQueue) -> Option<RemotePosition> {
    let unix_seconds = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0.0, |age| age.as_secs_f64());
    RemotePosition::from_queue(queue, Instant::now(), unix_seconds)
}

fn project_local_bootstrap(state: &QueueState) -> MediaSessionState {
    MediaSessionState {
        queue: state.projection.queue().clone(),
        player_state: PlayerState {
            active_mode: PlaybackMode::Local,
            position_millis: raw_position_millis(state.player.as_ref()),
            ..PlayerState::default()
        },
    }
}

fn raw_position_millis(player: Option<&ServerPlayer>) -> Option<i64> {
    player
        .and_then(|player| player.elapsed_time)
        .filter(|seconds| seconds.is_finite())
        .map(|seconds| (seconds.max(0.0) * 1000.0) as i64)
}

fn project_remote_player(state: &QueueState) -> PlayerState {
    let mut result = PlayerState {
        active_mode: PlaybackMode::Remote,
        connection_state: if state.is_connected {
            PlaybackConnectionState::Online
        } else {
            PlaybackConnectionState::Reconnecting
        },
        current_index: state.projection.queue().current_index,
        ..PlayerState::default()
    };
    if let Some(player) = &state.player {
        result.playback_state = player.playback_state;
        result.volume = player.volume_level.unwrap_or(0);
        result.muted = player.volume_muted.unwrap_or(false);
        if let Some(media) = &player.current_media {
            result.current_queue_item_id = media.queue_item_id.clone();
            result.duration_millis = media
                .duration
                .filter(|seconds| seconds.is_finite() && *seconds >= 0.0)
                .map(|seconds| (seconds * 1000.0) as i64);
        }
        if let Some(position) = &state.position {
            if result.current_queue_item_id.as_ref() != Some(&position.item_id) {
                result.duration_millis = None;
            }
            result.current_queue_item_id = Some(position.item_id.clone());
            result.duration_millis = position.duration_millis.or(result.duration_millis);
            result.position_millis = Some(position.millis_at(Instant::now(), result.duration_millis));
        } else {
            result.position_millis = raw_position_millis(Some(player));
        }
    } else {
        result.playback_state = PlayState::Uninitialized;
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn media_request_guard_allows_refresh_but_rejects_connection_changes() {
        let controller = QueueController {
            state: Arc::new(Mutex::new(QueueState {
                projection: QueueProjection::new(QueueId("player".into())),
                player: None,
                position: None,
                player_revision: 0,
                is_connected: true,
                connection_revision: 0,
                is_mutating: false,
            })),
            refresh_requested: Arc::new(Notify::new()),
            worker: None,
        };

        assert!(!controller.is_synchronized());
        assert!(controller.begin_mutation().is_err());
        let check_request = controller.guard_media_request().unwrap();
        assert!(check_request().is_ok());

        controller.state.lock().unwrap().connection_revision += 1;
        assert!(check_request().is_err());
        controller.state.lock().unwrap().is_mutating = true;
        assert!(controller.guard_media_request().is_err());
    }

    #[test]
    fn local_bootstrap_keeps_raw_player_position() {
        let state = QueueState {
            projection: QueueProjection::new(QueueId("player".into())),
            player: Some(serde_json::from_value(serde_json::json!({
                "player_id": "player",
                "elapsed_time": 12.5
            })).unwrap()),
            position: RemotePosition::from_queue(
                &timed_queue("paused", "first", 21.0),
                Instant::now(),
                100.0,
            ),
            player_revision: 0,
            is_connected: true,
            connection_revision: 0,
            is_mutating: false,
        };
        assert_eq!(project_remote_player(&state).position_millis, Some(21_000));
        assert_eq!(project_local_bootstrap(&state).player_state.position_millis, Some(12_500));
    }

    fn timed_queue(state: &str, item_id: &str, elapsed_time: f64) -> ServerQueue {
        let queue: crate::data::music_assistant::dto::queue::MusicAssistantQueue =
            serde_json::from_value(serde_json::json!({
                "queue_id": "remote",
                "state": state,
                "elapsed_time": elapsed_time,
                "elapsed_time_last_updated": 98.0,
                "playback_speed": 1.5,
                "current_item": {
                    "queue_id": "remote",
                    "queue_item_id": item_id,
                    "name": item_id,
                    "duration": 30
                }
            }))
            .unwrap();
        queue.into()
    }

    #[test]
    fn remote_position_advances_without_events_and_rebases_on_seek() {
        let queue = timed_queue("playing", "first", 12.0);
        let now = Instant::now();
        let mut position = RemotePosition::from_queue(&queue, now, 100.0).unwrap();
        assert_eq!(position.seconds_at(now), 15.0);
        let seek_at = now + Duration::from_secs(2);
        assert_eq!(position.seconds_at(seek_at), 18.0);
        position.seek(4.0, seek_at);
        let disconnect_at = seek_at + Duration::from_secs(2);
        position.freeze(disconnect_at);
        assert_eq!(
            position.seconds_at(disconnect_at + Duration::from_secs(5)),
            7.0
        );
    }

    #[test]
    fn remote_position_honors_pause_track_changes_and_duration() {
        let now = Instant::now();
        let later = now + Duration::from_secs(5);
        let paused =
            RemotePosition::from_queue(&timed_queue("paused", "first", 22.0), now, 100.0)
                .unwrap();
        assert_eq!(paused.seconds_at(later), 22.0);
        let next =
            RemotePosition::from_queue(&timed_queue("playing", "second", 0.0), now, 98.0)
                .unwrap();
        assert_ne!(paused.item_id, next.item_id);
        assert_eq!(next.seconds_at(now), 0.0);
        assert_eq!(next.millis_at(later, next.duration_millis), 7_500);
        assert_eq!(
            next.millis_at(later + Duration::from_secs(60), next.duration_millis),
            30_000
        );
    }
}
