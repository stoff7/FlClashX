# Windows x64 build

This fork builds the Windows application on GitHub Actions using
`.github/workflows/build-windows.yaml`. Each push to `feature/happ-subscription`
starts a build on `windows-2022`. The workflow also supports `workflow_dispatch`;
GitHub exposes manual dispatch once the workflow is present on the default branch.

The build uses Flutter 3.41.7, Go 1.26.0 and the runner's Rust/MSVC toolchain and
Inno Setup 6 compiler. It calls `dart setup.dart windows --arch amd64 --env stable`,
which compiles the pinned mihomo core with the REALITY version patch, the Windows
helper service, the Flutter app, a portable ZIP and an EXE installer.
The packages include the redistributable MSVC runtime DLLs needed to launch on
a Windows installation without developer tools.

## Constraints

- Target: Windows x64 (Intel/AMD), not Windows ARM64 or 32-bit Windows.
- Preserve Happ/Xray JSON subscription conversion and the REALITY patch.
- Build from committed sources; local macOS settings and personal subscription
  URLs are not build inputs.
- Use the dependencies pinned by `core/go.mod` and `services/helper/Cargo.lock`.
  Keep the original Go module cache unchanged; patch a writable copy using Dart
  file APIs and a separate, quoted Go module replacement path.
- The job needs only repository read permission and no signing secrets.
- Save build artifacts for 30 days. This workflow does not publish releases.

## Download

Open the successful **Build Windows** run in
<https://github.com/stoff7/FlClashX/actions>, then download
**FlClashX-windows-x64** from **Artifacts**. It contains:

- `FlClashX-windows-amd64-setup.exe`: installer.
- `FlClashX-windows-amd64.zip`: portable application; extract the whole ZIP and
  run `FlClashX.exe` with its accompanying files present.
- SHA-256 files and `BUILD.txt` identifying the source commit.

The packages are unsigned. Installation requires administrator access for the
Windows helper service.

## Local network recovery

When using the experimental Windows kill switch, you can also opt to keep
its block after a service failure. It arms when you connect and releases on
manual disconnect. The same policy installs IPv4 and IPv6 outbound packet
blocks for early boot. Windows loads the runtime filters when Base Filtering
Engine starts.

Close FlClashX. Run the following in an elevated PowerShell from the installed
helper's directory. The command can run while the helper service is stopped.

```powershell
sc.exe stop FlClashHelperService
.\FlClashHelperService.exe --recover-network
```

Wait for the service to stop before running recovery. The command removes the
reserved FlClashX persistent and boot-time Windows Filtering Platform objects. A repeated
run succeeds when the objects are already absent. The uninstaller runs the
same recovery and stops at this step if it fails.

## Acceptance checks

CI must pass `flutter test test/xray_test.dart`, compile the patched core and
helper, compile the Windows application, verify the bundled executables and MSVC
runtime DLLs, and create both packages with checksums.

On a Windows computer, install the EXE, launch the app, import a Happ subscription
and check connectivity in both system proxy and TUN modes. These interactive
checks must be recorded separately; compilation on a runner cannot establish
that the user's VPN subscription or network works.

For the persistent kill switch, use a Windows test machine with local console
access. Enable the option and connect in TUN mode. From an elevated PowerShell,
export the installed boot-time policy with
`netsh wfp show boottimepolicy file=flclashx-boot.xml`. Confirm that it lists
both FlClashX outbound packet filters. Observe IPv4, IPv6 and DNS externally
during a cold start and during a helper service failure. Check connectivity
after reconnecting the tunnel, including DHCP renewal and IPv6. Then verify
that a manual disconnect, elevated recovery with the service stopped, and
uninstall each remove both boot-time filters and restore regular networking.
Rearm between cases and confirm that another cold start after recovery allows
ordinary network access.
