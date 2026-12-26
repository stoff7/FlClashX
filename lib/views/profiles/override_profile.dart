import 'package:flclashx/common/common.dart';
import 'package:flclashx/enum/enum.dart';
import 'package:flclashx/models/models.dart';
import 'package:flclashx/providers/providers.dart';
import 'package:flclashx/state.dart';
import 'package:flclashx/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class OverrideProfileView extends ConsumerStatefulWidget {
  const OverrideProfileView({
    super.key,
    required this.profileId,
  });

  final String profileId;

  @override
  ConsumerState<OverrideProfileView> createState() =>
      _OverrideProfileViewState();
}

class _OverrideProfileViewState extends ConsumerState<OverrideProfileView> {
  ClashConfigSnippet? _snippet;
  bool _loadingSnippet = true;

  // Quick rule input state
  final _quickRuleController = TextEditingController();
  String _selectedTarget = 'DIRECT';
  bool _exactDomain = false;
  final _ruleSearchController = TextEditingController();
  String _ruleSearch = '';

  // Quick proxy input state
  final _quickProxyController = TextEditingController();
  ProxyParseResult _proxyPreview =
      const ProxyParseResult(proxies: [], errors: []);
  final Set<String> _selectedProxyGroups = {};

  @override
  void initState() {
    super.initState();
    _loadSnippet();
  }

  @override
  void dispose() {
    _quickRuleController.dispose();
    _ruleSearchController.dispose();
    _quickProxyController.dispose();
    super.dispose();
  }

  Future<void> _loadSnippet() async {
    try {
      final rawConfig = await globalState
          .getProfileConfig(widget.profileId)
          .timeout(const Duration(seconds: 5));
      if (!mounted) return;
      final snippet = ClashConfigSnippet.fromJson(rawConfig);
      setState(() {
        _snippet = snippet;
        _loadingSnippet = false;
      });
    } catch (_) {
      if (!mounted) return;
      ClashConfigSnippet fallback = const ClashConfigSnippet();
      if (widget.profileId == ref.read(currentProfileIdProvider) &&
          globalState.lastRuntimeConfig != null) {
        try {
          fallback = ClashConfigSnippet.fromJson(globalState.lastRuntimeConfig!);
        } catch (_) {
          // Keep empty fallback snippet.
        }
      }
      setState(() {
        _snippet = fallback;
        _loadingSnippet = false;
      });
    }
  }

  void _commit(OverrideData next) {
    ref.read(profilesProvider.notifier).updateProfile(
          widget.profileId,
          (state) => state.copyWith(overrideData: next),
        );
    if (widget.profileId == ref.read(currentProfileIdProvider)) {
      globalState.appController.applyProfileDebounce();
    }
  }

  List<String> _visibleSelectGroups() {
    final groups = _snippet?.proxyGroups ?? const [];
    final names = <String>[];
    for (final g in groups) {
      if (g.name.isEmpty) continue;
      if (g.type == GroupType.Selector && g.name != 'GLOBAL') {
        names.add(g.name);
      }
    }
    if (names.isEmpty) {
      for (final g in groups) {
        if (g.name.isNotEmpty && g.name != 'GLOBAL') {
          names.add(g.name);
        }
      }
    }
    return names;
  }

  List<String> _ruleTargetOptions(OverrideData overrideData) {
    final hasProxyGroup = _snippet == null ||
        _snippet!.proxyGroups.any((g) => g.name == 'PROXY');
    final options = <String>{
      'DIRECT',
      if (hasProxyGroup) 'PROXY',
      'REJECT',
      ..._visibleSelectGroups(),
      for (final p in overrideData.proxies)
        if (p.enabled) p.name,
    };
    return options.toList();
  }

  void _handleAddQuickRules(OverrideData overrideData) {
    final input = _quickRuleController.text.trim();
    if (input.isEmpty) return;
    final parsed = RuleParser.parseLines(
      input,
      target: _selectedTarget,
      exactDomain: _exactDomain,
    );
    if (parsed.isEmpty) return;

    final existingValues =
        overrideData.rule.rules.map((r) => r.value.trim()).toSet();
    final uniqueNew =
        parsed.where((r) => !existingValues.contains(r.value.trim())).toList();
    final nextRule = overrideData.rule.updateRules(
      (rules) => [...uniqueNew, ...rules],
    );
    _commit(overrideData.copyWith(enable: true, rule: nextRule));
    _quickRuleController.clear();
    if (mounted) {
      final skipped = parsed.length - uniqueNew.length;
      final msg = skipped > 0
          ? 'Добавлено правил: ${uniqueNew.length} (пропущено дублей: $skipped)'
          : 'Добавлено правил: ${uniqueNew.length}';
      context.showNotifier(msg);
    }
  }

