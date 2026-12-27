//! Owns the non-secret configuration file; credentials remain in platform secure storage.

use crate::domain::identifiers::{PlayerId, UserId};
use crate::domain::session::{AccessToken, MusicAssistantServerUrl};
use crate::domain::settings::{
    LocalOutputConfig, LogLevelPreference, PreferredProvider, SelectedOutput, SessionConfig,
    ThemePreference, UpdateChannel,
};
use serde::{Deserialize, Serialize};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::PathBuf;

const CONFIGURATION_VERSION: u8 = 1;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct SessionPreferences {
    pub(crate) music_assistant_url: MusicAssistantServerUrl,
    pub(crate) user_id: Option<UserId>,
    pub(crate) username: String,
    pub(crate) selected_output: SelectedOutput,
    pub(crate) local: LocalOutputConfig,
    pub(crate) volume: u8,
    pub(crate) theme: Option<ThemePreference>,
    #[serde(default)]
    pub(crate) accent_color: crate::domain::settings::AccentColorPreference,
    pub(crate) log_level: LogLevelPreference,
    #[serde(default)]
    pub(crate) selected_remote_player_ids: Vec<PlayerId>,
    pub(crate) preferred_provider: Option<PreferredProvider>,
}

impl SessionPreferences {
    // Secure storage supplies the token only when restoring a matching identity.
    pub(crate) fn into_session(self, access_token: Option<AccessToken>) -> SessionConfig {
        SessionConfig {
            music_assistant_url: self.music_assistant_url,
            access_token,
            user_id: self.user_id,
            username: self.username,
            selected_output: self.selected_output,
            local: self.local,
            volume: self.volume,
            theme: self.theme,
            accent_color: self.accent_color,
            log_level: self.log_level,
            selected_remote_player_ids: self.selected_remote_player_ids,
            preferred_provider: self.preferred_provider,
        }
    }
}

impl From<&SessionConfig> for SessionPreferences {
    fn from(session: &SessionConfig) -> Self {
        Self {
            music_assistant_url: session.music_assistant_url.clone(),
            user_id: session.user_id.clone(),
            username: session.username.clone(),
            selected_output: session.selected_output.clone(),
            local: session.local.clone(),
            volume: session.volume,
            theme: session.theme,
            accent_color: session.accent_color,
            log_level: session.log_level,
            selected_remote_player_ids: session.selected_remote_player_ids.clone(),
            preferred_provider: session.preferred_provider.clone(),
        }
    }
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct ConfigurationDocument {
    format_version: u8,
    #[serde(default)]
    session: Option<SessionPreferences>,
    #[serde(default)]
    update_channel: Option<UpdateChannel>,
    #[serde(default)]
    cache_app_version: Option<String>,
}

impl Default for ConfigurationDocument {
    fn default() -> Self {
        Self {
            format_version: CONFIGURATION_VERSION,
            session: None,
            update_channel: None,
            cache_app_version: None,
        }
    }
}

#[derive(Clone)]
pub(crate) struct ConfigurationFile {
    location: ConfigurationLocation,
}

#[derive(Clone)]
enum ConfigurationLocation {
    Fixed(PathBuf),
    Resolver(fn() -> Result<PathBuf, String>),
}

impl crate::application::settings::AppSettingsStorage for ConfigurationFile {
    fn get_update_channel(&self, default_channel: UpdateChannel) -> Result<UpdateChannel, String> {
        ConfigurationFile::get_update_channel(self, default_channel)
    }

    fn save_update_channel(&self, channel: UpdateChannel) -> Result<(), String> {
        ConfigurationFile::save_update_channel(self, channel)
    }
}

impl ConfigurationFile {
    pub(crate) fn new(resolve_path: fn() -> Result<PathBuf, String>) -> Self {
        Self {
            location: ConfigurationLocation::Resolver(resolve_path),
        }
    }

    // Explicit paths share the configuration with cache initialization and isolate tests.
    pub(crate) fn with_path(path: PathBuf) -> Self {
        Self {
            location: ConfigurationLocation::Fixed(path),
        }
    }

