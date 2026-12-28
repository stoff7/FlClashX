import 'dart:convert';

import 'package:flclashx/common/proxy_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses VLESS Reality URI', () {
    const uri =
        'vless://11111111-2222-3333-4444-555555555555@example.com:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.cloudflare.com&fp=chrome&pbk=PUBKEY&sid=abcd&type=tcp#My%20VLESS';
    final res = ProxyParser.parse(uri, groups: ['VPN']);
    expect(res.errors, isEmpty);
    expect(res.proxies, hasLength(1));
    final p = res.proxies.first;
    expect(p.name, 'My VLESS');
    expect(p.groups, ['VPN']);
    expect(p.config['type'], 'vless');
    expect(p.config['server'], 'example.com');
    expect(p.config['port'], 443);
    expect(p.config['uuid'], '11111111-2222-3333-4444-555555555555');
    expect(p.config['flow'], 'xtls-rprx-vision');
    expect(p.config['servername'], 'www.cloudflare.com');
    expect(p.config['reality-opts'], {
      'public-key': 'PUBKEY',
      'short-id': 'abcd',
      'support-x25519mlkem768': true,
    });
  });

  test('parses VLESS WS TLS URI', () {
    const uri =
        'vless://uuid-1@ws.example.com:8443?type=ws&security=tls&sni=cdn.example.com&host=cdn.example.com&path=%2Fws#WS-Node';
    final res = ProxyParser.parse(uri);
    expect(res.errors, isEmpty);
    final cfg = res.proxies.single.config;
    expect(cfg['network'], 'ws');
    expect(cfg['tls'], isTrue);
    expect(cfg['ws-opts'], {
      'path': '/ws',
      'headers': {'Host': 'cdn.example.com'},
    });
  });

  test('parses VMess base64 JSON URI', () {
    final payload = base64.encode(utf8.encode(json.encode({
      'v': '2',
      'ps': 'VMess Test',
      'add': 'vm.example.com',
      'port': '443',
      'id': 'vm-uuid',
      'aid': '0',
      'scy': 'auto',
      'net': 'ws',
      'host': 'vm.example.com',
      'path': '/v',
      'tls': 'tls',
      'sni': 'vm.example.com',
    })));
    final res = ProxyParser.parse('vmess://$payload');
    expect(res.errors, isEmpty);
    final cfg = res.proxies.single.config;
    expect(cfg['name'], 'VMess Test');
    expect(cfg['type'], 'vmess');
    expect(cfg['server'], 'vm.example.com');
    expect(cfg['port'], 443);
    expect(cfg['tls'], isTrue);
  });

  test('parses Trojan URI', () {
    const uri = 'trojan://secret@tr.example.com:443?sni=tr.example.com&insecure=1#Trojan1';
    final res = ProxyParser.parse(uri);
    expect(res.errors, isEmpty);
    final cfg = res.proxies.single.config;
    expect(cfg['type'], 'trojan');
    expect(cfg['password'], 'secret');
    expect(cfg['sni'], 'tr.example.com');
    expect(cfg['skip-cert-verify'], isTrue);
  });

  test('parses Shadowsocks SIP002 and legacy URIs', () {
    final sip002Creds = base64Url.encode(utf8.encode('aes-256-gcm:pass123')).replaceAll('=', '');
    final sip002 = 'ss://$sip002Creds@ss.example.com:8388#SS-SIP002';
    final legacyPayload = base64.encode(utf8.encode('chacha20-ietf-poly1305:pw@old.example.com:9000'));
    final legacy = 'ss://$legacyPayload#SS-Legacy';

    final res = ProxyParser.parse('$sip002\n$legacy');
    expect(res.errors, isEmpty);
    expect(res.proxies, hasLength(2));
    expect(res.proxies[0].config['cipher'], 'aes-256-gcm');
    expect(res.proxies[0].config['password'], 'pass123');
    expect(res.proxies[1].config['server'], 'old.example.com');
    expect(res.proxies[1].config['port'], 9000);
  });

  test('parses Hysteria2, SOCKS5 and HTTP URIs', () {
    const input = '''
hy2://hpass@hy.example.com:443?sni=hy.example.com&obfs=salamander&obfs-password=opw#HY2
socks5://user:pass@127.0.0.1:1080#LocalSocks
http://10.0.0.1:8080#CorpHttp
''';
    final res = ProxyParser.parse(input);
    expect(res.errors, isEmpty);
    expect(res.proxies, hasLength(3));
    expect(res.proxies[0].config['type'], 'hysteria2');
    expect(res.proxies[0].config['obfs'], 'salamander');
    expect(res.proxies[1].config['type'], 'socks5');
    expect(res.proxies[1].config['username'], 'user');
    expect(res.proxies[1].config['password'], 'pass');
    expect(res.proxies[2].config['type'], 'http');
    expect(res.proxies[2].config['port'], 8080);
  });

  test('parses Clash YAML proxy snippet and reports invalid lines', () {
    const yaml = '''
- name: MyYAML
  type: socks5
  server: 192.168.1.5
  port: 1080
  udp: true
''';
    final res = ProxyParser.parse(yaml);
    expect(res.errors, isEmpty);
    expect(res.proxies.single.name, 'MyYAML');
    expect(res.proxies.single.config['port'], 1080);

    final bad = ProxyParser.parse('not-a-proxy\nsocks5://127.0.0.1:1080#OK');
    expect(bad.proxies, hasLength(1));
    expect(bad.errors, hasLength(1));
  });
}
