use once_cell::sync::Lazy;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::collections::VecDeque;
use std::fs::File;
use std::io::{BufRead, Error, Read};
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::{io, thread};
use warp::{Filter, Reply};

const LISTEN_PORT: u16 = 47890;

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
const PROTOCOL_VERSION: &str = "2";

fn ping() -> String {
    format!("{PROTOCOL_VERSION}:{BUNDLED_CORE_HASH}")
}

static LOGS: Lazy<Arc<Mutex<VecDeque<String>>>> =
    Lazy::new(|| Arc::new(Mutex::new(VecDeque::with_capacity(100))));
static PROCESS: Lazy<Arc<Mutex<Option<std::process::Child>>>> =
    Lazy::new(|| Arc::new(Mutex::new(None)));

fn start(start_params: StartParams) -> impl Reply {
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
    command
        .stderr(Stdio::piped())
        .arg(start_params.port.to_string());

    if let Some(home_dir) = start_params.home_dir {
        command.env("SAFE_PATHS", home_dir);
    }

    match command.spawn() {
        Ok(child) => {
            *process = Some(child);
            if let Some(ref mut child) = *process {
                let stderr = child.stderr.take().unwrap();
                let reader = io::BufReader::new(stderr);
                thread::spawn(move || {
                    for line in reader.lines() {
                        match line {
                            Ok(output) => {
                                log_message(output);
                            }
                            Err(_) => {
                                break;
                            }
                        }
                    }
                });
            }
            "".to_string()
        }
        Err(e) => {
            log_message(e.to_string());
            e.to_string()
        }
    }
}

fn stop_child(process: &mut Option<std::process::Child>) {
    if let Some(mut child) = process.take() {
        let _ = child.kill();
        let _ = child.wait();
    }
}

fn stop() -> impl Reply {
    stop_child(&mut PROCESS.lock().unwrap());
    ""
}

fn log_message(message: String) {
    let mut log_buffer = LOGS.lock().unwrap();
    if log_buffer.len() == 100 {
        log_buffer.pop_front();
    }
    log_buffer.push_back(format!("{}\n", message));
}

fn get_logs() -> impl Reply {
    let log_buffer = LOGS.lock().unwrap();
    let value = log_buffer
        .iter()
        .cloned()
        .collect::<Vec<String>>()
        .join("\n");
    warp::reply::with_header(value, "Content-Type", "text/plain")
}

fn start_route() -> impl Filter<Extract = (impl Reply,), Error = warp::Rejection> + Clone {
    warp::post()
        .and(warp::path("start"))
        .and(warp::path::end())
        .and(warp::body::content_length_limit(4096))
        .and(warp::body::json())
        .map(start)
}

pub async fn run_service() -> anyhow::Result<()> {
    let api_ping = warp::get()
        .and(warp::path("ping"))
        .and(warp::path::end())
        .map(ping);
    let api_stop = warp::post()
        .and(warp::path("stop"))
        .and(warp::path::end())
        .map(stop);
    let api_logs = warp::get()
        .and(warp::path("logs"))
        .and(warp::path::end())
        .map(get_logs);

    warp::serve(api_ping.or(start_route()).or(api_stop).or(api_logs))
        .run(([127, 0, 0, 1], LISTEN_PORT))
        .await;

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn start_rejects_caller_supplied_binary_paths() {
        let response = warp::test::request()
            .method("POST")
            .path("/start")
            .header("content-type", "application/json")
            .body(r#"{"port":1234,"path":"other.exe"}"#)
            .reply(&start_route())
            .await;

        assert_eq!(response.status(), warp::http::StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn start_rejects_zero_port_before_launching() {
        let response = warp::test::request()
            .method("POST")
            .path("/start")
            .header("content-type", "application/json")
            .body(r#"{"port":0}"#)
            .reply(&start_route())
            .await;

        assert_eq!(response.body().as_ref(), b"Invalid core IPC port");
    }
}