    // Configuration reads and atomic replacement.
    pub(crate) fn load(&self) -> Result<Option<SessionPreferences>, String> {
        Ok(self.read_document()?.session)
    }

    pub(crate) fn save(&self, preferences: &SessionPreferences) -> Result<(), String> {
        let mut document = self.read_document()?;
        document.session = Some(preferences.clone());
        self.write_document(&document)
    }

    pub(crate) fn clear_session_identity(&self) -> Result<(), String> {
        let mut document = self.read_document_for_session_cleanup()?;
        let Some(session) = document.session.as_mut() else {
            return Ok(());
        };
        if session.username.is_empty()
            && session.user_id.is_none()
            && session.selected_output == SelectedOutput::Local
            && session.selected_remote_player_ids.is_empty()
            && session.preferred_provider.is_none()
        {
            return Ok(());
        }
        session.username.clear();
        session.user_id = None;
        session.selected_output = SelectedOutput::Local;
        session.selected_remote_player_ids.clear();
        session.preferred_provider = None;
        self.write_document(&document)
    }

    // Explicit cleanup can repair local session data without discarding readable app settings.
    fn read_document_for_session_cleanup(&self) -> Result<ConfigurationDocument, String> {
        let Some(contents) = self.read_contents()? else {
            return Ok(ConfigurationDocument::default());
        };
        let Ok(mut json) = serde_json::from_slice::<serde_json::Value>(&contents) else {
            let document = ConfigurationDocument::default();
            self.write_document(&document)?;
            return Ok(document);
        };
        if json.get("formatVersion").and_then(serde_json::Value::as_u64)
            != Some(u64::from(CONFIGURATION_VERSION))
        {
            return Err("unsupported configuration version; the file was preserved".into());
        }
        if let Ok(document) = Self::decode_document(json.clone()) {
            return Ok(document);
        }
        if let Some(root) = json.as_object_mut() {
            root.remove("session");
        }
        let document = Self::decode_document(json)?;
        self.write_document(&document)?;
        Ok(document)
    }

    // App preferences survive session replacement, rollback, and logout.
    pub(crate) fn get_update_channel(
        &self,
        default_channel: UpdateChannel,
    ) -> Result<UpdateChannel, String> {
        let mut document = self.read_document()?;
        if let Some(channel) = document.update_channel {
            return Ok(channel);
        }
        document.update_channel = Some(default_channel);
        self.write_document(&document)?;
        Ok(default_channel)
    }

    pub(crate) fn save_update_channel(&self, channel: UpdateChannel) -> Result<(), String> {
        let mut document = self.read_document()?;
        document.update_channel = Some(channel);
        self.write_document(&document)
    }

    // Cache reset bookkeeping survives session replacement and logout.
    pub(crate) fn cache_app_version(&self) -> Result<Option<String>, String> {
        Ok(self.read_document()?.cache_app_version)
    }

    pub(crate) fn save_cache_app_version(&self, version: &str) -> Result<(), String> {
        let mut document = self.read_document()?;
        document.cache_app_version = Some(version.to_owned());
        self.write_document(&document)
    }

    // A failed secure-store update restores only session preferences.
    pub(crate) fn restore(&self, previous: Option<&SessionPreferences>) -> Result<(), String> {
        if let Some(previous) = previous {
            return self.save(previous);
        }
        let mut document = self.read_document()?;
        if document.update_channel.is_some() || document.cache_app_version.is_some() {
            document.session = None;
            return self.write_document(&document);
        }
        match fs::remove_file(self.path()?) {
            Ok(()) => Ok(()),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(error) => Err(format!("remove uncommitted configuration failed: {error}")),
        }
    }

    // Serialization and replacement preserve unreadable or unsupported documents.
    fn read_document(&self) -> Result<ConfigurationDocument, String> {
        let Some(contents) = self.read_contents()? else {
            return Ok(ConfigurationDocument::default());
        };
        let json = serde_json::from_slice(&contents)
            .map_err(|error| format!("decode app configuration: {error}"))?;
        Self::decode_document(json)
    }

    fn read_contents(&self) -> Result<Option<Vec<u8>>, String> {
        match fs::read(self.path()?) {
            Ok(contents) => Ok(Some(contents)),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
            Err(error) => return Err(format!("read configuration failed: {error}")),
        }
    }

