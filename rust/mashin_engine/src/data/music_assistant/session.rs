//! MA session and online provider endpoints without retained provider observations.

use super::dto::session::{MusicAssistantUser, ServerInfo};
use crate::application::session::AuthenticatedIdentity;
use crate::data::music_assistant::client::{HttpCommandError, MusicAssistantClient};
use crate::domain::identifiers::UserId;
use crate::domain::providers::{ProviderInstance, ProviderManifest};
use crate::domain::session::AccessToken;
use crate::domain::settings::LoginConfig;
use serde::Deserialize;
use serde_json::{json, Value};

impl crate::application::repositories::ProviderClient for MusicAssistantClient {
    fn read_manifests(
        &self,
    ) -> futures_util::future::BoxFuture<
        '_,
        Result<crate::application::repositories::ProviderRead<ProviderManifest>, String>,
    > {
        Box::pin(async move {
            Ok(crate::application::repositories::ProviderRead {
                current: crate::application::repositories::ProviderUpdate {
                    items: Some(load_provider_manifests(self).await?),
                    cache_error: None,
                },
                refresh: None,
            })
        })
    }
    fn read_instances(
        &self,
    ) -> futures_util::future::BoxFuture<
        '_,
        Result<crate::application::repositories::ProviderRead<ProviderInstance>, String>,
    > {
        Box::pin(async move {
            Ok(crate::application::repositories::ProviderRead {
                current: crate::application::repositories::ProviderUpdate {
                    items: Some(load_provider_instances(self).await?),
                    cache_error: None,
                },
                refresh: None,
            })
        })
    }
    fn get_icon_data<'request>(
        &'request self,
        provider: &'request str,
    ) -> futures_util::future::BoxFuture<'request, Result<Option<String>, String>> {
        Box::pin(load_provider_icon_data(self, provider))
    }
}

// Authentication and session validation.
pub(crate) async fn authenticate(login: LoginConfig) -> Result<AuthenticatedIdentity, String> {
    let client = MusicAssistantClient::new(&login.music_assistant_url.0, None);
    let identity = client.login(&login.username, &login.password).await?;
    let client = MusicAssistantClient::new(
        &login.music_assistant_url.0,
        Some(identity.access_token.clone()),
    );
    if !client.has_valid_session().await {
        return Err("Music Assistant rejected the authenticated session".into());
    }
    Ok(AuthenticatedIdentity {
        access_token: identity.access_token,
        user_id: identity.user.user_id,
        username: identity.user.username,
    })
}

// Typed provider endpoint reads.
pub(crate) async fn load_provider_manifests(
    client: &MusicAssistantClient,
) -> Result<Vec<ProviderManifest>, String> {
    client
        .execute_command("providers/manifests", json!({}))
        .await
}

pub(crate) async fn load_provider_instances(
    client: &MusicAssistantClient,
) -> Result<Vec<ProviderInstance>, String> {
    tokio::time::timeout(
        std::time::Duration::from_secs(5),
        client.execute_command("providers", json!({})),
    )
    .await
    .map_err(|_| "provider availability read timed out".to_owned())?
}

pub(crate) async fn load_provider_icon_data(
    client: &MusicAssistantClient,
    provider: &str,
) -> Result<Option<String>, String> {
    let response: Value = client
        .execute_command(
            "providers/icon",
            json!({"provider":provider,"variant":"default"}),
        )
        .await?;
    match response {
        Value::Null => Ok(None),
        Value::String(value) => Ok((!value.trim().is_empty()).then(|| value.trim().to_owned())),
        _ => Err("provider icon response must be a string or null".into()),
    }
}

#[derive(Deserialize)]
struct LoginIdentity {
    access_token: AccessToken,
    user: LoginUser,
}

#[derive(Deserialize)]
struct LoginUser {
    user_id: UserId,
    username: String,
}

#[derive(Deserialize)]
struct LoginRejection {
    translation_key: Option<String>,
    error: Option<String>,
}

fn login_transport_error(error: HttpCommandError) -> String {
    match &error {
        HttpCommandError::Transport {
            is_timeout: true, ..
        } => "login_timeout".into(),
        HttpCommandError::Transport {
            is_connect: true, ..
        } => "login_server_unreachable".into(),
        HttpCommandError::Http { status: 429, .. } => "login_rate_limited".into(),
        HttpCommandError::Http {
            status: 503,
            details,
            ..
        } if details == "Setup required" => "login_setup_required".into(),
        _ => error.into(),
    }
}

