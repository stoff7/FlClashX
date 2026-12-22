import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flclashx/clash/clash.dart';
import 'package:flclashx/common/common.dart';
import 'package:flclashx/enum/enum.dart';
import 'package:flclashx/models/models.dart';
import 'package:flclashx/providers/providers.dart';
import 'package:flclashx/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DashboardTelemetrySettings {
  const DashboardTelemetrySettings({
    this.showSpeedChart = true,
    this.showPingChart = true,
    this.showSessionStats = true,
    this.showTopHosts = true,
    this.compactMode = false,
  });

  factory DashboardTelemetrySettings.fromJson(Map<String, dynamic> json) =>
      DashboardTelemetrySettings(
        showSpeedChart: json['showSpeedChart'] as bool? ?? true,
        showPingChart: json['showPingChart'] as bool? ?? true,
        showSessionStats: json['showSessionStats'] as bool? ?? true,
        showTopHosts: json['showTopHosts'] as bool? ?? true,
        compactMode: json['compactMode'] as bool? ?? false,
      );

  final bool showSpeedChart;
  final bool showPingChart;
  final bool showSessionStats;
  final bool showTopHosts;
  final bool compactMode;

  Map<String, dynamic> toJson() => {
        'showSpeedChart': showSpeedChart,
        'showPingChart': showPingChart,
        'showSessionStats': showSessionStats,
        'showTopHosts': showTopHosts,
        'compactMode': compactMode,
      };

  DashboardTelemetrySettings copyWith({
    bool? showSpeedChart,
    bool? showPingChart,
    bool? showSessionStats,
    bool? showTopHosts,
    bool? compactMode,
  }) =>
      DashboardTelemetrySettings(
        showSpeedChart: showSpeedChart ?? this.showSpeedChart,
        showPingChart: showPingChart ?? this.showPingChart,
        showSessionStats: showSessionStats ?? this.showSessionStats,
        showTopHosts: showTopHosts ?? this.showTopHosts,
        compactMode: compactMode ?? this.compactMode,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DashboardTelemetrySettings &&
          other.showSpeedChart == showSpeedChart &&
          other.showPingChart == showPingChart &&
          other.showSessionStats == showSessionStats &&
          other.showTopHosts == showTopHosts &&
          other.compactMode == compactMode);

  @override
  int get hashCode => Object.hash(
        showSpeedChart,
        showPingChart,
        showSessionStats,
        showTopHosts,
        compactMode,
      );
}

const _telemetryPrefsKey = 'dashboard_telemetry_settings_v1';

final dashboardTelemetrySettingsNotifier =
    ValueNotifier<DashboardTelemetrySettings>(
  const DashboardTelemetrySettings(),
);

bool _telemetryPrefsLoaded = false;

Future<void> _ensureTelemetryPrefsLoaded() async {
  if (_telemetryPrefsLoaded) return;
  _telemetryPrefsLoaded = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_telemetryPrefsKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) {
        dashboardTelemetrySettingsNotifier.value =
            DashboardTelemetrySettings.fromJson(decoded);
      }
    }
  } catch (_) {
    // Keep defaults if prefs are unavailable.
  }
}

Future<void> _saveTelemetrySettings(DashboardTelemetrySettings next) async {
  dashboardTelemetrySettingsNotifier.value = next;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_telemetryPrefsKey, json.encode(next.toJson()));
  } catch (_) {
    // Non-fatal.
  }
}

