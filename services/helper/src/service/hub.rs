use once_cell::sync::Lazy;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::fs::File;
use std::io::{Error, Read};
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};


#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct StartParams {
    port: u16,
    home_dir: Option<String>,
}

fn sha256_file(path: &Path) -> Result<String, Error> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0; 4096];

    loop {
        let bytes_read = file.read(&mut buffer)?;
        if bytes_read == 0 {
            break;
        }
        hasher.update(&buffer[..bytes_read]);
    }

    Ok(format!("{:x}", hasher.finalize()))
}

const BUNDLED_CORE_HASH: &str = env!("TOKEN");
const PROTOCOL_VERSION: &str = "4";

fn ping() -> String {
    format!("{PROTOCOL_VERSION}:{BUNDLED_CORE_HASH}")
}

static PROCESS: Lazy<Arc<Mutex<Option<std::process::Child>>>> =
    Lazy::new(|| Arc::new(Mutex::new(None)));

fn start(start_params: StartParams) -> String {
    if start_params.port == 0 {
        return "Invalid core IPC port".to_string();
    }
    let Ok(helper) = std::env::current_exe() else {
        return "Cannot resolve the helper directory".to_string();
    };
    let core = helper.with_file_name("FlClashCore.exe");
    if BUNDLED_CORE_HASH.is_empty()
        || !matches!(sha256_file(&core), Ok(hash) if hash == BUNDLED_CORE_HASH)
    {
        return "The installed core does not match this helper build".to_string();
    }

    let mut process = PROCESS.lock().unwrap();
    stop_child(&mut process);
    let mut command = Command::new(&core);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x08000000;
        command.creation_flags(CREATE_NO_WINDOW);
    }
    command
        .stderr(Stdio::null())
        .arg(start_params.port.to_string());

    if let Some(home_dir) = start_params.home_dir {
        command.env("SAFE_PATHS", home_dir);
    }

    match command.spawn() {
        Ok(child) => {
            *process = Some(child);
            String::new()
        }
        Err(error) => error.to_string(),
    }
}

fn stop_child(process: &mut Option<std::process::Child>) {
    if let Some(mut child) = process.take() {
        let _ = child.kill();
        let _ = child.wait();
    }
}

pub fn stop_core() {
    stop_child(&mut PROCESS.lock().unwrap());
}

#[derive(Deserialize)]
#[serde(tag = "command", content = "args", rename_all = "snake_case", deny_unknown_fields)]
enum Request {
    Ping,
    Start(StartParams),
    Stop,
    #[cfg(windows)]
    GuardArm,
    #[cfg(windows)]
    GuardArmPersistent,
    #[cfg(windows)]
    GuardAttach,
    #[cfg(windows)]
    GuardRelease,
}

pub fn dispatch(message: &[u8]) -> String {
    match serde_json::from_slice::<Request>(message) {
        Ok(Request::Ping) => ping(),
        Ok(Request::Start(params)) => start(params),
        Ok(Request::Stop) => {
            stop_core();
            String::new()
        }
        #[cfg(windows)]
        Ok(Request::GuardArm) => guard_reply(super::guard::arm(false)),
        #[cfg(windows)]
        Ok(Request::GuardArmPersistent) => guard_reply(super::guard::arm(true)),
        #[cfg(windows)]
        Ok(Request::GuardAttach) => guard_reply(super::guard::attach_tunnel()),
        #[cfg(windows)]
        Ok(Request::GuardRelease) => guard_reply(super::guard::release()),
        Err(_) => "Invalid helper request".to_string(),
    }
}

#[cfg(windows)]
fn guard_reply(result: anyhow::Result<()>) -> String {
    result.err().map(|error| error.to_string()).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_unrecognized_pipe_commands() {
        assert_eq!(
            dispatch(br#"{"command":"replace_core"}"#),
            "Invalid helper request"
        );
        assert_eq!(
            dispatch(br#"{"command":"start","args":{"port":10,"path":"other.exe"}}"#),
            "Invalid helper request"
        );
    }

    #[test]
    fn reports_pipe_protocol_version() {
        assert!(dispatch(br#"{"command":"ping"}"#).starts_with("4:"));
    }

    #[test]
    fn rejects_zero_port_before_launching() {
        assert_eq!(
            dispatch(br#"{"command":"start","args":{"port":0}}"#),
            "Invalid core IPC port"
        );
    }
}