  Future<void> _handleAddOrEditAdvancedRule(
    OverrideData overrideData, [
    Rule? existing,
  ]) async {
    final snippet = _snippet ?? const ClashConfigSnippet();
    final extraGroups = [
      for (final p in overrideData.proxies)
        if (p.enabled) ProxyGroup(name: p.name, type: GroupType.Selector),
    ];
    final mergedSnippet = snippet.copyWith(
      proxyGroups: [
        ...snippet.proxyGroups,
        ...extraGroups,
      ],
    );
    final res = await globalState.showCommonDialog<Rule>(
      child: AddRuleDialog(snippet: mergedSnippet, rule: existing),
    );
    if (res == null) return;
    final nextRule = overrideData.rule.updateRules((rules) {
      final list = List<Rule>.from(rules);
      final idx = list.indexWhere((r) => r.id == res.id);
      if (idx >= 0) {
        list[idx] = res;
      } else {
        list.insert(0, res);
      }
      return list;
    });
    _commit(overrideData.copyWith(enable: true, rule: nextRule));
  }

  void _handleDeleteRule(OverrideData overrideData, String ruleId) {
    final nextRule = overrideData.rule.updateRules(
      (rules) => rules.where((r) => r.id != ruleId).toList(),
    );
    _commit(overrideData.copyWith(rule: nextRule));
  }

  void _updateProxyPreview(String value) {
    setState(() {
      _proxyPreview = ProxyParser.parse(
        value,
        groups: _selectedProxyGroups.toList(),
      );
    });
  }

