//! Owns the active session state and retirement lists; application workers join outside its lock.
use crate::application::events::EventPublisher;
use crate::application::library::LibraryState;
use crate::application::session::{RetiredWorker, SessionStorage, SessionTasks};
use crate::domain::library::UserDataSnapshot;
use crate::domain::settings::SessionConfig;
use crate::playback::engine::PlaybackEngine;
use crate::playback::models::MediaSessionState;
use std::sync::Arc;
pub(crate) struct ApplicationState {
    pub(crate) environment: crate::application::session::SessionEnvironment,
    pub(crate) runtime: tokio::runtime::Handle,
    event_publisher: EventPublisher,
    pub(crate) session_tasks: Arc<SessionTasks>,
    pub(super) retired_session_tasks: Vec<Arc<SessionTasks>>,
    pub(super) retired_workers: Vec<Arc<RetiredWorker>>,
    pub(crate) session_storage: Box<dyn SessionStorage>,
    pub(crate) playback: PlaybackEngine,
    pub(crate) session_configuration: Option<SessionConfig>,
    pub(crate) user_data: Option<LibraryState>,
    pub(crate) repositories: Option<crate::application::repositories::SessionServices>,
    pub(super) session_data_events: Option<super::session_data::SessionDataEvents>,
    pub(super) initial_session_data_result: Option<Result<(), String>>,
    pub(crate) session_generation: u64,
    pub(crate) provider_availability: Arc<super::snapshots::ProviderAvailabilityProjection>,
    catalog_publications: std::collections::HashMap<crate::domain::catalog::CatalogQuery, std::sync::Weak<super::events::CatalogPublication>>,
    pub(crate) connection:
        Option<std::sync::Arc<crate::data::music_assistant::connection::MusicAssistantConnection>>,
    pub(crate) pending_commands: Vec<crate::playback::backend::PlaybackCommand>,
}

impl ApplicationState {
    // Construction and session configuration.
    pub(crate) fn new(
        environment: crate::application::session::SessionEnvironment,
        runtime: tokio::runtime::Handle,
        event_publisher: EventPublisher,
        session_storage: Box<dyn SessionStorage>,
    ) -> Self {
        Self {
            environment,
            runtime,
            playback: PlaybackEngine::new(event_publisher.clone()),
            event_publisher,
            session_tasks: Arc::new(SessionTasks::default()),
            retired_session_tasks: Vec::new(),
            retired_workers: Vec::new(),
            session_storage,
            session_configuration: None,
            user_data: None,
            repositories: None,
            session_data_events: None,
            initial_session_data_result: None,
            session_generation: 0,
            provider_availability: Default::default(),
            catalog_publications: Default::default(),
            connection: None,
            pending_commands: Vec::new(),
        }
    }

    // Close session state synchronously; the application joins retired workers outside locks.
    pub(crate) fn shutdown(&mut self) {
        self.playback.shutdown();
        self.pending_commands.clear();
        let connection = self.connection.take();
        self.session_configuration = None;
        self.invalidate_session_data();
        self.retire_replaced_connection(connection);
    }

    pub(crate) fn invalidate_session_data(&mut self) {
        self.catalog_publications.clear();
        self.provider_availability = Default::default();
        self.session_tasks.close();
        self.retired_session_tasks.push(std::mem::replace(
            &mut self.session_tasks,
            Arc::new(SessionTasks::default()),
        ));
        self.session_data_events = None;
        self.initial_session_data_result = None;
        self.repositories = None;
        self.user_data = None;
        self.session_generation = self.session_generation.wrapping_add(1);
        self.event_publisher
            .publish(super::events::ApplicationEvent::SessionChanged);
    }

    // Platform state reads project the active engine without storing duplicate core state.
    pub(crate) fn media_session_state(&self) -> MediaSessionState {
        self.playback.media_session_state()
    }

    // Pending work is extracted before releasing the application lock.
    pub(crate) fn take_pending_commands(
        &mut self,
    ) -> Result<Vec<crate::playback::backend::PlaybackCommand>, String> {
        let mut commands = std::mem::take(&mut self.pending_commands);
        commands.extend(self.playback.take_pending_commands()?);
        Ok(commands)
    }

    // Session-bound delivery and user-data state.
    pub(crate) fn session_events(&self) -> EventPublisher {
        let events = self.session_tasks.events(self.event_publisher.clone());
        let availability = self.provider_availability.clone();
        EventPublisher::new(move |mut event| {
            availability.project_event(&mut event);
            events.publish(event);
        })
    }

