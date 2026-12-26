import 'package:flclashx/models/models.dart';

/// Injects enabled [CustomProxy] entries from [overrideData] into [rawConfig]
/// and prepends them to target `select` proxy-groups so they survive
/// subscription updates.
void applyCustomProxiesOverlay(
  Map<String, dynamic> rawConfig,
  OverrideData overrideData, {
  bool scriptActive = false,
}) {
  if (!overrideData.enable || scriptActive) return;

  final enabledProxies =
      overrideData.proxies.where((p) => p.enabled).toList();
  if (enabledProxies.isEmpty) return;

  final proxies = List<dynamic>.from(
    rawConfig['proxies'] is List ? rawConfig['proxies'] as List : const [],
  );
  for (final custom in enabledProxies) {
    final entry = Map<String, dynamic>.from(custom.config)
      ..['name'] = custom.name;
    final existingIndex = proxies.indexWhere(
      (p) => p is Map && p['name'] == custom.name,
    );
    if (existingIndex >= 0) {
      proxies[existingIndex] = entry;
    } else {
      proxies.add(entry);
    }
  }
  rawConfig['proxies'] = proxies;

  final rawGroups = rawConfig['proxy-groups'];
  if (rawGroups is! List) return;

  final groups = [
    for (final g in rawGroups)
      g is Map ? Map<String, dynamic>.from(g) : g,
  ];

  // Auto-target: first non-hidden `select` group (e.g. 🛡️ VPN), plus GLOBAL.
  final autoTargets = <String>[];
  String? firstVisibleSelect;
  var hasGlobal = false;
  for (final g in groups) {
    if (g is! Map) continue;
    final name = g['name'];
    if (name is! String) continue;
    if (name == 'GLOBAL') {
      hasGlobal = true;
      continue;
    }
    if (firstVisibleSelect == null &&
        g['type'] == 'select' &&
        g['hidden'] != true) {
      firstVisibleSelect = name;
    }
  }
  if (firstVisibleSelect != null) autoTargets.add(firstVisibleSelect);
  if (hasGlobal) autoTargets.add('GLOBAL');

  for (final custom in enabledProxies) {
    final targets = custom.groups.isNotEmpty ? custom.groups : autoTargets;
    for (final g in groups) {
      if (g is! Map) continue;
      final groupName = g['name'];
      if (groupName is! String || !targets.contains(groupName)) continue;
      final members = List<dynamic>.from(
        g['proxies'] is List ? g['proxies'] as List : const [],
      );
      if (!members.contains(custom.name)) {
        members.insert(0, custom.name);
      }
      g['proxies'] = members;
    }
  }

  rawConfig['proxy-groups'] = groups;
}

const _builtInRuleTargets = <String>{
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
  'GLOBAL',
};

bool _isRuleOptionToken(String token) {
  final lower = token.trim().toLowerCase();
  return lower == 'no-resolve' || lower == 'src';
}

String? _extractRuleTarget(String rule) {
  final commaIndex = rule.indexOf(',');
  if (commaIndex <= 0) return null;
  final type = rule.substring(0, commaIndex).trim().toUpperCase();
  if (type == 'SUB-RULE') return null;

  if (type == 'AND' || type == 'OR' || type == 'NOT') {
    final closeParen = rule.lastIndexOf(')');
    if (closeParen < 0) return null;
    final tailStart = rule.indexOf(',', closeParen);
    if (tailStart < 0) return null;
    final tailParts = rule
        .substring(tailStart + 1)
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    while (tailParts.isNotEmpty && _isRuleOptionToken(tailParts.last)) {
      tailParts.removeLast();
    }
    return tailParts.isEmpty ? null : tailParts.last;
  }

  final parts = rule.split(',').map((p) => p.trim()).toList();
  if (type == 'MATCH') {
    return parts.length >= 2 && parts[1].isNotEmpty ? parts[1] : null;
  }

  while (parts.length > 2 && _isRuleOptionToken(parts.last)) {
    parts.removeLast();
  }
  if (parts.length >= 3 && parts.last.isNotEmpty) {
    return parts.last;
  }
  return null;
}

/// Filters override [rules] so only rules whose target exists in [rawConfig]
/// (`proxies`, `proxy-groups`, or built-in targets) are applied. Prevents a
/// single stale override rule from making mihomo reject the entire profile.
List<String> filterValidOverrideRules(
  List<String> rules,
  Map<String, dynamic> rawConfig, {
  void Function(String rule, String target)? onSkipped,
}) {
  final validTargets = <String>{..._builtInRuleTargets};

  final rawProxies = rawConfig['proxies'];
  if (rawProxies is List) {
    for (final p in rawProxies) {
      if (p is Map) {
        final name = p['name'];
        if (name is String && name.isNotEmpty) {
          validTargets.add(name);
        }
      }
    }
  }

  final rawGroups = rawConfig['proxy-groups'];
  if (rawGroups is List) {
    for (final g in rawGroups) {
      if (g is Map) {
        final name = g['name'];
        if (name is String && name.isNotEmpty) {
          validTargets.add(name);
        }
      }
    }
  }

  final valid = <String>[];
  for (final rawRule in rules) {
    final rule = rawRule.trim();
    if (rule.isEmpty) continue;
    final target = _extractRuleTarget(rule);
    if (target != null && !validTargets.contains(target)) {
      onSkipped?.call(rule, target);
      continue;
    }
    valid.add(rule);
  }
  return valid;
}
