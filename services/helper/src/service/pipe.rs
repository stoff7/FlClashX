use super::hub::dispatch;

use std::io;
use std::os::windows::io::AsRawHandle;
use std::path::Path;
use std::ptr::null_mut;
use std::time::Duration;

use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::windows::named_pipe::{NamedPipeServer, ServerOptions};
use tokio::sync::Notify;
use tokio::time::timeout;
use windows_sys::Win32::Foundation::{
    CloseHandle, LocalFree, ERROR_NO_DATA, ERROR_PIPE_NOT_CONNECTED, HANDLE,
};
use windows_sys::Win32::Security::Authorization::ConvertStringSecurityDescriptorToSecurityDescriptorW;
use windows_sys::Win32::Security::SECURITY_ATTRIBUTES;
use windows_sys::Win32::System::Pipes::GetNamedPipeClientProcessId;
use windows_sys::Win32::System::Threading::{
    OpenProcess, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION,
};

const PIPE_NAME: &str = r"\\.\pipe\FlClashX.Helper.v4";
const MAX_REQUEST: u32 = 4096;

// SYSTEM owns the pipe. Interactive users may read and write data, but cannot
// create a server instance. Grant FILE_GENERIC_READ and FILE_WRITE_DATA.
// The peer image is checked separately.
const PIPE_ACL: &str = "D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;0x0012008B;;;IU)";

fn create_pipe(name: &str, first_instance: bool) -> io::Result<NamedPipeServer> {
    let descriptor_string: Vec<u16> = PIPE_ACL.encode_utf16().chain([0]).collect();
    let mut descriptor = null_mut();
    let converted = unsafe {
        ConvertStringSecurityDescriptorToSecurityDescriptorW(
            descriptor_string.as_ptr(),
            1,
            &mut descriptor,
            null_mut(),
        )
    };
    if converted == 0 {
        return Err(io::Error::last_os_error());
    }
    let mut attributes = SECURITY_ATTRIBUTES {
        nLength: std::mem::size_of::<SECURITY_ATTRIBUTES>() as u32,
        lpSecurityDescriptor: descriptor,
        bInheritHandle: 0,
    };
    let pipe = unsafe {
        ServerOptions::new()
            .first_pipe_instance(first_instance)
            .reject_remote_clients(true)
            .create_with_security_attributes_raw(
                name,
                (&mut attributes as *mut SECURITY_ATTRIBUTES).cast(),
            )
    };
    unsafe { LocalFree(descriptor as _) };
    pipe
}