    fn decode_document(mut json: serde_json::Value) -> Result<ConfigurationDocument, String> {
        if let Some(session) = json
            .get_mut("session")
            .and_then(serde_json::Value::as_object_mut)
        {
            if session.remove("shouldShowMultiDeviceButton").is_some()
                && !session.contains_key("selectedRemotePlayerIds")
            {
                session.insert("selectedOutput".into(), serde_json::json!("local"));
            }
        }
        let document: ConfigurationDocument = serde_json::from_value(json)
            .map_err(|_| "configuration is invalid; the file was preserved".to_string())?;
        if document.format_version != CONFIGURATION_VERSION {
            return Err("unsupported configuration version; the file was preserved".into());
        }
        Ok(document)
    }

    fn write_document(&self, document: &ConfigurationDocument) -> Result<(), String> {
        let contents = serde_json::to_vec_pretty(document)
            .map_err(|_| "encode configuration failed".to_string())?;
        let path = self.path()?;
        let directory = path.parent().ok_or("configuration path has no parent")?;
        fs::create_dir_all(directory)
            .map_err(|error| format!("create configuration directory failed: {error}"))?;
        let temporary_path = directory.join(format!(".config-{}.tmp", uuid::Uuid::new_v4()));
        let result = (|| {
            let mut file = OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&temporary_path)
                .map_err(|error| format!("create configuration replacement failed: {error}"))?;
            file.write_all(&contents)
                .and_then(|_| file.sync_all())
                .map_err(|error| format!("write configuration replacement failed: {error}"))?;
            drop(file);
            fs::rename(&temporary_path, &path)
                .map_err(|error| format!("replace configuration failed: {error}"))
        })();
        if result.is_err() {
            let _ = fs::remove_file(temporary_path);
        }
        result
    }

    // Platform paths are resolved lazily after Android supplies its application context.
    fn path(&self) -> Result<PathBuf, String> {
        match &self.location {
            ConfigurationLocation::Fixed(path) => Ok(path.clone()),
            ConfigurationLocation::Resolver(resolve_path) => resolve_path(),
        }
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    #[test]
    fn cache_app_version_survives_session_save_and_logout() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("config.json");
        let configuration = ConfigurationFile::with_path(path.clone());
        assert_eq!(configuration.cache_app_version().unwrap(), None);
        configuration.save_cache_app_version("0.0.2-beta.3").unwrap();
        let preferences = SessionPreferences::from(&session_config());
        configuration.save(&preferences).unwrap();
        assert_eq!(configuration.load().unwrap(), Some(preferences));
        configuration.restore(None).unwrap();
        let reopened = ConfigurationFile::with_path(path);
        assert!(reopened.load().unwrap().is_none());
        assert_eq!(reopened.cache_app_version().unwrap().as_deref(), Some("0.0.2-beta.3"));
    }

    #[test]
    fn theme_preferences_survive_configuration_reopen() {
        let directory = TestDirectory::new();
        let path = directory.0.join("configuration.json");
        let mut session = session_config();
        for (theme, wire_value) in [
            (ThemePreference::Light, "light"),
            (ThemePreference::Dark, "dark"),
            (ThemePreference::System, "system"),
        ] {
            let update: crate::domain::settings::SessionSettingsUpdate =
                serde_json::from_value(serde_json::json!({
                    "theme": wire_value,
                    "logLevel": "info",
                    "selectedRemotePlayerIds": ["living-room"],
                }))
                .unwrap();
            assert_eq!(update.theme, Some(theme));
            session.theme = update.theme;
            session.selected_remote_player_ids = update.selected_remote_player_ids;
            let preferences = SessionPreferences::from(&session);
            ConfigurationFile::with_path(path.clone())
                .save(&preferences)
                .unwrap();
            let restored = ConfigurationFile::with_path(path.clone())
                .load()
                .unwrap()
                .unwrap();
            assert_eq!(restored, preferences);
            assert_eq!(
                serde_json::to_value(&restored).unwrap()["theme"],
                wire_value
            );
            assert_eq!(restored.into_session(None).theme, Some(theme));
        }
    }

