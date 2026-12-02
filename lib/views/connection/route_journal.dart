import 'dart:async';

import 'package:flclashx/clash/clash.dart';
import 'package:flclashx/enum/enum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class RouteJournalBody extends StatefulWidget {
  const RouteJournalBody({
    super.key,
    required this.active,
    required this.query,
    required this.keywords,
  });

  final bool active;
  final String query;
  final List<String> keywords;

  @override
  State<RouteJournalBody> createState() => _RouteJournalBodyState();
}

class _RouteJournalBodyState extends State<RouteJournalBody> {
  Timer? _timer;
  bool _busy = false;
  bool? _available;
  int _version = -1;
  int _dropped = 0;
  List<Map> _entries = const [];

  @override
  void initState() {
    super.initState();
    _updatePolling();
  }

  @override
  void didUpdateWidget(RouteJournalBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _updatePolling();
  }

  void _updatePolling() {
    _timer?.cancel();
    if (!widget.active) return;
    _version = -1;
    unawaited(_read());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _read());
  }

  Future<void> _read({bool clear = false}) async {
    if (_busy) return;
    final service = clashService;
    if (service == null) return;
    _busy = true;
    try {
      final result = await service.invoke<Map>(
        method: ActionMethod.routeJournal,
        data: clear ? 'clear' : _version,
        timeout: const Duration(seconds: 2),
      );
      if (!mounted) return;
      final available = result['available'] == true;
      final entries = result['entries'];
      if (available == _available && entries is! List) return;
      setState(() {
        _available = available;
        if (!available) {
          _version = -1;
        } else {
          _version = (result['version'] as int?) ?? -1;
          _dropped = (result['dropped'] as int?) ?? 0;
          if (entries is List) _entries = entries.whereType<Map>().toList();
        }
      });
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _text(Map entry, String key) => entry[key]?.toString() ?? '';

  String _chain(Map entry) =>
      (entry['chain'] as List?)?.join(' → ') ?? _text(entry, 'selected');

  String _details(Map entry) => [
        _text(entry, 'transport').toUpperCase(),
        _text(entry, 'ip'),
        _text(entry, 'process'),
        _text(entry, 'inbound'),
        _text(entry, 'rule'),
      ].where((part) => part.isNotEmpty).join(' · ');

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final terms = [widget.query, ...widget.keywords]
        .map((term) => term.trim().toLowerCase())
        .where((term) => term.isNotEmpty);
    final visible = _entries.where((entry) {
      final text = [
        _text(entry, 'destination'),
        _text(entry, 'route'),
        _text(entry, 'outcome'),
        _chain(entry),
        _details(entry),
      ].join(' ').toLowerCase();
      return terms.every(text.contains);
    }).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  ru
                      ? '${visible.length} записей · вытеснено $_dropped'
                      : '${visible.length} entries · $_dropped overwritten',
                ),
              ),
              IconButton(
                tooltip: ru ? 'Скопировать записи' : 'Copy entries',
                onPressed: visible.isEmpty
                    ? null
                    : () => Clipboard.setData(ClipboardData(
                          text: visible
                              .map((entry) => [
                                    _text(entry, 'time'),
                                    _text(entry, 'destination'),
                                    _text(entry, 'route'),
                                    _text(entry, 'outcome'),
                                    _chain(entry),
                                    _details(entry),
                                  ].join('\t'))
                              .join('\n'),
                        )),
                icon: const Icon(Icons.copy_outlined),
              ),
              IconButton(
                tooltip: ru ? 'Очистить журнал' : 'Clear journal',
                onPressed: _available == true ? () => _read(clear: true) : null,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(_available == false
                      ? (ru
                          ? 'Журнал ядра недоступен'
                          : 'Core journal is unavailable')
                      : (ru ? 'Пока нет записей' : 'No entries yet')),
                )
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final entry = visible[index];
                    final time = DateTime.tryParse(_text(entry, 'time'));
                    final clock = time == null
                        ? ''
                        : MaterialLocalizations.of(context).formatTimeOfDay(
                            TimeOfDay.fromDateTime(time.toLocal()),
                          );
                    final route = _text(entry, 'route');
                    final outcome = _text(entry, 'outcome');
                    return ListTile(
                      title: Text(_text(entry, 'destination')),
                      subtitle: Text([
                        _details(entry),
                        _chain(entry),
                      ].where((line) => line.isNotEmpty).join('\n')),
                      trailing: Text(
                          [
                            if (clock.isNotEmpty) clock,
                            if (route != 'UNKNOWN') route,
                            if (outcome != 'OK') outcome,
                          ].join('\n'),
                          textAlign: TextAlign.end),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
