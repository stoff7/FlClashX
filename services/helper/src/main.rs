mod service;

#[cfg(all(feature = "windows-service", target_os = "windows"))]
fn main() -> windows_service::Result<()> {
    service::windows::main()
}

#[cfg(not(all(feature = "windows-service", target_os = "windows")))]
fn main() {
    eprintln!("The helper is installed as a Windows service.");
}