    pub(crate) fn catalog_publication(&mut self, query: &crate::domain::catalog::CatalogQuery) -> Arc<super::events::CatalogPublication> {
        self.catalog_publications.retain(|_, publication| publication.strong_count() > 0);
        if let Some(publication) = self.catalog_publications.get(query).and_then(std::sync::Weak::upgrade) {
            return publication;
        }
        let publication = Arc::new(super::events::CatalogPublication::default());
        self.catalog_publications.insert(query.clone(), Arc::downgrade(&publication));
        publication
    }

    pub(crate) fn update_initial_user_data(
        &mut self,
        session_generation: u64,
        update: impl FnOnce(&mut LibraryState),
    ) -> Result<(), String> {
        if self.session_generation != session_generation {
            return Err("session changed while loading user data".to_string());
        }
        if self.user_data.is_none() {
            let repositories = self
                .repositories
                .as_ref()
                .ok_or("session repositories must be initialized before publication")?;
            self.user_data = Some(LibraryState::new(repositories.library.clone()));
        }
        update(self.user_data.as_mut().expect("library state initialized"));
        Ok(())
    }

    pub(crate) fn user_data_snapshot(&self) -> Result<UserDataSnapshot, String> {
        if let Some(state) = &self.user_data {
            return Ok(state.project_snapshot());
        }
        if self.connection.is_some() {
            return Ok(UserDataSnapshot {
                is_loading_favorites: true,
                is_loading_playlists: true,
                ..UserDataSnapshot::default()
            });
        }
        Err("user data is not loaded".to_owned())
    }

    // Transport ownership is transferred only after a replacement commits or rolls back.
    pub(crate) fn retire_replaced_connection(
        &mut self,
        previous: Option<Arc<crate::data::music_assistant::connection::MusicAssistantConnection>>,
    ) {
        let Some(previous) = previous else {
            return;
        };
        if self
            .connection
            .as_ref()
            .is_some_and(|current| Arc::ptr_eq(current, &previous))
        {
            return;
        }
        let workers = previous
            .event_hub
            .lock()
            .unwrap_or_else(|error| error.into_inner())
            .shutdown();
        self.retired_workers.extend(
            workers
                .into_iter()
                .map(|worker| Arc::new(RetiredWorker::new(worker))),
        );
    }
}

#[cfg(test)]
pub(super) mod tests {
    #[test]
    fn session_generation_change_publishes_android_owner_invalidation() {
        use crate::application::{
            events::{ApplicationEvent, EventPublisher},
            tests, Application,
        };
        use std::sync::{
            atomic::{AtomicUsize, Ordering},
            Arc,
        };
        let changes = Arc::new(AtomicUsize::new(0));
        let sink = changes.clone();
        let application = Application::new(
            tests::environment(),
            tests::runtime().handle().clone(),
            EventPublisher::new(move |event| {
                if matches!(event, ApplicationEvent::SessionChanged) {
                    sink.fetch_add(1, Ordering::SeqCst);
                }
            }),
            Box::new(tests::EmptySessionStorage),
        );
        application
            .coordinator
            .lock()
            .unwrap()
            .invalidate_session_data();
        assert_eq!(changes.load(Ordering::SeqCst), 1);
    }
    use super::ApplicationState;
    use crate::application::session::SessionStorage;

    use crate::domain::session::{AccessToken, MusicAssistantServerUrl};
    use crate::domain::settings::{
        LogLevelPreference, SelectedOutput, SessionConfig, ThemePreference,
    };

    use std::sync::Mutex;

    struct TestSessionStorage {
        session: Mutex<Option<SessionConfig>>,
        should_fail_writes: std::sync::Arc<std::sync::atomic::AtomicBool>,
    }

