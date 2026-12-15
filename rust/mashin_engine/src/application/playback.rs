//! Application playback commands preserve backend ownership and publish only changed projections.

use crate::application::events::ApplicationEvent;
use crate::application::{errors::ApplicationError, Application};
use crate::domain::media::{MediaItem, Track};
use crate::playback::engine::PlaybackEngine;
use crate::playback::models::{QueueOption, RepeatMode};
use crate::playback::models::{MediaSessionState, PlayerState, Queue};

pub(crate) fn collect_media_session_events(
    state: MediaSessionState,
    queue_before: Queue,
    player_state_before: PlayerState,
) -> Vec<ApplicationEvent> {
    let mut events = Vec::with_capacity(2);
    if !state.queue.has_same_structure_as(&queue_before) {
        events.push(ApplicationEvent::QueueChanged { queue: state.queue });
    }
    if state.player_state != player_state_before {
        events.push(ApplicationEvent::PlayerStateChanged {
            player_state: state.player_state,
        });
    }
    events
}

impl Application {
    // Playback commands share application serialization and events without duplicating the engine API.
    pub(crate) fn execute_playback_command_and_collect_events<F>(
        &self,
        operation: F,
    ) -> Result<Vec<ApplicationEvent>, ApplicationError>
    where
        F: FnOnce(&mut PlaybackEngine) -> Result<(), String>,
    {
        self.execute_command_and_collect_events(|coordinator| operation(&mut coordinator.playback))
    }

    // The backend receives complete media payloads and owns queue resolution.
    pub(crate) fn execute_media_command<F>(
        &self,
        media_items: Vec<MediaItem>,
        option: QueueOption,
        operation: F,
    ) -> Result<Vec<ApplicationEvent>, ApplicationError>
    where
        F: FnOnce(&mut PlaybackEngine, Vec<MediaItem>) -> Result<(), String>,
    {
        let _command_guard = self
            .command_serializer
            .lock()
            .map_err(|_| ApplicationError::internal("core command serializer lock poisoned"))?;
        let is_starting =
            !media_items.is_empty() && matches!(option, QueueOption::Play | QueueOption::Replace);
        let start_request = if is_starting {
            Some(
                self.coordinator
                    .lock()
                    .map_err(|_| ApplicationError::internal("core coordinator lock poisoned"))?
                    .playback
                    .begin_start(crate::playback::start::StartKind::Media)
                    .map_err(ApplicationError::command_failed)?,
            )
        } else {
            None
        };
        drop(_command_guard);
        let result = self.runtime.block_on(self.execute_resolved_media_command(
            media_items,
            start_request.as_ref(),
            None,
            None,
            operation,
        ));
        if result.is_err() {
            if let Some(request) = start_request {
                request.complete(false);
            }
            let coordinator = self
                .coordinator
                .lock()
                .map_err(|_| ApplicationError::internal("core coordinator lock poisoned"))?;
            let event = ApplicationEvent::PlayerStateChanged {
                player_state: coordinator.playback.player_state(),
            };
            let event_publisher = coordinator.session_events();
            drop(coordinator);
            event_publisher.publish(event);
        }
        result
    }

    pub(crate) fn set_autoplay(
        &self,
        is_enabled: bool,
    ) -> Result<Vec<ApplicationEvent>, ApplicationError> {
        let (generation, revision, autoplay_revision, mode, queue) = {
            let coordinator = self
                .coordinator
                .lock()
                .map_err(|_| ApplicationError::internal("core coordinator lock poisoned"))?;
            let playback = &coordinator.playback;
            (
                coordinator.session_generation,
                playback.media_selection_revision(),
                playback.autoplay_revision(),
                playback.active_mode(),
                playback.queue(),
            )
        };
        let Some((seed, track)) = autoplay_seed(&queue, is_enabled) else {
            return self.execute_playback_command_and_collect_events(|playback| {
                playback.set_autoplay(is_enabled);
                Ok(())
            });
        };
        let catalog = self.catalog_repository(generation)?;
        let providers = self.provider_repository(generation)?;
        let recommendations = self.runtime.block_on(async {
            let instances = providers.read_instances().await?.resolve().await;
            crate::application::radio::load_radio_recommendations(
                catalog.as_ref(),
                instances.as_ref().ok().and_then(|update| update.items.as_deref()),
                crate::domain::radio::media_uri(seed)?,
                std::slice::from_ref(track),
                Some(3),
            )
            .await
        }).map_err(ApplicationError::command_failed)?;
        self.execute_command_and_collect_events(|coordinator| {
            let playback = &mut coordinator.playback;
            if coordinator.session_generation != generation
                || playback.media_selection_revision() != revision
                || playback.autoplay_revision() != autoplay_revision
                || playback.active_mode() != mode
                || !has_same_autoplay_target(&queue, &playback.queue())
            {
                return Err("Playback changed while loading autoplay recommendations".into());
            }
            if !recommendations.is_empty() {
                playback.queue_play_media(recommendations, QueueOption::ReplaceNext, None, false)?;
            }
            playback.set_autoplay(true);
            Ok(())
        })
    }

