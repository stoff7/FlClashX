import 'dart:convert';

import 'package:flclashx/common/common.dart';
import 'package:flclashx/models/models.dart';

class ProxyParseResult {
  const ProxyParseResult({
    required this.proxies,
    required this.errors,
  });

  final List<CustomProxy> proxies;
  final List<String> errors;
}

class ProxyParser {
  const ProxyParser._();

  static const _knownTypes = {
    'vless',
    'vmess',
    'trojan',
    'ss',
    'ssr',
    'hysteria',
    'hysteria2',
    'hy2',
    'socks5',
    'http',
    'wireguard',
    'tuic',
    'anytls',
  };

  /// Parses multi-line share URIs (`vless://`, `vmess://`, `trojan://`, `ss://`,
  /// `hysteria2://`/`hy2://`, `socks5://`/`socks://`, `http://`/`https://`)
  /// and/or simple Clash YAML proxy snippets (`name: ...`, `type: ...`, ...).
  static ProxyParseResult parse(
    String input, {
    List<String> groups = const [],
  }) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return const ProxyParseResult(proxies: [], errors: []);
    }

    final proxies = <CustomProxy>[];
    final errors = <String>[];

    // If the input contains YAML proxy block syntax without URI lines, parse as YAML snippet(s).
    final lines = trimmed
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList();

    final hasUriLine = lines.any(_looksLikeUri);
    if (!hasUriLine && _looksLikeYamlSnippet(trimmed)) {
      _parseYamlSnippets(trimmed, groups, proxies, errors);
      return ProxyParseResult(proxies: proxies, errors: errors);
    }

    for (final line in lines) {
      if (line.startsWith('{') && line.endsWith('}')) {
        try {
          final map = _parseInlineFlowMap(line);
          if (map != null) {
            proxies.add(_toCustomProxy(map, groups, line));
            continue;
          }
        } catch (e) {
          errors.add('Не удалось разобрать YAML: $e');
          continue;
        }
      }

      try {
        final parsed = parseUri(line, groups: groups);
        if (parsed == null) {
          errors.add('Неподдерживаемый формат: ${_shortLine(line)}');
        } else {
          proxies.add(parsed);
        }
      } catch (e) {
        errors.add('Ошибка в "${_shortLine(line)}": $e');
      }
    }

    return ProxyParseResult(proxies: proxies, errors: errors);
  }

  static bool _looksLikeUri(String line) =>
      RegExp(r'^(vless|vmess|trojan|ss|hysteria2|hy2|socks5|socks|https?)://',
              caseSensitive: false)
          .hasMatch(line);

  static bool _looksLikeYamlSnippet(String text) =>
      RegExp(r'(?:^|\n)\s*-?\s*name\s*:', caseSensitive: false)
          .hasMatch(text) ||
      (text.startsWith('{') && text.endsWith('}'));

  static String _shortLine(String line) =>
      line.length <= 42 ? line : '${line.substring(0, 42)}…';

  static CustomProxy? parseUri(
    String raw, {
    List<String> groups = const [],
  }) {
    final line = raw.trim();
    final schemeEnd = line.indexOf('://');
    if (schemeEnd <= 0) return null;
    final scheme = line.substring(0, schemeEnd).toLowerCase();

    final config = switch (scheme) {
      'vless' => _parseVless(line),
      'vmess' => _parseVmess(line),
      'trojan' => _parseTrojan(line),
      'ss' => _parseShadowsocks(line),
      'hysteria2' || 'hy2' => _parseHysteria2(line),
      'socks5' || 'socks' => _parseSocks5(line),
      'http' || 'https' => _parseHttp(line, isHttps: scheme == 'https'),
      _ => null,
    };
    if (config == null) return null;
    return _toCustomProxy(config, groups, line);
  }

  static CustomProxy _toCustomProxy(
    Map<String, dynamic> config,
    List<String> groups,
    String sourceUri,
  ) {
    final name = (config['name']?.toString().trim().isNotEmpty == true)
        ? config['name'].toString().trim()
        : '${config['type']}-${config['server']}:${config['port']}';
    config['name'] = name;
    return CustomProxy(
      id: utils.uuidV4,
      name: name,
      config: config,
      enabled: true,
      groups: List<String>.from(groups),
      sourceUri: sourceUri,
    );
  }

  static String _decodeFragment(Uri uri, String fallback) {
    if (uri.fragment.isEmpty) return fallback;
    try {
      final decoded = Uri.decodeComponent(uri.fragment).trim();
      return decoded.isEmpty ? fallback : decoded;
    } catch (_) {
      return uri.fragment.trim().isEmpty ? fallback : uri.fragment.trim();
    }
  }

  static bool _isTruthy(String? v) =>
      v == '1' || v?.toLowerCase() == 'true' || v?.toLowerCase() == 'yes';

  static Map<String, dynamic> _parseVless(String line) {
    final uri = Uri.parse(line);
    if (uri.host.isEmpty || uri.port <= 0) {
      throw const FormatException('нужны host и port');
    }
    final uuid = Uri.decodeComponent(uri.userInfo);
    if (uuid.isEmpty) {
      throw const FormatException('отсутствует UUID');
    }
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, 'vless-${uri.host}:${uri.port}');
    final proxy = <String, dynamic>{
      'name': name,
      'type': 'vless',
      'server': uri.host,
      'port': uri.port,
      'uuid': uuid,
      'udp': true,
    };

    final flow = q['flow'];
    if (flow != null && flow.isNotEmpty) proxy['flow'] = flow;

    var network = (q['type'] ?? q['network'] ?? 'tcp').toLowerCase();
    if (network == 'raw') network = 'tcp';
    proxy['network'] = network == 'httpupgrade' ? 'ws' : network;

    switch (network) {
      case 'ws':
        proxy['ws-opts'] = {
          'path': q['path'] ?? '/',
          if (q['host']?.isNotEmpty == true) 'headers': {'Host': q['host']},
        };
      case 'httpupgrade':
        proxy['ws-opts'] = {
          'path': q['path'] ?? '/',
          'v2ray-http-upgrade': true,
          if (q['host']?.isNotEmpty == true) 'headers': {'Host': q['host']},
        };
      case 'grpc':
        proxy['grpc-opts'] = {
          'grpc-service-name': q['serviceName'] ?? q['service-name'] ?? '',
        };
      case 'xhttp':
        proxy['xhttp-opts'] = {
          if (q['path'] != null) 'path': q['path'],
          if (q['host'] != null) 'host': q['host'],
          if (q['mode'] != null) 'mode': q['mode'],
        };
    }

    final security = (q['security'] ?? 'none').toLowerCase();
    if (security == 'tls' || security == 'reality') {
      proxy['tls'] = true;
      final sni = q['sni'] ?? q['peer'];
      if (sni != null && sni.isNotEmpty) proxy['servername'] = sni;
      final fp = q['fp'];
      if (fp != null && fp.isNotEmpty) proxy['client-fingerprint'] = fp;
      final alpn = q['alpn'];
      if (alpn != null && alpn.isNotEmpty) {
        proxy['alpn'] =
            alpn.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      }
      if (_isTruthy(q['allowInsecure']) || _isTruthy(q['insecure'])) {
        proxy['skip-cert-verify'] = true;
      }
      if (security == 'reality') {
        proxy['reality-opts'] = {
          'public-key': q['pbk'] ?? '',
          'short-id': q['sid'] ?? '',
          'support-x25519mlkem768': true,
        };
      }
    }
    return proxy;
  }

  static Map<String, dynamic> _parseVmess(String line) {
    final encoded = line.substring('vmess://'.length).trim();
    final decoded = utf8.decode(_decodeBase64(encoded));
    final jsonMap = json.decode(decoded) as Map<String, dynamic>;
    final server = jsonMap['add']?.toString() ?? '';
    final port = int.tryParse(jsonMap['port']?.toString() ?? '') ?? 0;
    final uuid = jsonMap['id']?.toString() ?? '';
    if (server.isEmpty || port <= 0 || uuid.isEmpty) {
      throw const FormatException('неполные поля vmess JSON');
    }
    final name = (jsonMap['ps']?.toString().trim().isNotEmpty == true)
        ? jsonMap['ps'].toString().trim()
        : 'vmess-$server:$port';
    final network = (jsonMap['net']?.toString() ?? 'tcp').toLowerCase();
    final proxy = <String, dynamic>{
      'name': name,
      'type': 'vmess',
      'server': server,
      'port': port,
      'uuid': uuid,
      'alterId': int.tryParse(jsonMap['aid']?.toString() ?? '0') ?? 0,
      'cipher': (jsonMap['scy']?.toString().isNotEmpty == true)
          ? jsonMap['scy'].toString()
          : 'auto',
      'udp': true,
      'network': network == 'httpupgrade' ? 'ws' : network,
    };

    final host = jsonMap['host']?.toString();
    final path = jsonMap['path']?.toString();
    switch (network) {
      case 'ws':
        proxy['ws-opts'] = {
          'path': (path != null && path.isNotEmpty) ? path : '/',
          if (host != null && host.isNotEmpty) 'headers': {'Host': host},
        };
      case 'httpupgrade':
        proxy['ws-opts'] = {
          'path': (path != null && path.isNotEmpty) ? path : '/',
          'v2ray-http-upgrade': true,
          if (host != null && host.isNotEmpty) 'headers': {'Host': host},
        };
      case 'grpc':
        proxy['grpc-opts'] = {
          'grpc-service-name': path ?? '',
        };
    }

    final tls = jsonMap['tls']?.toString().toLowerCase();
    if (tls == 'tls' || tls == 'true' || tls == '1') {
      proxy['tls'] = true;
      final sni = jsonMap['sni']?.toString();
      if (sni != null && sni.isNotEmpty) proxy['servername'] = sni;
      final fp = jsonMap['fp']?.toString();
      if (fp != null && fp.isNotEmpty) proxy['client-fingerprint'] = fp;
      final alpn = jsonMap['alpn']?.toString();
      if (alpn != null && alpn.isNotEmpty) {
        proxy['alpn'] =
            alpn.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      }
    }
    return proxy;
  }

  static Map<String, dynamic> _parseTrojan(String line) {
    final uri = Uri.parse(line);
    if (uri.host.isEmpty || uri.port <= 0) {
      throw const FormatException('нужны host и port');
    }
    final password = Uri.decodeComponent(uri.userInfo);
    if (password.isEmpty) {
      throw const FormatException('отсутствует пароль');
    }
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, 'trojan-${uri.host}:${uri.port}');
    final network = (q['type'] ?? q['network'] ?? 'tcp').toLowerCase();
    final proxy = <String, dynamic>{
      'name': name,
      'type': 'trojan',
      'server': uri.host,
      'port': uri.port,
      'password': password,
      'udp': true,
      if (network != 'tcp') 'network': network,
    };

    final sni = q['sni'] ?? q['peer'];
    if (sni != null && sni.isNotEmpty) proxy['sni'] = sni;
    final fp = q['fp'];
    if (fp != null && fp.isNotEmpty) proxy['client-fingerprint'] = fp;
    final alpn = q['alpn'];
    if (alpn != null && alpn.isNotEmpty) {
      proxy['alpn'] =
          alpn.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    if (_isTruthy(q['allowInsecure']) || _isTruthy(q['insecure'])) {
      proxy['skip-cert-verify'] = true;
    }

    switch (network) {
      case 'ws':
        proxy['ws-opts'] = {
          'path': q['path'] ?? '/',
          if (q['host']?.isNotEmpty == true) 'headers': {'Host': q['host']},
        };
      case 'grpc':
        proxy['grpc-opts'] = {
          'grpc-service-name': q['serviceName'] ?? q['service-name'] ?? '',
        };
    }
    return proxy;
  }

  static Map<String, dynamic> _parseShadowsocks(String line) {
    var rest = line.substring('ss://'.length);
    String? fragment;
    final hashIndex = rest.indexOf('#');
    if (hashIndex >= 0) {
      fragment = rest.substring(hashIndex + 1);
      rest = rest.substring(0, hashIndex);
    }
    final queryIndex = rest.indexOf('?');
    if (queryIndex >= 0) {
      rest = rest.substring(0, queryIndex);
    }

    String method;
    String password;
    String host;
    int port;

    final atIndex = rest.lastIndexOf('@');
    if (atIndex >= 0) {
      // SIP002: ss://base64(method:pass)@host:port or ss://method:pass@host:port
      final userPart = rest.substring(0, atIndex);
      final hostPart = rest.substring(atIndex + 1);
      final uriHost = Uri.parse('ss://$hostPart');
      host = uriHost.host;
      port = uriHost.port;

      String decodedCreds;
      if (userPart.contains(':')) {
        decodedCreds = Uri.decodeComponent(userPart);
      } else {
        decodedCreds = utf8.decode(_decodeBase64(Uri.decodeComponent(userPart)));
      }
      final colon = decodedCreds.indexOf(':');
      if (colon <= 0) {
        throw const FormatException('некорректные данные method:password');
      }
      method = decodedCreds.substring(0, colon);
      password = decodedCreds.substring(colon + 1);
    } else {
      // Legacy: ss://base64(method:pass@host:port)
      final decoded = utf8.decode(_decodeBase64(rest));
      final innerAt = decoded.lastIndexOf('@');
      if (innerAt <= 0) {
        throw const FormatException('некорректная legacy-ссылка ss://');
      }
      final creds = decoded.substring(0, innerAt);
      final hostPart = decoded.substring(innerAt + 1);
      final colon = creds.indexOf(':');
      if (colon <= 0) {
        throw const FormatException('некорректные данные method:password');
      }
      method = creds.substring(0, colon);
      password = creds.substring(colon + 1);
      final uriHost = Uri.parse('ss://$hostPart');
      host = uriHost.host;
      port = uriHost.port;
    }

    if (host.isEmpty || port <= 0) {
      throw const FormatException('нужны host и port');
    }
    var name = 'ss-$host:$port';
    if (fragment != null && fragment.isNotEmpty) {
      try {
        name = Uri.decodeComponent(fragment).trim();
      } catch (_) {
        name = fragment.trim();
      }
    }
    return {
      'name': name.isEmpty ? 'ss-$host:$port' : name,
      'type': 'ss',
      'server': host,
      'port': port,
      'cipher': method,
      'password': password,
      'udp': true,
    };
  }

  static Map<String, dynamic> _parseHysteria2(String line) {
    final uri = Uri.parse(line);
    if (uri.host.isEmpty || uri.port <= 0) {
      throw const FormatException('нужны host и port');
    }
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, 'hy2-${uri.host}:${uri.port}');
    final proxy = <String, dynamic>{
      'name': name,
      'type': 'hysteria2',
      'server': uri.host,
      'port': uri.port,
      'password': Uri.decodeComponent(uri.userInfo),
    };
    final sni = q['sni'];
    if (sni != null && sni.isNotEmpty) proxy['sni'] = sni;
    if (_isTruthy(q['insecure'])) proxy['skip-cert-verify'] = true;
    final obfs = q['obfs'];
    if (obfs != null && obfs.isNotEmpty) proxy['obfs'] = obfs;
    final obfsPassword = q['obfs-password'];
    if (obfsPassword != null && obfsPassword.isNotEmpty) {
      proxy['obfs-password'] = obfsPassword;
    }
    final alpn = q['alpn'];
    if (alpn != null && alpn.isNotEmpty) {
      proxy['alpn'] =
          alpn.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    final ports = q['mport'] ?? q['ports'];
    if (ports != null && ports.isNotEmpty) proxy['ports'] = ports;
    return proxy;
  }

  static Map<String, dynamic> _parseSocks5(String line) {
    final uri = Uri.parse(line);
    if (uri.host.isEmpty || uri.port <= 0) {
      throw const FormatException('нужны host и port');
    }
    final name = _decodeFragment(uri, 'socks5-${uri.host}:${uri.port}');
    final proxy = <String, dynamic>{
      'name': name,
      'type': 'socks5',
      'server': uri.host,
      'port': uri.port,
      'udp': true,
    };
    _applyBasicAuth(proxy, uri);
    return proxy;
  }

  static Map<String, dynamic> _parseHttp(String line, {required bool isHttps}) {
    final uri = Uri.parse(line);
    if (uri.host.isEmpty || uri.port <= 0) {
      throw const FormatException('нужны host и port');
    }
    final name = _decodeFragment(
      uri,
      '${isHttps ? 'https' : 'http'}-${uri.host}:${uri.port}',
    );
    final proxy = <String, dynamic>{
      'name': name,
      'type': 'http',
      'server': uri.host,
      'port': uri.port,
      if (isHttps) 'tls': true,
    };
    _applyBasicAuth(proxy, uri);
    return proxy;
  }

  static void _applyBasicAuth(Map<String, dynamic> proxy, Uri uri) {
    if (uri.userInfo.isEmpty) return;
    final colon = uri.userInfo.indexOf(':');
    if (colon < 0) {
      proxy['username'] = Uri.decodeComponent(uri.userInfo);
    } else {
      proxy['username'] = Uri.decodeComponent(uri.userInfo.substring(0, colon));
      proxy['password'] = Uri.decodeComponent(uri.userInfo.substring(colon + 1));
    }
  }

  static List<int> _decodeBase64(String input) {
    var normalized = input.trim().replaceAll('-', '+').replaceAll('_', '/');
    final rem = normalized.length % 4;
    if (rem != 0) {
      normalized = normalized.padRight(normalized.length + (4 - rem), '=');
    }
    return base64.decode(normalized);
  }

  static void _parseYamlSnippets(
    String text,
    List<String> groups,
    List<CustomProxy> proxies,
    List<String> errors,
  ) {
    final blocks = <Map<String, dynamic>>[];
    Map<String, dynamic>? current;
    final lines = text.split(RegExp(r'\r?\n'));
    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#') || trimmed == 'proxies:') {
        continue;
      }
      if (trimmed.startsWith('-')) {
        if (current != null && current.isNotEmpty) {
          blocks.add(current);
          current = null;
        }
        final rest = trimmed.substring(1).trim();
        if (rest.startsWith('{') && rest.endsWith('}')) {
          final flow = _parseInlineFlowMap(rest);
          if (flow != null) blocks.add(flow);
          continue;
        }
        current = {};
        if (rest.isNotEmpty) _assignYamlKeyValue(current, rest);
        continue;
      }
      if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
        if (current != null && current.isNotEmpty) {
          blocks.add(current);
          current = null;
        }
        final flow = _parseInlineFlowMap(trimmed);
        if (flow != null) blocks.add(flow);
        continue;
      }
      current ??= {};
      _assignYamlKeyValue(current, trimmed);
    }
    if (current != null && current.isNotEmpty) blocks.add(current);

    for (final block in blocks) {
      final type = block['type']?.toString().toLowerCase();
      final server = block['server']?.toString();
      final port = block['port'];
      if (type == null || !_knownTypes.contains(type)) {
        errors.add('Неизвестный тип прокси в YAML: ${type ?? "?"}');
        continue;
      }
      if (server == null || server.isEmpty || port == null) {
        errors.add('В YAML не указаны server или port');
        continue;
      }
      proxies.add(_toCustomProxy(block, groups, text));
    }
    if (blocks.isEmpty) {
      errors.add('Не удалось найти описание прокси в YAML');
    }
  }

  static Map<String, dynamic>? _parseInlineFlowMap(String text) {
    final inner = text.substring(1, text.length - 1).trim();
    if (inner.isEmpty) return null;
    final map = <String, dynamic>{};
    for (final part in inner.split(',')) {
      _assignYamlKeyValue(map, part.trim());
    }
    return map;
  }

  static void _assignYamlKeyValue(Map<String, dynamic> map, String line) {
    final colon = line.indexOf(':');
    if (colon <= 0) return;
    final key = line.substring(0, colon).trim();
    final rawVal = line.substring(colon + 1).trim();
    map[key] = _parseScalar(rawVal);
  }

  static dynamic _parseScalar(String raw) {
    if ((raw.startsWith('"') && raw.endsWith('"')) ||
        (raw.startsWith("'") && raw.endsWith("'"))) {
      return raw.substring(1, raw.length - 1);
    }
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    final intVal = int.tryParse(raw);
    if (intVal != null) return intVal;
    return raw;
  }
}
