#[cfg(any(test, all(feature = "windows-service", windows)))]
pub mod hub;
#[cfg(all(feature = "windows-service", windows))]
mod pipe;
#[cfg(all(feature = "windows-service", windows))]
pub mod windows;
#[cfg(all(feature = "windows-service", windows))]
mod guard;
#[cfg(all(feature = "windows-service", windows))]
pub use guard::recover_persistent;