Future<void> showDashboardCustomizeSheet(BuildContext context) async {
  await _ensureTelemetryPrefsLoaded();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => ValueListenableBuilder<DashboardTelemetrySettings>(
      valueListenable: dashboardTelemetrySettingsNotifier,
      builder: (context, settings, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Настройка дашборда',
                style: context.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Выберите графики и блоки телеметрии',
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('График скорости (Down / Up)'),
                value: settings.showSpeedChart,
                onChanged: (v) => _saveTelemetrySettings(
                  settings.copyWith(showSpeedChart: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('История пинга'),
                value: settings.showPingChart,
                onChanged: (v) => _saveTelemetrySettings(
                  settings.copyWith(showPingChart: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Трафик, память и соединения'),
                value: settings.showSessionStats,
                onChanged: (v) => _saveTelemetrySettings(
                  settings.copyWith(showSessionStats: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Топ доменов и процессов'),
                value: settings.showTopHosts,
                onChanged: (v) => _saveTelemetrySettings(
                  settings.copyWith(showTopHosts: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Компактная высота графиков'),
                value: settings.compactMode,
                onChanged: (v) => _saveTelemetrySettings(
                  settings.copyWith(compactMode: v),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => _saveTelemetrySettings(
                      const DashboardTelemetrySettings(),
                    ),
                    child: const Text('Сбросить'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('Готово'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class DashboardTelemetrySection extends ConsumerStatefulWidget {
  const DashboardTelemetrySection({
    super.key,
    required this.activeServerName,
    this.activeTestUrl,
  });

  final String activeServerName;
  final String? activeTestUrl;

  @override
  ConsumerState<DashboardTelemetrySection> createState() =>
      _DashboardTelemetrySectionState();
}

class _DashboardTelemetrySectionState
    extends ConsumerState<DashboardTelemetrySection> {
  final Map<String, List<int>> _pingHistory = {};
  Timer? _pollTimer;
  bool _polling = false;
  int _memoryBytes = 0;
  int _connectionsCount = 0;
  List<_HostTraffic> _topHosts = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_ensureTelemetryPrefsLoaded());
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _pollStats();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _pollStats() async {
    if (!mounted || _polling) return;
    final isInit = ref.read(initProvider);
    final isRunning = ref.read(runTimeProvider) != null;
    if (!isInit || !isRunning) {
      if (_connectionsCount != 0 || _topHosts.isNotEmpty) {
        setState(() {
          _connectionsCount = 0;
          _topHosts = const [];
        });
      }
      return;
    }
    if (!dashboardTelemetrySettingsNotifier.value.showSessionStats) return;

    _polling = true;
    try {
      final rss = ProcessInfo.currentRss;
      final mem = clashLib != null ? rss : (await clashCore.getMemory() + rss);
      final connections = await clashCore.getConnections();
      final byHost = <String, int>{};
      for (final conn in connections) {
        final host = conn.metadata.host.trim().isNotEmpty
            ? conn.metadata.host.trim()
            : (conn.metadata.process.trim().isNotEmpty
                ? conn.metadata.process.trim()
                : conn.metadata.destinationIP.trim());
        if (host.isEmpty) continue;
        final total = ((conn.download ?? 0) + (conn.upload ?? 0)).toInt();
        byHost[host] = (byHost[host] ?? 0) + total;
      }
      final sorted = byHost.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final top = sorted
          .take(3)
          .map((e) => _HostTraffic(name: e.key, bytes: e.value))
          .toList();
      if (!mounted) return;
      setState(() {
        _memoryBytes = mem;
        _connectionsCount = connections.length;
        _topHosts = top;
      });
    } catch (_) {
      // Ignore transient core polling failures.
    } finally {
      _polling = false;
    }
  }

  void _recordDelay(String serverName, int? delay) {
    if (serverName.isEmpty || delay == null || delay == 0) return;
    final list = _pingHistory.putIfAbsent(serverName, () => <int>[]);
    if (list.isEmpty || list.last != delay) {
      list.add(delay);
      if (list.length > 16) {
        list.removeAt(0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final traffics = ref.watch(trafficsProvider).list;
    final totalTraffic = ref.watch(totalTrafficProvider);
    final delay = widget.activeServerName.isNotEmpty
        ? ref.watch(
            getDelayProvider(
              proxyName: widget.activeServerName,
              testUrl: widget.activeTestUrl,
            ),
          )
        : null;
    _recordDelay(widget.activeServerName, delay);
    final pingSamples =
        _pingHistory[widget.activeServerName] ?? const <int>[];

    return ValueListenableBuilder<DashboardTelemetrySettings>(
      valueListenable: dashboardTelemetrySettingsNotifier,
      builder: (context, settings, _) {
        final widgets = <Widget>[];
        if (settings.showSpeedChart) {
          widgets.add(
            LiveSpeedChartCard(
              traffics: traffics,
              height: settings.compactMode ? 76 : 108,
            ),
          );
        }
        if (settings.showPingChart) {
          widgets.add(
            PingHistoryCard(
              serverName: widget.activeServerName,
              currentDelay: delay,
              samples: pingSamples,
              height: settings.compactMode ? 44 : 58,
              onRetest: widget.activeServerName.isEmpty
                  ? null
                  : () {
                      clashCore.getDelay(
                        widget.activeTestUrl ?? '',
                        widget.activeServerName,
                      );
                    },
            ),
          );
        }
        if (settings.showSessionStats) {
          widgets.add(
            SessionTelemetryCard(
              totalTraffic: totalTraffic,
              memoryBytes: _memoryBytes,
              connectionsCount: _connectionsCount,
              topHosts: settings.showTopHosts ? _topHosts : const [],
            ),
          );
        }
        if (widgets.isEmpty) return const SizedBox.shrink();
        return Column(
          children: [
            for (var i = 0; i < widgets.length; i++) ...[
              widgets[i],
              if (i != widgets.length - 1) const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }
}

class LiveSpeedChartCard extends StatelessWidget {
  const LiveSpeedChartCard({
    super.key,
    required this.traffics,
    this.height = 108,
  });

  final List<Traffic> traffics;
  final double height;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final downColor = AppDesignTokens.green(brightness);
    final upColor = context.colorScheme.primary;
    final latest = traffics.isEmpty ? Traffic() : traffics.last;
    final monoStyle = context.textTheme.labelMedium?.copyWith(
      fontFamily: FontFamily.jetBrainsMono.value,
      fontWeight: FontWeight.w600,
    );

    return CommonCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Скорость',
                  style: context.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                _SpeedBadge(
                  color: downColor,
                  label: '↓ ${latest.down}',
                  style: monoStyle,
                ),
                const SizedBox(width: 10),
                _SpeedBadge(
                  color: upColor,
                  label: '↑ ${latest.up}',
                  style: monoStyle,
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: height,
              width: double.infinity,
              child: CustomPaint(
                painter: _DualAreaChartPainter(
                  downSeries: [for (final t in traffics) t.down.value.toDouble()],
                  upSeries: [for (final t in traffics) t.up.value.toDouble()],
                  downColor: downColor,
                  upColor: upColor,
                  gridColor: context.colorScheme.outlineVariant
                      .withValues(alpha: 0.45),
                  labelColor: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeedBadge extends StatelessWidget {
  const _SpeedBadge({
    required this.color,
    required this.label,
    this.style,
  });

  final Color color;
  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: style?.copyWith(color: context.colorScheme.onSurface),
          ),
        ],
      );
}

class _DualAreaChartPainter extends CustomPainter {
  const _DualAreaChartPainter({
    required this.downSeries,
    required this.upSeries,
    required this.downColor,
    required this.upColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<double> downSeries;
  final List<double> upSeries;
  final Color downColor;
  final Color upColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    for (final frac in const [0.0, 0.5, 1.0]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final maxSamples = math.max(downSeries.length, upSeries.length);
    final paddedDown = _pad(downSeries, 24);
    final paddedUp = _pad(upSeries, 24);
    final peak = math.max(
      1024.0,
      math.max(
        paddedDown.fold<double>(0, math.max),
        paddedUp.fold<double>(0, math.max),
      ),
    );

    if (maxSamples > 0) {
      final tp = TextPainter(
        text: TextSpan(
          text: _formatSpeedShort(peak),
          style: TextStyle(
            fontSize: 9.5,
            color: labelColor,
            fontFamily: FontFamily.jetBrainsMono.value,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(2, 2));
    }

    _drawSeries(canvas, size, paddedUp, peak, upColor, fillAlpha: 0.14);
    _drawSeries(canvas, size, paddedDown, peak, downColor, fillAlpha: 0.20);
  }

  List<double> _pad(List<double> src, int minLen) {
    if (src.length >= minLen) return src.sublist(src.length - minLen);
    return [...List<double>.filled(minLen - src.length, 0), ...src];
  }

  void _drawSeries(
    Canvas canvas,
    Size size,
    List<double> values,
    double peak,
    Color color, {
    required double fillAlpha,
  }) {
    if (values.length < 2) return;
    final stepX = size.width / (values.length - 1);
    final linePath = Path();
    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          i * stepX,
          size.height - (values[i] / peak).clamp(0.0, 1.0) * (size.height - 6) - 2,
        ),
    ];

    linePath.moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: fillAlpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);

    final strokePaint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, strokePaint);
  }

  String _formatSpeedShort(double bytesPerSec) {
    if (bytesPerSec >= 1024 * 1024) {
      return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(bytesPerSec / 1024).toStringAsFixed(0)} KB/s';
  }

  @override
  bool shouldRepaint(covariant _DualAreaChartPainter old) => true;
}

class PingHistoryCard extends StatelessWidget {
  const PingHistoryCard({
    super.key,
    required this.serverName,
    required this.currentDelay,
    required this.samples,
    this.height = 58,
    this.onRetest,
  });

  final String serverName;
  final int? currentDelay;
  final List<int> samples;
  final double height;
  final VoidCallback? onRetest;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final delayColor = currentDelay != null && currentDelay! != 0
        ? AppDesignTokens.delayColor(currentDelay!, brightness)
        : context.colorScheme.onSurfaceVariant;
    final delayText = currentDelay == null
        ? '—'
        : currentDelay == 0
            ? '...'
            : currentDelay! > 0
                ? '$currentDelay ms'
                : 'Timeout';

    return CommonCard(
      onPressed: onRetest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'История пинга',
                  style: context.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: delayColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: delayColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        delayText,
                        style: context.textTheme.labelSmall?.copyWith(
                          color: delayColor,
                          fontFamily: FontFamily.jetBrainsMono.value,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: height,
              width: double.infinity,
              child: CustomPaint(
                painter: _PingBarsPainter(
                  samples: samples,
                  brightness: brightness,
                  emptyColor: context.colorScheme.outlineVariant
                      .withValues(alpha: 0.45),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PingBarsPainter extends CustomPainter {
  const _PingBarsPainter({
    required this.samples,
    required this.brightness,
    required this.emptyColor,
  });

  final List<int> samples;
  final Brightness brightness;
  final Color emptyColor;

  @override
  void paint(Canvas canvas, Size size) {
    const slots = 16;
    const gap = 4.0;
    final barWidth = (size.width - gap * (slots - 1)) / slots;
    final maxMs = math.max(
      250,
      samples.where((s) => s > 0).fold<int>(0, math.max),
    );

    final start = math.max(0, slots - samples.length);
    for (var i = 0; i < slots; i++) {
      final left = i * (barWidth + gap);
      if (i < start) {
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, size.height - 6, barWidth, 6),
          const Radius.circular(3),
        );
        canvas.drawRRect(r, Paint()..color = emptyColor);
        continue;
      }
      final ms = samples[i - start];
      final color = AppDesignTokens.delayColor(ms, brightness);
      final frac = ms > 0 ? (ms / maxMs).clamp(0.18, 1.0) : 0.25;
      final barH = size.height * frac;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, size.height - barH, barWidth, barH),
        const Radius.circular(4),
      );
      canvas.drawRRect(r, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _PingBarsPainter old) => true;
}

class _HostTraffic {
  const _HostTraffic({required this.name, required this.bytes});

  final String name;
  final int bytes;
}

class SessionTelemetryCard extends StatelessWidget {
  const SessionTelemetryCard({
    super.key,
    required this.totalTraffic,
    required this.memoryBytes,
    required this.connectionsCount,
    this.topHosts = const [],
  });

  final Traffic totalTraffic;
  final int memoryBytes;
  final int connectionsCount;
  final List<_HostTraffic> topHosts;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var v = bytes.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
  }

  @override
  Widget build(BuildContext context) {
    final sessionBytes = (totalTraffic.down.value + totalTraffic.up.value).toInt();
    final maxHostBytes = topHosts.isEmpty
        ? 1
        : math.max(1, topHosts.first.bytes);

    return CommonCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _MiniStat(
                    label: 'Сессия',
                    value: _formatBytes(sessionBytes),
                  ),
                ),
                Expanded(
                  child: _MiniStat(
                    label: 'Память',
                    value: _formatBytes(memoryBytes),
                  ),
                ),
                Expanded(
                  child: _MiniStat(
                    label: 'Соединения',
                    value: connectionsCount.toString(),
                  ),
                ),
              ],
            ),
            if (topHosts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Divider(
                color: context.colorScheme.outlineVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 10),
              Text(
                'Топ по трафику',
                style: context.textTheme.labelMedium?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              for (final host in topHosts) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        host.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatBytes(host.bytes),
                      style: context.textTheme.labelSmall?.copyWith(
                        fontFamily: FontFamily.jetBrainsMono.value,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (host.bytes / maxHostBytes).clamp(0.04, 1.0),
                    minHeight: 4,
                    backgroundColor: context.colorScheme.outlineVariant
                        .withValues(alpha: 0.25),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: context.textTheme.labelSmall?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.titleSmall?.copyWith(
              fontFamily: FontFamily.jetBrainsMono.value,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
}