    impl TestSessionStorage {
        fn new() -> Self {
            Self {
                session: Mutex::new(None),
                should_fail_writes: std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false)),
            }
        }
    }

    impl SessionStorage for TestSessionStorage {
        fn load_session(&self) -> Result<Option<SessionConfig>, String> {
            self.session
                .lock()
                .map(|session| session.clone())
                .map_err(|_| "test auth store lock poisoned".to_string())
        }

        fn save_session(&self, session: SessionConfig) -> Result<(), String> {
            if self
                .should_fail_writes
                .load(std::sync::atomic::Ordering::SeqCst)
            {
                return Err("test storage unavailable".into());
            }
            self.session
                .lock()
                .map(|mut current| *current = Some(session))
                .map_err(|_| "test auth store lock poisoned".to_string())
        }

        fn clear_session(&self) -> Result<(), String> {
            if self
                .should_fail_writes
                .load(std::sync::atomic::Ordering::SeqCst)
            {
                return Err("test storage unavailable".into());
            }
            self.session
                .lock()
                .map(|mut current| *current = None)
                .map_err(|_| "test auth store lock poisoned".to_string())
        }
    }

    pub(crate) fn test_coordinator() -> ApplicationState {
        ApplicationState::new(
            crate::application::tests::environment(),
            crate::application::tests::runtime().handle().clone(),
            crate::application::events::EventPublisher::new(|_| {}),
            Box::new(TestSessionStorage::new()),
        )
    }

    fn test_application() -> crate::application::Application {
        crate::application::Application::new(
            crate::application::tests::environment(),
            crate::application::tests::runtime().handle().clone(),
            crate::application::events::EventPublisher::new(|_| {}),
            Box::new(TestSessionStorage::new()),
        )
    }

    #[test]
    fn startup_settings_read_persisted_theme_without_activating_session() {
        for theme in [
            ThemePreference::Dark,
            ThemePreference::Light,
            ThemePreference::System,
        ] {
            let application = test_application();
            let mut persisted = session_config();
            persisted.theme = Some(theme);
            persisted.selected_remote_player_ids = Vec::new();
            {
                let coordinator = application.coordinator.lock().unwrap();
                coordinator
                    .session_storage
                    .save_session(persisted.clone())
                    .unwrap();
            }

            let settings = application.read_session_settings().unwrap();
            assert_eq!(settings.theme, Some(theme));
            assert_eq!(
                settings.username.as_deref(),
                Some(persisted.username.as_str())
            );
            assert!(settings.selected_remote_player_ids.is_empty());
            let mut coordinator = application.coordinator.lock().unwrap();
            assert!(coordinator.session_configuration.is_none());
            assert!(coordinator.connection.is_none());
            assert!(coordinator.repositories.is_none());
            assert_eq!(coordinator.session_generation, 0);

            let mut active = persisted;
            active.theme = Some(ThemePreference::Light);
            coordinator.session_configuration = Some(active);
            drop(coordinator);
            assert_eq!(
                application.read_session_settings().unwrap().theme,
                Some(ThemePreference::Light)
            );
        }

        let application = test_application();
        assert_eq!(
            application.read_session_settings().unwrap().theme,
            None
        );

        let mut configuration = serde_json::to_value(session_config()).unwrap();
        configuration.as_object_mut().unwrap().remove("theme");
        let session: SessionConfig = serde_json::from_value(configuration).unwrap();
        assert_eq!(session.theme, None);
    }

    #[test]
    fn restoring_a_session_starts_locally_and_retains_the_remote_player_list() {
        let mut coordinator = test_coordinator();
        let mut session = session_config();
        let remote_id = crate::domain::identifiers::PlayerId("living-room".into());
        session.selected_remote_player_ids.push(remote_id.clone());
        session.selected_output =
            SelectedOutput::Remote(crate::domain::settings::RemoteOutputConfig {
                player_id: remote_id.clone(),
            });
        coordinator.session_storage.save_session(session).unwrap();

        let candidate = coordinator.load_session_for_restore().unwrap().unwrap();
        coordinator.restore_session(candidate).unwrap();
        let restored = coordinator.session_configuration.as_ref().unwrap();
        assert_eq!(restored.selected_output, SelectedOutput::Local);
        assert_eq!(restored.selected_remote_player_ids, vec![remote_id]);
        assert_eq!(
            coordinator.playback.active_mode(),
            crate::playback::mode::PlaybackMode::Local
        );
        coordinator.playback.shutdown();
    }

    #[test]
    fn restore_clears_rejected_tokens_but_preserves_them_when_the_server_fails() {
        use crate::data::music_assistant::client::tests::server;
        use serde_json::json;

        for (status, should_restore) in [(401, false), (403, false), (503, true)] {
            let (client, worker) = server(vec![("auth/me", json!({"test_http_status": status}))]);
            let application = test_application();
            let mut session = session_config();
            session.music_assistant_url.0 = client.base_url().into();
            application
                .coordinator
                .lock()
                .unwrap()
                .session_storage
                .save_session(session.clone())
                .unwrap();

            let (is_restored, _) = application
                .restore_persisted_session_and_collect_events()
                .unwrap();
            assert_eq!(is_restored, should_restore);
            let coordinator = application.coordinator.lock().unwrap();
            assert_eq!(coordinator.connection.is_some(), should_restore);
            assert_eq!(
                coordinator.session_storage.load_session().unwrap(),
                should_restore.then_some(session)
            );
            drop(coordinator);
            application.shutdown().unwrap();
            assert_eq!(worker.join().unwrap()[0]["command"], "auth/me");
        }
    }

    #[test]
    fn a_rejected_session_can_be_replaced_by_a_new_login() {
        use crate::application::commands::ApplicationCommand;
        use crate::data::music_assistant::client::tests::server;
        use serde_json::json;

        let (client, worker) = server(vec![
            ("auth/me", json!({"test_http_status": 401})),
            ("auth/login", json!({
                "access_token": "replacement-token",
                "user": {"user_id": "replacement-user", "username": "replacement"}
            })),
            ("info", json!({
                "server_id": "test-server", "server_version": "2.11.1",
                "schema_version": 133, "min_supported_schema_version": 1
            })),
        ]);
        let application = test_application();
        let mut session = session_config();
        session.music_assistant_url.0 = client.base_url().into();
        {
            let coordinator = application.coordinator.lock().unwrap();
            coordinator.session_storage.save_session(session).unwrap();
        }
        assert!(!application.restore_persisted_session_and_collect_events().unwrap().0);
        application.execute_command(ApplicationCommand::Login {
            music_assistant_url: client.base_url().into(),
            username: "replacement".into(),
            password: "synthetic-password".into(),
        }).unwrap();
        let coordinator = application.coordinator.lock().unwrap();
        let persisted = coordinator.session_storage.load_session().unwrap().unwrap();
        assert_eq!(persisted.username, "replacement");
        assert_eq!(persisted.access_token.unwrap().as_str(), "replacement-token");
        drop(coordinator);
        application.shutdown().unwrap();
        let requests = worker.join().unwrap();
        assert_eq!(requests[1]["command"], "auth/login");
    }

    #[test]
    fn removing_the_active_remote_player_returns_to_the_retained_local_session() {
        let mut coordinator = test_coordinator();
        let mut session = session_config();
        let remote_id = crate::domain::identifiers::PlayerId("living-room".into());
        session.selected_remote_player_ids.push(remote_id.clone());
        coordinator.configure_and_persist_session(&session).unwrap();
        coordinator.session_configuration = Some(session);
        let local = coordinator.playback.checkpoint();
        coordinator.select_output(SelectedOutput::Remote(
            crate::domain::settings::RemoteOutputConfig { player_id: remote_id },
        )).unwrap();
        assert_eq!(coordinator.playback.active_mode(), crate::playback::mode::PlaybackMode::Remote);
        assert!(coordinator.playback.checkpoint().shares_local_session(&local));

        coordinator.save_session_settings(settings_update()).unwrap();
        let persisted = coordinator.session_storage.load_session().unwrap().unwrap();
        assert!(persisted.selected_remote_player_ids.is_empty());
        assert_eq!(persisted.selected_output, SelectedOutput::Local);
        assert_eq!(coordinator.playback.active_mode(), crate::playback::mode::PlaybackMode::Local);
        assert!(coordinator.playback.checkpoint().shares_local_session(&local));
        coordinator.playback.shutdown();
    }

    fn settings_update() -> crate::domain::settings::SessionSettingsUpdate {
        crate::domain::settings::SessionSettingsUpdate {
            theme: Some(ThemePreference::Light),
            accent_color: crate::domain::settings::AccentColorPreference::default(),
            log_level: LogLevelPreference::Warn,
            selected_remote_player_ids: Vec::new(),
        }
    }

    fn session_config() -> SessionConfig {
        SessionConfig {
            music_assistant_url: MusicAssistantServerUrl("https://music-assistant.example".into()),
            access_token: Some(AccessToken("secret-token".into())),
            user_id: None,
            username: "mashin".into(),
            selected_output: SelectedOutput::Local,
            local: crate::domain::settings::default_local_output("Mashin (Test)".into()),
            volume: 100,
            theme: Some(ThemePreference::Dark),
            accent_color: crate::domain::settings::AccentColorPreference::default(),
            log_level: LogLevelPreference::Info,
            selected_remote_player_ids: Vec::new(),
            preferred_provider: None,
        }
    }
}