fn identity_from_login_response(response: serde_json::Value) -> Result<LoginIdentity, String> {
    if response.get("success").and_then(serde_json::Value::as_bool) == Some(false) {
        let rejection: LoginRejection = serde_json::from_value(response)
            .map_err(|error| format!("invalid Music Assistant login rejection: {error}"))?;
        return Err(match rejection.translation_key.as_deref() {
            Some("login_failed") => "login_invalid_credentials",
            Some("user_account_disabled") => "login_account_disabled",
            Some("rate_limited") => "login_rate_limited",
            None if rejection.error.as_deref() == Some("Invalid username or password") => {
                "login_invalid_credentials"
            }
            _ => "Music Assistant login failed",
        }
        .into());
    }
    let identity: LoginIdentity = serde_json::from_value(response)
        .map_err(|error| format!("invalid Music Assistant login response: {error}"))?;
    if identity.access_token.as_str().trim().is_empty()
        || identity.user.user_id.as_str().trim().is_empty()
        || identity.user.username.trim().is_empty()
    {
        return Err("Music Assistant login response contains an empty session identity".into());
    }
    Ok(identity)
}

impl MusicAssistantClient {
    // Session, server, and provider queries.
    async fn login(&self, username: &str, password: &str) -> Result<LoginIdentity, String> {
        let response = self
            .execute_http_command(
                "auth/login",
                json!({
                    "username": username,
                    "password": password,
                    "provider_id": "builtin",
                }),
            )
            .await
            .map_err(login_transport_error)?;
        identity_from_login_response(response)
    }

    pub(crate) async fn logout(&self) -> Result<(), String> {
        self.execute_command::<Value>("auth/logout", json!({}))
            .await
            .map(|_| ())
    }

    pub(crate) async fn get_server_info(&self) -> Result<ServerInfo, String> {
        self.execute_command("info", json!({})).await
    }

    pub(crate) async fn has_valid_session(&self) -> bool {
        self.get_server_info().await.is_ok()
    }

    pub(crate) async fn is_session_rejected(&self) -> bool {
        matches!(
            tokio::time::timeout(
                std::time::Duration::from_secs(5),
                self.execute_http_command::<Value>("auth/me", json!({})),
            )
            .await,
            Ok(Err(HttpCommandError::Http { status: 401 | 403, .. }))
        )
    }

    pub(crate) async fn get_current_user(&self) -> Result<MusicAssistantUser, String> {
        self.execute_command("auth/me", json!({})).await
    }

    pub(crate) fn initialize_current_user_id(&self, user_id: UserId) -> Result<(), String> {
        if user_id.as_str().trim().is_empty() {
            return Err("Music Assistant user ID is empty".into());
        }
        if self.current_user_id.get() == Some(&user_id) {
            return Ok(());
        }
        self.current_user_id
            .set(user_id)
            .map_err(|_| "Music Assistant session user ID cannot change".into())
    }

    pub(crate) async fn get_current_user_id(&self) -> Result<UserId, String> {
        self.current_user_id
            .get_or_try_init(|| async {
                let user = self.get_current_user().await?;
                if user.user_id.as_str().trim().is_empty() {
                    return Err("Music Assistant user ID is empty".to_owned());
                }
                Ok(user.user_id)
            })
            .await
            .cloned()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::data::music_assistant::client::tests::server;

    #[tokio::test]
    async fn login_classifies_music_assistant_responses() {
        for (response, expected_error) in [
            (
                json!({"success": false, "error": "Localized error", "translation_key": "login_failed"}),
                "login_invalid_credentials",
            ),
            (
                json!({"success": false, "error": "Invalid username or password"}),
                "login_invalid_credentials",
            ),
            (
                json!({"success": false, "error": "Localized error", "translation_key": "user_account_disabled"}),
                "login_account_disabled",
            ),
            (
                json!({"success": false, "error": "Localized error", "translation_key": "rate_limited"}),
                "login_rate_limited",
            ),
            (
                json!({"success": false, "error": "Authentication failed"}),
                "Music Assistant login failed",
            ),
            (json!({"test_http_status": 429}), "login_rate_limited"),
            (
                json!({"test_http_status": 401}),
                "Music Assistant command 'auth/login' returned HTTP 401: {\"test_http_status\":401}",
            ),
        ] {
            let (client, worker) = server(vec![("auth/login", response)]);
            assert_eq!(
                client.login("user", "password").await.err().as_deref(),
                Some(expected_error),
            );
            assert_eq!(worker.join().unwrap()[0]["command"], "auth/login");
        }
    }

    #[test]
    fn login_distinguishes_connection_errors_from_timeouts() {
        for (is_timeout, is_connect, expected_error) in [
            (false, true, "login_server_unreachable"),
            (true, true, "login_timeout"),
            (true, false, "login_timeout"),
        ] {
            let error = HttpCommandError::Transport {
                command: "auth/login".into(),
                is_timeout,
                is_connect,
                details: String::new(),
            };
            assert_eq!(login_transport_error(error), expected_error);
        }
    }
}