    // Radio I/O leaves transport responsive; each queue write validates its original selection.
    pub(crate) fn start_radio_and_execute_command(
        &self,
        media_items: Vec<MediaItem>,
    ) -> Result<Vec<ApplicationEvent>, ApplicationError> {
        let (generation, selection_revision, event_publisher, start_request) = {
            let _command_guard = self
                .command_serializer
                .lock()
                .map_err(|_| ApplicationError::internal("core command serializer lock poisoned"))?;
            let mut coordinator = self
                .coordinator
                .lock()
                .map_err(|_| ApplicationError::internal("core coordinator lock poisoned"))?;
            coordinator.connection.as_ref().ok_or_else(|| {
                ApplicationError::command_failed("a restored session is required to start radio")
            })?;
            let start_request = coordinator
                .playback
                .begin_start(crate::playback::start::StartKind::Media)
                .map_err(ApplicationError::command_failed)?;
            if media_items
                .iter()
                .all(|item| matches!(item, MediaItem::Track(_)))
            {
                if let Some(media) = media_items
                    .iter()
                    .find(|item| crate::domain::radio::is_playable(item))
                {
                    coordinator.playback.set_requested_media(media.clone());
                }
            }
            (
                coordinator.session_generation,
                coordinator.playback.reserve_media_selection(),
                coordinator.session_events(),
                start_request,
            )
        };
        let providers = self
            .provider_repository(generation)
            .inspect_err(|_| start_request.complete(false))?;
        let instances = self
            .runtime
            .block_on(async { providers.read_instances().await?.resolve().await });
        let catalog = self
            .catalog_repository(generation)
            .inspect_err(|_| start_request.complete(false))?;
        let has_started = std::sync::atomic::AtomicBool::new(false);
        let result = self
            .runtime
            .block_on(crate::application::radio::start_radio(
                catalog.as_ref(),
                instances
                    .as_ref()
                    .ok()
                    .and_then(|update| update.items.as_deref()),
                media_items,
                |media, option| {
                    let event_publisher = event_publisher.clone();
                    let start_request = start_request.clone();
                    let has_started = &has_started;
                    async move {
                        let expected_revision = if option == QueueOption::Replace {
                            selection_revision
                        } else {
                            selection_revision.wrapping_add(1)
                        };
                        let events = self
                            .execute_resolved_media_command(
                                media,
                                if option == QueueOption::Replace {
                                    Some(&start_request)
                                } else {
                                    None
                                },
                                Some(expected_revision),
                                Some(generation),
                                |playback, media| {
                                    playback.queue_play_media(media, option, None, false)
                                },
                            )
                            .await
                            .map_err(|error| error.message)?;
                        for event in events {
                            event_publisher.publish(event);
                        }
                        if option == QueueOption::Replace {
                            has_started.store(true, std::sync::atomic::Ordering::Release);
                        }
                        Ok(())
                    }
                },
            ));
        if result.is_err() && !has_started.load(std::sync::atomic::Ordering::Acquire) {
            start_request.complete(false);
        }
        result.map_err(ApplicationError::command_failed)?;
        Ok(Vec::new())
    }