  Future<void> _pasteProxyFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    _quickProxyController.text = text;
    _updateProxyPreview(text);
  }

  void _handleAddQuickProxies(OverrideData overrideData) {
    final parsed = ProxyParser.parse(
      _quickProxyController.text,
      groups: _selectedProxyGroups.toList(),
    );
    if (parsed.proxies.isEmpty) {
      if (parsed.errors.isNotEmpty && mounted) {
        context.showNotifier(parsed.errors.first);
      }
      return;
    }
    final nextProxies = List<CustomProxy>.from(overrideData.proxies);
    var added = 0;
    for (final proxy in parsed.proxies) {
      final existingIdx = nextProxies.indexWhere((p) => p.name == proxy.name);
      if (existingIdx >= 0) {
        nextProxies[existingIdx] = proxy.copyWith(id: nextProxies[existingIdx].id);
      } else {
        nextProxies.insert(0, proxy);
      }
      added++;
    }
    _commit(overrideData.copyWith(enable: true, proxies: nextProxies));
    _quickProxyController.clear();
    setState(() {
      _proxyPreview = const ProxyParseResult(proxies: [], errors: []);
    });
    if (mounted) {
      context.showNotifier('Сохранено прокси: $added');
    }
  }

  Future<void> _handleEditProxy(
    OverrideData overrideData,
    CustomProxy proxy,
  ) async {
    final updated = await showDialog<CustomProxy>(
      context: context,
      builder: (_) => _EditCustomProxyDialog(
        proxy: proxy,
        availableGroups: _visibleSelectGroups(),
      ),
    );
    if (updated == null) return;
    final nextProxies = overrideData.proxies
        .map((p) => p.id == proxy.id ? updated : p)
        .toList();
    _commit(overrideData.copyWith(proxies: nextProxies));
  }

  void _handleToggleProxy(
    OverrideData overrideData,
    CustomProxy proxy,
    bool enabled,
  ) {
    final nextProxies = overrideData.proxies
        .map((p) => p.id == proxy.id ? p.copyWith(enabled: enabled) : p)
        .toList();
    _commit(overrideData.copyWith(proxies: nextProxies));
  }

  void _handleDeleteProxy(OverrideData overrideData, String proxyId) {
    final nextProxies =
        overrideData.proxies.where((p) => p.id != proxyId).toList();
    _commit(overrideData.copyWith(proxies: nextProxies));
  }

  @override
  Widget build(BuildContext context) {
    final overrideData =
        ref.watch(getProfileOverrideDataProvider(widget.profileId)) ??
            const OverrideData();
    final scriptMode =
        ref.watch(scriptStateProvider.select((state) => state.realId != null));
    final colorScheme = Theme.of(context).colorScheme;

    return DefaultTabController(
      length: 2,
      child: CommonScaffold(
        disableBackground: true,
        title: 'Локальные правила и прокси',
        body: Column(
          children: [
            if (scriptMode)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        appLocalizations.overrideInvalidTip,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: CommonCard(
                onPressed: () {
                  _commit(overrideData.copyWith(enable: !overrideData.enable));
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Применять поверх подписки',
                              style: context.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Сохраняется локально и накатывается после каждого обновления',
                              style: context.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Switch(
                        value: overrideData.enable,
                        onChanged: (value) {
                          _commit(overrideData.copyWith(enable: value));
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TabBar(
                tabs: [
                  Tab(text: 'Правила (${overrideData.rule.rules.length})'),
                  Tab(text: 'Прокси (${overrideData.proxies.length})'),
                ],
              ),
            ),
            Expanded(
              child: _loadingSnippet
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      children: [
                        _buildRulesTab(context, overrideData),
                        _buildProxiesTab(context, overrideData),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRulesTab(BuildContext context, OverrideData overrideData) {
    final targets = _ruleTargetOptions(overrideData);
    if (!targets.contains(_selectedTarget) && targets.isNotEmpty) {
      _selectedTarget = targets.first;
    }
    final colorScheme = Theme.of(context).colorScheme;
    final allRules = overrideData.rule.rules;
    final query = _ruleSearch.trim().toLowerCase();
    final filteredRules = query.isEmpty
        ? allRules
        : allRules.where((r) => r.value.toLowerCase().contains(query)).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        CommonCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Быстрое добавление',
                  style: context.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _quickRuleController,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                    hintText:
                        'example.com, 1.2.3.4/24, discord.exe или готовое правило Clash\nМожно по одному на строку',
                  ),
                  onSubmitted: (_) => _handleAddQuickRules(overrideData),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final target in targets.take(8))
                      ChoiceChip(
                        label: Text(target),
                        selected: _selectedTarget == target,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() => _selectedTarget = target);
                        },
                      ),
                  ],
                ),
                if (targets.length > 8) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedTarget,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                      labelText: 'Цель / группа',
                    ),
                    items: [
                      for (final t in targets)
                        DropdownMenuItem(value: t, child: Text(t)),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedTarget = value);
                      }
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilterChip(
                        label: const Text('Точный домен'),
                        selected: _exactDomain,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(() => _exactDomain = v),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          _handleAddOrEditAdvancedRule(overrideData),
                      icon: const Icon(Icons.tune, size: 18),
                      label: const Text('Сложное'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.icon(
                      onPressed: () => _handleAddQuickRules(overrideData),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Добавить'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SegmentedButton<OverrideRuleType>(
                segments: const [
                  ButtonSegment(
                    value: OverrideRuleType.added,
                    label: Text('Добавить поверх'),
                  ),
                  ButtonSegment(
                    value: OverrideRuleType.override,
                    label: Text('Заменить все'),
                  ),
                ],
                selected: {overrideData.rule.type},
                onSelectionChanged: (selection) {
                  final nextType = selection.first;
                  _commit(
                    overrideData.copyWith(
                      rule: overrideData.rule.copyWith(type: nextType),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        if (allRules.length > 5) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _ruleSearchController,
            onChanged: (v) => setState(() => _ruleSearch = v),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: 'Фильтр правил',
              suffixIcon: _ruleSearch.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _ruleSearchController.clear();
                        setState(() => _ruleSearch = '');
                      },
                    ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (filteredRules.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                allRules.isEmpty
                    ? 'Локальных правил пока нет.\nДобавьте домен, IP или процесс выше.'
                    : 'Ничего не найдено по фильтру.',
                textAlign: TextAlign.center,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          for (final rule in filteredRules)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: CommonCard(
                onPressed: () =>
                    _handleAddOrEditAdvancedRule(overrideData, rule),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          rule.value,
                          style: context.textTheme.bodyMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Редактировать',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () =>
                            _handleAddOrEditAdvancedRule(overrideData, rule),
                      ),
                      IconButton(
                        tooltip: appLocalizations.delete,
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: colorScheme.error,
                        ),
                        onPressed: () =>
                            _handleDeleteRule(overrideData, rule.id),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildProxiesTab(BuildContext context, OverrideData overrideData) {
    final availableGroups = _visibleSelectGroups();
    final colorScheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        CommonCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Добавить свои прокси',
                        style: context.textTheme.titleSmall,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _pasteProxyFromClipboard,
                      icon: const Icon(Icons.content_paste, size: 18),
                      label: const Text('Вставить'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _quickProxyController,
                  minLines: 2,
                  maxLines: 5,
                  onChanged: _updateProxyPreview,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                    hintText:
                        'vless://, vmess://, trojan://, ss://, hy2://, socks5://, http:// или Clash YAML',
                  ),
                ),
                if (availableGroups.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _selectedProxyGroups.isEmpty
                        ? 'Группы: Авто (основная группа + GLOBAL)'
                        : 'Группы:',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final group in availableGroups)
                        FilterChip(
                          label: Text(group),
                          selected: _selectedProxyGroups.contains(group),
                          visualDensity: VisualDensity.compact,
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                _selectedProxyGroups.add(group);
                              } else {
                                _selectedProxyGroups.remove(group);
                              }
                            });
                          },
                        ),
                    ],
                  ),
                ],
                if (_proxyPreview.proxies.isNotEmpty ||
                    _proxyPreview.errors.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  if (_proxyPreview.proxies.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Распознано: ${_proxyPreview.proxies.length}',
                            style: context.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          for (final p in _proxyPreview.proxies.take(5))
                            Text(
                              '• [${p.config['type'].toString().toUpperCase()}] ${p.name} (${p.config['server']}:${p.config['port']})',
                              style: context.textTheme.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (_proxyPreview.proxies.length > 5)
                            Text(
                              '… и ещё ${_proxyPreview.proxies.length - 5}',
                              style: context.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  if (_proxyPreview.errors.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _proxyPreview.errors.join('\n'),
                        style: context.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: () => _handleAddQuickProxies(overrideData),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Добавить прокси'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (overrideData.proxies.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                'Локальных прокси пока нет.\nОни сохраняются и появляются вверху списка серверов после обновления подписки.',
                textAlign: TextAlign.center,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          for (final proxy in overrideData.proxies)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: CommonCard(
                onPressed: () => _handleEditProxy(overrideData, proxy),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.secondaryContainer,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    (proxy.config['type']?.toString() ?? 'PROXY')
                                        .toUpperCase(),
                                    style:
                                        context.textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onSecondaryContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    proxy.name,
                                    style: context.textTheme.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${proxy.config['server'] ?? ''}:${proxy.config['port'] ?? ''} · '
                              '${proxy.groups.isEmpty ? 'Авто (основная группа)' : proxy.groups.join(', ')}',
                              style: context.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: proxy.enabled,
                        onChanged: (value) =>
                            _handleToggleProxy(overrideData, proxy, value),
                      ),
                      IconButton(
                        tooltip: 'Редактировать',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _handleEditProxy(overrideData, proxy),
                      ),
                      IconButton(
                        tooltip: appLocalizations.delete,
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: colorScheme.error,
                        ),
                        onPressed: () =>
                            _handleDeleteProxy(overrideData, proxy.id),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _EditCustomProxyDialog extends StatefulWidget {
  const _EditCustomProxyDialog({
    required this.proxy,
    required this.availableGroups,
  });

  final CustomProxy proxy;
  final List<String> availableGroups;

  @override
  State<_EditCustomProxyDialog> createState() => _EditCustomProxyDialogState();
}

class _EditCustomProxyDialogState extends State<_EditCustomProxyDialog> {
  late TextEditingController _nameController;
  late TextEditingController _sourceController;
  late Set<String> _selectedGroups;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.proxy.name);
    _sourceController =
        TextEditingController(text: widget.proxy.sourceUri ?? '');
    _selectedGroups = Set<String>.from(widget.proxy.groups);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _sourceController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Введите имя прокси');
      return;
    }
    var config = Map<String, dynamic>.from(widget.proxy.config);
    var sourceUri = widget.proxy.sourceUri;
    final rawSource = _sourceController.text.trim();
    if (rawSource.isNotEmpty && rawSource != (widget.proxy.sourceUri ?? '').trim()) {
      final parsed = ProxyParser.parse(rawSource, groups: _selectedGroups.toList());
      if (parsed.proxies.isEmpty) {
        setState(() => _error = parsed.errors.firstOrNull ?? 'Некорректный формат');
        return;
      }
      config = Map<String, dynamic>.from(parsed.proxies.first.config);
      sourceUri = rawSource;
    }
    config['name'] = name;
    Navigator.of(context).pop(
      widget.proxy.copyWith(
        name: name,
        config: config,
        groups: _selectedGroups.toList(),
        sourceUri: sourceUri,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CommonDialog(
        title: 'Редактировать прокси',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(appLocalizations.cancel),
          ),
          FilledButton(
            onPressed: _save,
            child: Text(appLocalizations.save),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
                labelText: 'Название',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sourceController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
                labelText: 'Ссылка или YAML (необязательно)',
              ),
            ),
            if (widget.availableGroups.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                _selectedGroups.isEmpty
                    ? 'Группы: Авто (основная группа + GLOBAL)'
                    : 'Группы:',
                style: context.textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final group in widget.availableGroups)
                    FilterChip(
                      label: Text(group),
                      selected: _selectedGroups.contains(group),
                      visualDensity: VisualDensity.compact,
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedGroups.add(group);
                          } else {
                            _selectedGroups.remove(group);
                          }
                        });
                      },
                    ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: context.textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      );
}

class AddRuleDialog extends StatefulWidget {
  const AddRuleDialog({
    super.key,
    required this.snippet,
    this.rule,
  });

  final ClashConfigSnippet snippet;
  final Rule? rule;

  @override
  State<AddRuleDialog> createState() => _AddRuleDialogState();
}

class _AddRuleDialogState extends State<AddRuleDialog> {
  late RuleAction _ruleAction;
  final _ruleTargetController = TextEditingController();
  final _contentController = TextEditingController();
  final _ruleProviderController = TextEditingController();
  final _subRuleController = TextEditingController();
  bool _noResolve = false;
  bool _src = false;
  List<DropdownMenuEntry<String>> _targetItems = [];
  List<DropdownMenuEntry<String>> _ruleProviderItems = [];
  List<DropdownMenuEntry<String>> _subRuleItems = [];
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    _initState();
    super.initState();
  }

  void _initState() {
    _targetItems = [
      ...widget.snippet.proxyGroups.map(
        (item) => DropdownMenuEntry(
          value: item.name,
          label: item.name,
        ),
      ),
      ...RuleTarget.values.map(
        (item) => DropdownMenuEntry(
          value: item.name,
          label: item.name,
        ),
      ),
    ];
    _ruleProviderItems = [
      ...widget.snippet.ruleProvider.map(
        (item) => DropdownMenuEntry(
          value: item.name,
          label: item.name,
        ),
      ),
    ];
    _subRuleItems = [
      ...widget.snippet.subRules.map(
        (item) => DropdownMenuEntry(
          value: item.name,
          label: item.name,
        ),
      ),
    ];
    if (widget.rule != null) {
      final parsedRule = ParsedRule.parseString(widget.rule!.value);
      _ruleAction = parsedRule.ruleAction;
      _contentController.text = parsedRule.content ?? "";
      _ruleTargetController.text = parsedRule.ruleTarget ?? "";
      _ruleProviderController.text = parsedRule.ruleProvider ?? "";
      _subRuleController.text = parsedRule.subRule ?? "";
      _noResolve = parsedRule.noResolve;
      _src = parsedRule.src;
      return;
    }
    _ruleAction = RuleAction.values.first;
    if (_targetItems.isNotEmpty) {
      _ruleTargetController.text = _targetItems.first.value;
    }
    if (_ruleProviderItems.isNotEmpty) {
      _ruleProviderController.text = _ruleProviderItems.first.value;
    }
    if (_subRuleItems.isNotEmpty) {
      _subRuleController.text = _subRuleItems.first.value;
    }
  }

  @override
  void didUpdateWidget(AddRuleDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rule != widget.rule) {
      _initState();
    }
  }

  void _handleSubmit() {
    final res = _formKey.currentState?.validate();
    if (res == false) {
      return;
    }
    final parsedRule = ParsedRule(
      ruleAction: _ruleAction,
      content: _contentController.text,
      ruleProvider: _ruleProviderController.text,
      ruleTarget: _ruleTargetController.text,
      subRule: _subRuleController.text,
      noResolve: _noResolve,
      src: _src,
    );
    final rule = widget.rule != null
        ? widget.rule!.copyWith(value: parsedRule.value)
        : Rule.value(parsedRule.value);
    Navigator.of(context).pop(rule);
  }

  @override
  Widget build(BuildContext context) => CommonDialog(
        title: appLocalizations.addRule,
        actions: [
          TextButton(
            onPressed: _handleSubmit,
            child: Text(appLocalizations.confirm),
          ),
        ],
        child: DropdownMenuTheme(
          data: DropdownMenuThemeData(
            inputDecorationTheme: InputDecorationTheme(
              border: const OutlineInputBorder(),
              labelStyle: context.textTheme.bodyLarge
                  ?.copyWith(overflow: TextOverflow.ellipsis),
            ),
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FilledButton.tonal(
                  onPressed: () async {
                    _ruleAction =
                        await globalState.showCommonDialog<RuleAction>(
                              child: OptionsDialog<RuleAction>(
                                title: appLocalizations.ruleName,
                                options: RuleAction.values,
                                textBuilder: (item) => item.value,
                                value: _ruleAction,
                              ),
                            ) ??
                            _ruleAction;
                    setState(() {});
                  },
                  child: Text(_ruleAction.name),
                ),
                const SizedBox(height: 24),
                if (_ruleAction == RuleAction.RULE_SET) ...[
                  FormField(
                    validator: (_) {
                      if (_ruleProviderController.text.isEmpty) {
                        return appLocalizations
                            .emptyTip(appLocalizations.ruleProviders);
                      }
                      return null;
                    },
                    builder: (field) => DropdownMenu(
                      expandedInsets: EdgeInsets.zero,
                      controller: _ruleProviderController,
                      label: Text(appLocalizations.ruleProviders),
                      menuHeight: 250,
                      errorText: field.errorText,
                      dropdownMenuEntries: _ruleProviderItems,
                    ),
                  ),
                  const SizedBox(height: 24),
                ] else if (_ruleAction != RuleAction.MATCH) ...[
                  TextFormField(
                    controller: _contentController,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      labelText: appLocalizations.content,
                    ),
                    validator: (_) {
                      if (_contentController.text.isEmpty) {
                        return appLocalizations
                            .emptyTip(appLocalizations.content);
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                ],
                _ruleAction == RuleAction.SUB_RULE
                    ? FormField(
                        validator: (_) {
                          if (_subRuleController.text.isEmpty) {
                            return appLocalizations
                                .emptyTip(appLocalizations.subRule);
                          }
                          return null;
                        },
                        builder: (filed) => DropdownMenu(
                          width: 200,
                          enableFilter: false,
                          enableSearch: false,
                          controller: _subRuleController,
                          label: Text(appLocalizations.subRule),
                          menuHeight: 250,
                          dropdownMenuEntries: _subRuleItems,
                        ),
                      )
                    : FormField<String>(
                        validator: (_) {
                          if (_ruleTargetController.text.isEmpty) {
                            return appLocalizations.emptyTip(
                              appLocalizations.ruleTarget,
                            );
                          }
                          return null;
                        },
                        builder: (filed) => DropdownMenu(
                          controller: _ruleTargetController,
                          label: Text(appLocalizations.ruleTarget),
                          width: 200,
                          menuHeight: 250,
                          enableFilter: false,
                          enableSearch: false,
                          dropdownMenuEntries: _targetItems,
                          errorText: filed.errorText,
                        ),
                      ),
                if (_ruleAction.hasParams) ...[
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 8,
                    children: [
                      CommonCard(
                        radius: 8,
                        isSelected: _src,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            appLocalizations.sourceIp,
                            style: context.textTheme.bodyMedium,
                          ),
                        ),
                        onPressed: () {
                          setState(() {
                            _src = !_src;
                          });
                        },
                      ),
                      CommonCard(
                        radius: 8,
                        isSelected: _noResolve,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            appLocalizations.noResolve,
                            style: context.textTheme.bodyMedium,
                          ),
                        ),
                        onPressed: () {
                          setState(() {
                            _noResolve = !_noResolve;
                          });
                        },
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      );
}
