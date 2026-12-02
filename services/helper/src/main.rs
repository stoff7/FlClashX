mod service;

#[cfg(all(feature = "windows-service", target_os = "windows"))]
fn main() -> windows_service::Result<()> {
    let mut args = std::env::args_os().skip(1);
    if let Some(command) = args.next() {
        if command != "--recover-network" || args.next().is_some() {
            eprintln!("Usage: FlClashHelperService.exe --recover-network");
            std::process::exit(2);
        }
        return match service::recover_persistent() {
            Ok(()) => Ok(()),
            Err(error) => {
                eprintln!("FlClashX network recovery failed: {error:#}");
                std::process::exit(1);
            }
        };
    }
    service::windows::main()
}

#[cfg(not(all(feature = "windows-service", target_os = "windows")))]
fn main() {
    eprintln!("The helper is installed as a Windows service.");
}
