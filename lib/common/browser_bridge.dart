import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

const browserBridgePreferenceKey = 'browserBridgeEnabled';

class DesktopBrowserBridge {
  DesktopBrowserBridge(this.onCommand);

  final Future<Map<String, String>> Function(String, {String? origin}) onCommand;
  HttpServer? _server;
  File? _endpoint;

  Future<void> start() async {
    if (_server != null) return;
    final env = Platform.environment;
    final base = Platform.isMacOS
        ? p.join(env['HOME'] ?? '', 'Library', 'Application Support')
        : env['LOCALAPPDATA'] ?? '';
    if (!p.isAbsolute(base))
      throw StateError('Browser bridge directory unavailable');
    final directory = Directory(p.join(base, 'FlClashX Browser Bridge'));
    if (await FileSystemEntity.type(directory.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw StateError('Browser bridge directory is a symbolic link');
    }
    await directory.create(recursive: true);
    if (Platform.isMacOS) {
      final result = await Process.run('/bin/chmod', ['700', directory.path]);
      if (result.exitCode != 0)
        throw StateError('Browser bridge permissions unavailable');
    }
    final random = Random.secure();
    final token = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final endpoint = File(p.join(directory.path, 'endpoint.json'));
    final temporary = await directory.createTemp('publish-');
    HttpServer? opened;
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      opened = server;
      final staged = File(p.join(temporary.path, 'endpoint.json'));
      await staged
          .writeAsString(jsonEncode({'port': server.port, 'token': token}));
      if (Platform.isMacOS) {
        final result = await Process.run('/bin/chmod', ['600', staged.path]);
        if (result.exitCode != 0)
          throw StateError('Browser bridge token is not private');
      }
      await staged.rename(endpoint.path);
      _endpoint = endpoint;
      _server = server;
      server.listen((request) {
        // A browser request with an Origin header cannot invoke this API.
        if (request.method != 'POST' ||
            request.headers[HttpHeaders.hostHeader]?.singleOrNull !=
                '127.0.0.1:${server.port}' ||
            request.headers['origin'] != null ||
            request.contentLength > 0 ||
            request.headers['transfer-encoding'] != null ||
            !_matchesToken(
                request.headers[HttpHeaders.authorizationHeader]?.singleOrNull,
                token)) {
          request.response.statusCode = HttpStatus.forbidden;
          unawaited(request.response.close());
          return;
        }
        unawaited(_respond(request));
      });
    } catch (_) {
      await opened?.close(force: true);
      rethrow;
    } finally {
      try {
        await temporary.delete(recursive: true);
      } on FileSystemException {
        // The private staging directory contains no live endpoint.
      }
    }
  }

  bool _matchesToken(String? supplied, String token) {
    final expected = 'Bearer $token';
    if (supplied == null || supplied.length != expected.length) return false;
    var difference = 0;
    for (var index = 0; index < expected.length; index++) {
      difference |= supplied.codeUnitAt(index) ^ expected.codeUnitAt(index);
    }
    return difference == 0;
  }

  Future<void> _respond(HttpRequest request) async {
    Map<String, String> reply;
    try {
      reply = switch (request.uri.path) {
        '/status' => await onCommand('status'),
        '/connect' => await onCommand('connect'),
        '/disconnect' => await onCommand('disconnect'),
        '/direct_prepare' => await onCommand('direct_prepare'),
        '/direct_open' => await onCommand(
            'direct_open',
            origin: request.uri.queryParameters['origin'],
          ),
        '/direct_stop' => await onCommand('direct_stop'),
        _ => {'error': 'invalid_request'},
      };
    } catch (_) {
      reply = {'error': 'operation_failed'};
    }
    try {
      request.response.headers.contentType = ContentType.json;
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.write(jsonEncode(reply));
      await request.response.close();
    } on IOException {
      // The short-lived browser host may close before the tunnel is ready.
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
    final endpoint = _endpoint;
    _endpoint = null;
    if (endpoint != null && await endpoint.exists()) {
      await endpoint.delete();
    }
  }
}
