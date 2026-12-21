import 'package:flclashx/enum/enum.dart';
import 'package:flclashx/models/models.dart';

class RuleParser {
  const RuleParser._();

  static final Set<String> _knownActions =
      RuleAction.values.map((e) => e.value).toSet();

  static final RegExp _ipv4Re =
      RegExp(r'^(\d{1,3}\.){3}\d{1,3}(/\d{1,2})?$');

  static final RegExp _ipv6Re = RegExp(r'^[0-9a-fA-F:]+(/\d{1,3})?$');

  /// Converts user-entered lines (domains, URLs, IP/CIDR, process names, or
  /// raw Clash rules) into [Rule] items targeting [target].
  static List<Rule> parseLines(
    String input, {
    required String target,
    bool exactDomain = false,
  }) {
    final result = <Rule>[];
    final cleanTarget = target.trim().isEmpty ? 'PROXY' : target.trim();

    for (final rawLine in input.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      if (_isRawClashRule(line)) {
        result.add(Rule.value(line));
        continue;
      }

      var candidate = line;
      if (candidate.startsWith('http://') || candidate.startsWith('https://')) {
        final uri = Uri.tryParse(candidate);
        if (uri != null && uri.host.isNotEmpty) {
          candidate = uri.host;
        }
      } else if (candidate.contains('/')) {
        // Keep CIDR ranges intact; strip URL paths from domains like example.com/path.
        if (!_ipv4Re.hasMatch(candidate) && !_ipv6Re.hasMatch(candidate)) {
          candidate = candidate.split('/').first;
        }
      }

      if (_ipv4Re.hasMatch(candidate)) {
        final cidr = candidate.contains('/') ? candidate : '$candidate/32';
        result.add(Rule.value('IP-CIDR,$cidr,$cleanTarget,no-resolve'));
        continue;
      }

      if (candidate.contains(':') && _ipv6Re.hasMatch(candidate)) {
        final cidr = candidate.contains('/') ? candidate : '$candidate/128';
        result.add(Rule.value('IP-CIDR6,$cidr,$cleanTarget,no-resolve'));
        continue;
      }

      final lower = candidate.toLowerCase();
      if (lower.endsWith('.exe') ||
          lower.endsWith('.app') ||
          !candidate.contains('.')) {
        result.add(Rule.value('PROCESS-NAME,$candidate,$cleanTarget'));
        continue;
      }

      if (candidate.startsWith('*.')) {
        candidate = candidate.substring(2);
      } else if (candidate.startsWith('.')) {
        candidate = candidate.substring(1);
      }

      final action = exactDomain ? 'DOMAIN' : 'DOMAIN-SUFFIX';
      result.add(Rule.value('$action,$candidate,$cleanTarget'));
    }

    return result;
  }

  static bool _isRawClashRule(String line) {
    final parts = line.split(',');
    if (parts.length < 3) return false;
    return _knownActions.contains(parts.first.trim().toUpperCase());
  }
}
