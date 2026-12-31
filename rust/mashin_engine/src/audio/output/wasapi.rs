//! Resolve WASAPI output on the audio owner thread. A fallback stream is bound to
//! the default endpoint at open time; each new stream resolves it again.

use cpal::traits::{DeviceTrait, HostTrait};
use cpal::{Device, Error, ErrorKind, Host, SupportedStreamConfig};

use super::LOGGER;

const RPC_E_CHANGED_MODE: i32 = 0x8001_0106_u32 as i32;

// Keep automatic rerouting unless CPAL's virtual default-device activation fails (cpal#1402).
pub(super) fn read_output_config(
    host: &Host,
    default_device: Device,
) -> Result<(Device, SupportedStreamConfig), Error> {
    read_config_with_endpoint_fallback(default_device, Device::default_output_config, |device| {
        LOGGER.debug("WASAPI default activation hit a COM thread-mode conflict; opening its endpoint directly");
        resolve_output_endpoint(host, device)
    })
}

// Match by ID, not by device name or enumeration order, so playback stays on the default route.
fn resolve_output_endpoint(host: &Host, default_device: &Device) -> Result<Device, Error> {
    let id = default_device.id()?;
    host.device_by_id(&id).ok_or_else(|| {
        Error::with_message(
            ErrorKind::DeviceNotAvailable,
            "could not resolve the current WASAPI default output endpoint",
        )
    })
}

fn read_config_with_endpoint_fallback<D, C>(
    default_device: D,
    read_config: impl Fn(&D) -> Result<C, Error>,
    resolve_endpoint: impl FnOnce(&D) -> Result<D, Error>,
) -> Result<(D, C), Error> {
    match read_config(&default_device) {
        Ok(config) => Ok((default_device, config)),
        Err(error) if is_com_thread_mode_conflict(&error) => {
            let endpoint = resolve_endpoint(&default_device)?;
            let config = read_config(&endpoint)?;
            Ok((endpoint, config))
        }
        Err(error) => Err(error),
    }
}

// CPAL 0.18 keeps the Windows HRESULT only in the OS-error suffix, not as an error source.
fn is_com_thread_mode_conflict(error: &Error) -> bool {
    error.kind() == ErrorKind::BackendError
        && error
            .message()
            .is_some_and(|message| message.ends_with(&format!(" (os error {RPC_E_CHANGED_MODE})")))
}

#[cfg(test)]
mod tests {
    use super::*;
    use cpal::traits::StreamTrait;

    fn activation_conflict() -> Error {
        let os_error = std::io::Error::from_raw_os_error(RPC_E_CHANGED_MODE);
        Error::with_message(
            ErrorKind::BackendError,
            format!("Failed to get audio client: {os_error}"),
        )
    }

    #[test]
    fn retains_the_virtual_device_when_activation_succeeds() {
        let result = read_config_with_endpoint_fallback(
            "default",
            |_| Ok(48_000),
            |_| panic!("successful default activation must keep automatic rerouting"),
        );
        assert_eq!(result, Ok(("default", 48_000)));
    }

    #[test]
    fn reopens_the_resolved_endpoint_after_a_com_thread_mode_conflict() {
        let result = read_config_with_endpoint_fallback(
            "default",
            |device| match *device {
                "default" => Err(activation_conflict()),
                "endpoint" => Ok(96_000),
                _ => unreachable!(),
            },
            |device| {
                assert_eq!(*device, "default");
                Ok("endpoint")
            },
        );
        assert_eq!(result, Ok(("endpoint", 96_000)));
    }

    #[test]
    fn returns_unrelated_errors_without_opening_another_device() {
        let error = Error::with_message(ErrorKind::BackendError, "activation failed (os error 5)");
        let result = read_config_with_endpoint_fallback(
            "default",
            |_| Err::<(), _>(error.clone()),
            |_| panic!("unrelated errors must not trigger fallback"),
        );
        assert_eq!(result, Err(error));
    }

    #[test]
    fn returns_the_endpoint_error_without_retrying_again() {
        let error = Error::new(ErrorKind::DeviceNotAvailable);
        let result = read_config_with_endpoint_fallback(
            "default",
            |device| match *device {
                "default" => Err::<(), _>(activation_conflict()),
                _ => Err(error.clone()),
            },
            |_| Ok("endpoint"),
        );
        assert_eq!(result, Err(error));
    }

    #[test]
    #[ignore = "requires a Windows default output device"]
    fn opens_the_actual_default_endpoint_repeatedly_after_virtual_activation_failure() {
        let host = cpal::default_host();
        for _ in 0..3 {
            let default_device = host.default_output_device().expect("default output device");
            let id = default_device.id().unwrap();
            let virtual_device = default_device.clone();
            let (device, config) = read_config_with_endpoint_fallback(
                default_device,
                |device| {
                    if device == &virtual_device {
                        Err(activation_conflict())
                    } else {
                        device.default_output_config()
                    }
                },
                |device| resolve_output_endpoint(&host, device),
            )
            .unwrap();
            assert_eq!(device.id().unwrap(), id);
            let stream = device
                .build_output_stream_raw(
                    config.config(),
                    config.sample_format(),
                    |data, _| {
                        let silence = if data.sample_format() == cpal::SampleFormat::U8 {
                            128
                        } else {
                            0
                        };
                        data.bytes_mut().fill(silence);
                    },
                    |_| {},
                    None,
                )
                .unwrap();
            stream.play().unwrap();
        }
    }
}