    // Shared media execution releases core ownership while the queued backend commands await I/O.
    async fn execute_resolved_media_command<F>(
        &self,
        media_items: Vec<MediaItem>,
        start_request: Option<&crate::playback::start::PlaybackStartRequest>,
        selection_revision: Option<u64>,
        expected_generation: Option<u64>,
        operation: F,
    ) -> Result<Vec<ApplicationEvent>, ApplicationError>
    where
        F: FnOnce(&mut PlaybackEngine, Vec<MediaItem>) -> Result<(), String>,
    {
        let command_guard = self
            .command_serializer
            .lock()
            .map_err(|_| ApplicationError::internal("core command serializer lock poisoned"))?;
        let mut coordinator = self
            .coordinator
            .lock()
            .map_err(|_| ApplicationError::internal("core coordinator lock poisoned"))?;
        if start_request.is_some_and(|request| !request.is_pending()) {
            return Err(ApplicationError::command_failed(
                "playback start was cancelled or replaced",
            ));
        }
        if expected_generation
            .is_some_and(|generation| coordinator.session_generation != generation)
        {
            return Err(ApplicationError::command_failed(
                "session changed while resolving radio",
            ));
        }
        if selection_revision
            .is_some_and(|revision| coordinator.playback.media_selection_revision() != revision)
        {
            return Err(ApplicationError::command_failed(
                "radio selection changed while resolving media",
            ));
        }
        let queue_before = coordinator.playback.queue();
        let player_state_before = coordinator.playback.player_state();
        let result = operation(&mut coordinator.playback, media_items);
        let commands = coordinator
            .take_pending_commands()
            .map_err(ApplicationError::command_failed)?;
        result.map_err(ApplicationError::command_failed)?;
        drop(coordinator);
        drop(command_guard);
        for command in commands {
            command.await.map_err(ApplicationError::command_failed)?;
        }
        let coordinator = self
            .coordinator
            .lock()
            .map_err(|_| ApplicationError::internal("core coordinator lock poisoned"))?;
        Ok(collect_media_session_events(
            coordinator.media_session_state(),
            queue_before,
            player_state_before,
        ))
    }
}

fn autoplay_seed(queue: &Queue, is_enabled: bool) -> Option<(&MediaItem, &Track)> {
    if !is_enabled || queue.autoplay_enabled || queue.repeat_mode != RepeatMode::Off {
        return None;
    }
    let item = queue.items.get(queue.current_index?)?.media_item.as_ref()?;
    match item {
        MediaItem::Track(track) => Some((item, track)),
        _ => None,
    }
}

fn has_same_autoplay_target(before: &Queue, after: &Queue) -> bool {
    before.queue_id == after.queue_id
        && before.current_index == after.current_index
        && before.repeat_mode == after.repeat_mode
        && before.autoplay_enabled == after.autoplay_enabled
        && before.items.iter().map(|item| &item.queue_item_id)
            .eq(after.items.iter().map(|item| &item.queue_item_id))
}

#[cfg(test)]
mod autoplay_tests {
    use super::*;

    #[test]
    fn only_new_autoplay_on_a_current_track_loads_recommendations() {
        let mut queue = Queue {
            current_index: Some(0),
            items: vec![serde_json::from_value(serde_json::json!({
                "queue_id":"player", "queue_item_id":"current", "name":"Song",
                "media_item":{"media_type":"track", "item_id":"song", "provider":"source", "name":"Song", "duration":180}
            })).unwrap()],
            ..Queue::default()
        };
        assert!(autoplay_seed(&queue, true).is_some());
        assert!(autoplay_seed(&queue, false).is_none());
        let original = queue.clone();
        assert!(has_same_autoplay_target(&original, &queue));
        queue.autoplay_enabled = true;
        assert!(autoplay_seed(&queue, true).is_none());
        queue.autoplay_enabled = false;
        queue.repeat_mode = RepeatMode::All;
        assert!(autoplay_seed(&queue, true).is_none());
        queue.repeat_mode = RepeatMode::Off;
        queue.items[0].queue_item_id = crate::domain::identifiers::QueueItemId("other".into());
        assert!(!has_same_autoplay_target(&original, &queue));
        queue.current_index = None;
        assert!(autoplay_seed(&queue, true).is_none());
    }
}
