import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

class DesktopDirectBrowser {
  Process? _process;
  Directory? _profile;
  String? _proxyAddress;

  Future<void> open(Uri site, String proxyAddress) async {
    final executable = await _findVivaldi();
    if (executable == null) throw StateError('vivaldi_missing');
    final existing = _profile;
    if (existing != null && _proxyAddress == proxyAddress) {
      // Vivaldi's process singleton forwards the new window to this profile.
      await Process.start(
        executable,
        _arguments(existing, proxyAddress, site),
        mode: ProcessStartMode.detached,
      );
      return;
    }

    close();
    final profile = await Directory.systemTemp.createTemp('flclashx-vivaldi-direct-');
    try {
      final process = await Process.start(
        executable,
        _arguments(profile, proxyAddress, site),
      );
      _process = process;
      _profile = profile;
      _proxyAddress = proxyAddress;
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      unawaited(process.exitCode.then((_) async {
        if (identical(_process, process)) _reset();
        await _deleteProfile(profile);
      }));
    } catch (_) {
      await _deleteProfile(profile);
      rethrow;
    }
  }

  void close() {
    final process = _process;
    _reset();
    process?.kill();
  }

  void _reset() {
    _process = null;
    _profile = null;
    _proxyAddress = null;
  }

  Future<void> _deleteProfile(Directory profile) async {
    try {
      await profile.delete(recursive: true);
    } on FileSystemException {
      // Vivaldi may still be releasing its profile locks on Windows.
    }
  }

  List<String> _arguments(Directory profile, String address, Uri site) => [
        '--user-data-dir=${profile.path}',
        '--incognito',
        '--no-first-run',
        '--new-window',
        '--proxy-server=http://$address',
        '--disable-quic',
        '--disable-background-networking',
        '--force-webrtc-ip-handling-policy=disable_non_proxied_udp',
        site.toString(),
      ];

  Future<String?> _findVivaldi() async {
    final env = Platform.environment;
    final candidates = Platform.isMacOS
        ? [
            '/Applications/Vivaldi.app/Contents/MacOS/Vivaldi',
            if (env['HOME'] case final home? when p.isAbsolute(home))
              p.join(home, 'Applications', 'Vivaldi.app', 'Contents', 'MacOS', 'Vivaldi'),
          ]
        : [
            for (final name in ['LOCALAPPDATA', 'ProgramFiles', 'ProgramFiles(x86)'])
              if (env[name] case final base? when p.isAbsolute(base))
                p.join(base, 'Vivaldi', 'Application', 'vivaldi.exe'),
          ];
    for (final candidate in candidates) {
      if (await File(candidate).exists()) return candidate;
    }
    return null;
  }
}
