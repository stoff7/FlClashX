import 'package:flclashx/common/site_route_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('browser can request an exact or suffix domain rule', () {
    for (final scope in ['exact', 'suffix']) {
      final result = parseSiteRouteLink(
        Uri.parse('flclashx-site://route?host=News.Example.test&scope=$scope'),
      );
      expect(result, (host: 'news.example.test', includeSubdomains: scope == 'suffix'));
    }
  });

  test('rejects rule injection, duplicate fields and unexpected commands', () {
    for (final link in [
      'flclashx-site://route?host=example.test%2CDIRECT&scope=exact',
      'flclashx-site://route?host=example.test%0A&scope=exact',
      'flclashx-site://route?host=example.test&host=other.test&scope=exact',
      'flclashx-site://route?host=example.test&scope=exact&group=DIRECT',
      'flclashx-site://route?host=192.0.2.1&scope=exact',
      'flclashx-site://install-config?host=example.test&scope=exact',
      'https://route?host=example.test&scope=exact',
    ]) {
      expect(parseSiteRouteLink(Uri.parse(link)), isNull, reason: link);
    }
  });
}