    #[test]
    fn accent_color_preferences_survive_reopen_and_default_for_old_documents() {
        use crate::domain::settings::{AccentColorMode, AccentColorPreference};
        let directory = TestDirectory::new();
        let path = directory.0.join("configuration.json");
        let mut session = session_config();
        for mode in [AccentColorMode::Manual, AccentColorMode::Auto] {
            session.accent_color = AccentColorPreference {
                mode,
                manual_color: 0xFF00796B,
            };
            let preferences = SessionPreferences::from(&session);
            ConfigurationFile::with_path(path.clone())
                .save(&preferences)
                .unwrap();
            let restored = ConfigurationFile::with_path(path.clone())
                .load()
                .unwrap()
                .unwrap();
            assert_eq!(restored.accent_color, session.accent_color);
            assert_eq!(
                restored.into_session(None).accent_color,
                session.accent_color
            );
        }
        let mut old = serde_json::to_value(SessionPreferences::from(&session)).unwrap();
        old.as_object_mut().unwrap().remove("accentColor");
        let restored: SessionPreferences = serde_json::from_value(old).unwrap();
        assert_eq!(restored.accent_color, AccentColorPreference::default());
        assert_eq!(restored.theme, session.theme);
        let update = serde_json::json!({
            "theme": "system", "logLevel": "info", "selectedRemotePlayerIds": [],
            "accentColor": {"mode": "manual", "manualColor": 0xFF00796Bu32}
        });
        let parsed: crate::domain::settings::SessionSettingsUpdate =
            serde_json::from_value(update.clone()).unwrap();
        assert_eq!(parsed.accent_color.manual_color, 0xFF00796B);
        let mut invalid = update;
        invalid["accentColor"]["manualColor"] = serde_json::json!(0x0000796B);
        assert!(
            serde_json::from_value::<crate::domain::settings::SessionSettingsUpdate>(invalid)
                .is_err()
        );
    }

    #[test]
    fn legacy_device_switch_migrates_to_local_output_with_an_empty_roster() {
        let directory = TestDirectory::new();
        let path = directory.0.join("configuration.json");
        let mut session = session_config();
        session.selected_output = SelectedOutput::Remote(
            crate::domain::settings::RemoteOutputConfig { player_id: PlayerId("old-player".into()) },
        );
        let mut legacy = serde_json::to_value(SessionPreferences::from(&session)).unwrap();
        legacy.as_object_mut().unwrap().remove("selectedRemotePlayerIds");
        legacy["shouldShowMultiDeviceButton"] = serde_json::json!(true);
        fs::create_dir_all(&directory.0).unwrap();
        fs::write(&path, serde_json::to_vec(&serde_json::json!({
            "formatVersion": CONFIGURATION_VERSION,
            "session": legacy,
        })).unwrap()).unwrap();
        let restored = ConfigurationFile::with_path(path).load().unwrap().unwrap();
        assert!(restored.selected_remote_player_ids.is_empty());
        assert_eq!(restored.selected_output, SelectedOutput::Local);
        assert_eq!(restored.theme, session.theme);
    }

    pub(crate) struct TestDirectory(pub(crate) PathBuf);

    impl TestDirectory {
        pub(crate) fn new() -> Self {
            Self(std::env::temp_dir().join(format!("mashin-config-test-{}", uuid::Uuid::new_v4())))
        }
    }

    impl Drop for TestDirectory {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    pub(crate) fn session_config() -> SessionConfig {
        SessionConfig {
            music_assistant_url: MusicAssistantServerUrl("https://music-assistant.example".into()),
            access_token: Some(AccessToken("secret-token".into())),
            user_id: None,
            username: "mashin".into(),
            selected_output: SelectedOutput::Local,
            local: crate::domain::settings::default_local_output("Mashin (Test)".into()),
            volume: 70,
            theme: Some(ThemePreference::Light),
            accent_color: crate::domain::settings::AccentColorPreference::default(),
            log_level: LogLevelPreference::Warn,
            selected_remote_player_ids: Vec::new(),
            preferred_provider: None,
        }
    }
}
