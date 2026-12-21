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