fn strip_verbatim_prefix(path: &str) -> &str {
    path.strip_prefix(r"\\?\").unwrap_or(path)
}

fn paths_match(actual: &str, expected: &Path) -> bool {
    if let (Ok(canon_actual), Ok(canon_expected)) =
        (std::fs::canonicalize(actual), std::fs::canonicalize(expected))
    {
        let a = canon_actual.to_string_lossy();
        let e = canon_expected.to_string_lossy();
        return strip_verbatim_prefix(&a).eq_ignore_ascii_case(strip_verbatim_prefix(&e));
    }
    let expected_str = expected.to_string_lossy();
    strip_verbatim_prefix(actual).eq_ignore_ascii_case(strip_verbatim_prefix(&expected_str))
}

fn verify_peer(pipe: &NamedPipeServer, expected: &Path) -> bool {
    let mut pid = 0;
    let ok = unsafe { GetNamedPipeClientProcessId(pipe.as_raw_handle() as HANDLE, &mut pid) };
    if ok == 0 || pid == 0 {
        return false;
    }
    let process = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
    if process == 0 {
        return false;
    }
    let mut path = vec![0u16; 32768];
    let mut size = path.len() as u32;
    let ok = unsafe { QueryFullProcessImageNameW(process, 0, path.as_mut_ptr(), &mut size) };
    unsafe { CloseHandle(process) };
    if ok == 0 {
        return false;
    }
    let Ok(path) = String::from_utf16(&path[..size as usize]) else {
        return false;
    };
    paths_match(&path, expected)
}

async fn read_request(pipe: &mut NamedPipeServer) -> io::Result<Vec<u8>> {
    let len = pipe.read_u32_le().await?;
    if len == 0 || len > MAX_REQUEST {
        return Err(io::ErrorKind::InvalidData.into());
    }
    let mut message = vec![0; len as usize];
    pipe.read_exact(&mut message).await?;
    Ok(message)
}

async fn write_response(pipe: &mut NamedPipeServer, response: &str) -> io::Result<()> {
    pipe.write_u32_le(response.len() as u32).await?;
    pipe.write_all(response.as_bytes()).await?;
    // DisconnectNamedPipe discards unread bytes. Wait for the client to read.
    pipe.read_u8().await?;
    Ok(())
}

pub async fn run_service(shutdown: &Notify) -> anyhow::Result<()> {
    let client = std::env::current_exe()?.with_file_name("FlClashX.exe");
    run_service_on(PIPE_NAME, &client, shutdown).await
}

async fn run_service_on(
    pipe_name: &str,
    client: &Path,
    shutdown: &Notify,
) -> anyhow::Result<()> {
    let mut pipe = create_pipe(pipe_name, true)?;
    loop {
        let connection = tokio::select! {
            biased;
            _ = shutdown.notified() => return Ok(()),
            result = pipe.connect() => result,
        };
        // Create the next listening instance before handling or dropping the
        // current one so the pipe name stays continuously live and every client
        // gets a fresh NamedPipeServer state machine.
        let next_pipe = create_pipe(pipe_name, false)?;
        let mut current = std::mem::replace(&mut pipe, next_pipe);
        if let Err(error) = connection {
            if error.raw_os_error() != Some(ERROR_NO_DATA as i32) {
                return Err(error.into());
            }
            let _ = disconnect(&current);
            continue;
        }
        if verify_peer(&current, client) {
            if let Ok(Ok(message)) =
                timeout(Duration::from_secs(2), read_request(&mut current)).await
            {
                let response = tokio::task::spawn_blocking(move || dispatch(&message)).await?;
                let _ = timeout(
                    Duration::from_secs(2),
                    write_response(&mut current, &response),
                )
                .await;
            }
        }
        let _ = disconnect(&current);
        drop(current);
    }
}

fn disconnect(pipe: &NamedPipeServer) -> io::Result<()> {
    match pipe.disconnect() {
        Err(error) if error.raw_os_error() == Some(ERROR_PIPE_NOT_CONNECTED as i32) => Ok(()),
        result => result,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs::OpenOptions;
    use std::os::windows::fs::OpenOptionsExt;
    use std::os::windows::io::IntoRawHandle;
    use tokio::net::windows::named_pipe::NamedPipeClient;

    #[test]
    fn paths_match_ignores_verbatim_prefix_and_case() {
        let expected = Path::new(r"C:\Program Files\FlClashX\FlClashX.exe");
        assert!(paths_match(
            r"\\?\c:\program files\flclashx\flclashx.exe",
            expected
        ));
        assert!(paths_match(
            r"C:\Program Files\FlClashX\FLCLASHX.EXE",
            Path::new(r"\\?\C:\Program Files\FlClashX\FlClashX.exe")
        ));
        assert!(!paths_match(
            r"C:\Program Files\Other\FlClashX.exe",
            expected
        ));
    }

    async fn call_test_pipe(name: &str, request: &[u8]) -> anyhow::Result<Vec<u8>> {
        // GENERIC_READ | FILE_WRITE_DATA, without FILE_CREATE_PIPE_INSTANCE.
        let file = OpenOptions::new()
            .access_mode(0x8000_0002)
            .custom_flags(0x4000_0000) // FILE_FLAG_OVERLAPPED
            .open(name)?;
        let mut client = unsafe { NamedPipeClient::from_raw_handle(file.into_raw_handle())? };
        timeout(Duration::from_secs(2), async {
            client.write_u32_le(request.len() as u32).await?;
            client.write_all(request).await?;
            let size = client.read_u32_le().await?;
            let mut response = vec![0; size as usize];
            client.read_exact(&mut response).await?;
            client.write_u8(1).await?;
            Ok::<_, io::Error>(response)
        })
        .await?
        .map_err(Into::into)
    }

    #[tokio::test]
    async fn verifies_peer_and_delivers_a_framed_response() -> anyhow::Result<()> {
        let name = format!(r"\\.\pipe\FlClashX.Helper.Test.{}", std::process::id());
        let mut server = create_pipe(&name, true)?;
        // GENERIC_READ | FILE_WRITE_DATA, without FILE_CREATE_PIPE_INSTANCE.
        let file = OpenOptions::new()
            .access_mode(0x8000_0002)
            .custom_flags(0x4000_0000) // FILE_FLAG_OVERLAPPED
            .open(&name)?;
        let mut client = unsafe { NamedPipeClient::from_raw_handle(file.into_raw_handle())? };
        server.connect().await?;

        let actual = std::env::current_exe()?;
        assert!(verify_peer(&server, &actual));
        assert!(!verify_peer(&server, &actual.with_file_name("other.exe")));

        timeout(Duration::from_secs(2), async {
            let client_exchange = async {
                let request = br#"{"command":"ping"}"#;
                client.write_u32_le(request.len() as u32).await?;
                client.write_all(request).await?;
                let size = client.read_u32_le().await?;
                let mut response = vec![0; size as usize];
                client.read_exact(&mut response).await?;
                assert!(response.starts_with(b"4:"));
                client.write_u8(1).await
            };
            let server_exchange = async {
                let request = read_request(&mut server).await?;
                write_response(&mut server, &dispatch(&request)).await
            };
            tokio::try_join!(client_exchange, server_exchange)
        })
        .await??;

        Ok(())
    }

    #[tokio::test]
    async fn handles_multiple_sequential_clients() -> anyhow::Result<()> {
        let name = format!(
            r"\\.\pipe\FlClashX.Helper.Test.Multi.{}",
            std::process::id()
        );
        let client_exe = std::env::current_exe()?;
        let shutdown = std::sync::Arc::new(Notify::new());
        let server_shutdown = std::sync::Arc::clone(&shutdown);
        let server_name = name.clone();
        let server = tokio::spawn(async move {
            run_service_on(&server_name, &client_exe, &server_shutdown).await
        });

        let deadline = tokio::time::Instant::now() + Duration::from_secs(1);
        let mut last_err = None;
        let mut first = None;
        while tokio::time::Instant::now() < deadline {
            match call_test_pipe(&name, br#"{"command":"ping"}"#).await {
                Ok(resp) => {
                    first = Some(resp);
                    break;
                }
                Err(err) => {
                    last_err = Some(err);
                    tokio::time::sleep(Duration::from_millis(20)).await;
                }
            }
        }
        let first = first.unwrap_or_else(|| panic!("first ping failed: {last_err:?}"));
        assert!(first.starts_with(b"4:"));

        for i in 2..=5 {
            let resp = call_test_pipe(&name, br#"{"command":"ping"}"#).await?;
            assert!(
                resp.starts_with(b"4:"),
                "ping #{i} returned unexpected response: {:?}",
                String::from_utf8_lossy(&resp)
            );
        }

        let unknown = call_test_pipe(&name, br#"{"command":"unknown"}"#).await?;
        assert_eq!(unknown, b"Invalid helper request");

        shutdown.notify_one();
        timeout(Duration::from_secs(2), server).await???;
        Ok(())
    }
}
