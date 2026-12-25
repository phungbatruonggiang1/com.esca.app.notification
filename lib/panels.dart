// The panels of the Notification application (design board 8, and the boot
// and restart screens of board 9): the notification centre (N2), the alert
// detail (N4), the L3 countdown (N5), the power menu (N7), quick settings
// (N8), the boot splash (T1) and the restart screen (T8).
//
// Each is drawn over a dimmed ground standing for the application beneath;
// closing one ends this application, and the one beneath is back.

import 'dart:async';

import 'package:flutter/material.dart';

import 'backend.dart';
import 'kit/kit.dart';

enum Panel { center, alert, countdown, power, quick, boot, restart }

Panel? panelFrom(String? name) {
  for (final p in Panel.values) {
    if (p.name == name) return p;
  }
  return null;
}

// --- what a notification looks like -------------------------------------------

enum NoteGroup { alerts, devices, ai, other }

NoteGroup groupOf(NoteEntry n) {
  final s = n.source.toLowerCase();
  if (s.contains('guard') || s.contains('health') || s.contains('power')) return NoteGroup.alerts;
  if (s.contains('iot') || s.contains('bus') || s.contains('ble') || s.contains('device')) return NoteGroup.devices;
  if (s.contains('anomaly') || s.contains('vision') || s.contains('adas') || s.contains('perception') ||
      s.contains('voice') || s.contains('llm') || s.contains('assistant')) {
    return NoteGroup.ai;
  }
  return n.level == 'error' ? NoteGroup.alerts : NoteGroup.other;
}

(Color, IconData) dotOf(EscaTokens t, NoteEntry n) {
  final s = n.source.toLowerCase();
  if (s.contains('guard') || s.contains('health') || s.contains('power')) return (t.wabg, Icons.thermostat_outlined);
  if (s.contains('anomaly')) return (t.tamber, Icons.graphic_eq);
  if (s.contains('vision') || s.contains('adas') || s.contains('perception')) return (t.tteal, Icons.center_focus_strong_outlined);
  if (groupOf(n) == NoteGroup.devices) return (t.tgreen, Icons.sensors);
  if (s.contains('cloud') || s.contains('update')) return (t.tblue, Icons.system_update_alt);
  return switch (n.level) {
    'error' => (t.crbg, Icons.error_outline),
    'warning' => (t.wabg, Icons.warning_amber),
    'success' => (t.okbg, Icons.check),
    _ => (t.tblue, Icons.notifications_none),
  };
}

String hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String dayLabel(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]}';
}

/// The ground standing for the application beneath (`.dim`), with the scrim.
class _Dimmed extends StatelessWidget {
  const _Dimmed({required this.child, this.onTapOutside, this.scrim = true});

  final Widget child;
  final VoidCallback? onTapOutside;
  final bool scrim;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return Stack(fit: StackFit.expand, children: [
      CustomPaint(painter: _DimPainter(t.dim, t.dimgrid)),
      if (scrim)
        GestureDetector(onTap: onTapOutside, child: const ColoredBox(color: Color(0x9E05080A))),
      child,
    ]);
  }
}

class _DimPainter extends CustomPainter {
  _DimPainter(this.ground, this.grid);

  final Color ground, grid;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final p = Paint()..color = grid;
    for (var x = 0.0; x < size.width; x += 80) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (var y = 0.0; y < size.height; y += 80) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.ground != ground;
}

/// `.pop`: a raised card.
class _Pop extends StatelessWidget {
  const _Pop({required this.child, this.padding = const EdgeInsets.all(24), this.color});

  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.line),
        boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 48, offset: Offset(0, 18))],
      ),
      child: child,
    );
  }
}

// --- N2 · notification centre --------------------------------------------------

class CenterPanel extends StatefulWidget {
  const CenterPanel({super.key, required this.backend, required this.onClose, this.now});

  final NotificationBackend backend;
  final VoidCallback onClose;
  final DateTime? now;

  @override
  State<CenterPanel> createState() => _CenterPanelState();
}

class _CenterPanelState extends State<CenterPanel> {
  List<NoteEntry>? _entries;
  String? _error;
  NoteGroup? _filter;
  StreamSubscription<void>? _sub;

  /// Clear all hides the history up to now; open ones are also closed.
  DateTime? _clearedAt;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = widget.backend.historyChanged.listen((_) => _load(), onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final e = await widget.backend.history();
      if (mounted) {
        setState(() {
          _entries = e;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _clearAll() async {
    final open = _entries ?? const [];
    setState(() => _clearedAt = widget.now ?? DateTime.now());
    for (final n in open) {
      try {
        await widget.backend.close(n.id);
      } catch (_) {
        // Already gone from the screen: only the history keeps it.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final now = widget.now ?? DateTime.now();
    final shown = (_entries ?? const <NoteEntry>[])
        .where((n) => _clearedAt == null || n.time.isAfter(_clearedAt!))
        .where((n) => _filter == null || groupOf(n) == _filter)
        .toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    final rows = <Widget>[];
    String? day;
    for (final n in shown) {
      final d = dayLabel(n.time, now);
      if (d != day) {
        day = d;
        rows.add(Padding(padding: const EdgeInsets.fromLTRB(0, 6, 0, 8), child: EscaLabel(d)));
      }
      rows.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: NoteTile(entry: n)));
    }
    Widget chip(String label, NoteGroup? g) {
      final on = _filter == g;
      return InkWell(
        onTap: () => setState(() => _filter = g),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: on ? t.primary : t.chip, borderRadius: BorderRadius.circular(999)),
          child: Text(label, style: TextStyle(fontSize: 13, color: on ? Colors.white : t.text)),
        ),
      );
    }

    return _Dimmed(
      onTapOutside: widget.onClose,
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: 460,
          color: t.rail,
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(child: Text('Notifications', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
              EscaButton('Clear all', ghost: true, compact: true, onPressed: shown.isEmpty ? null : _clearAll),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              chip('All', null),
              const SizedBox(width: 8),
              chip('Alerts', NoteGroup.alerts),
              const SizedBox(width: 8),
              chip('Devices', NoteGroup.devices),
              const SizedBox(width: 8),
              chip('AI', NoteGroup.ai),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: _entries == null && _error == null
                  ? Column(children: [
                      for (var i = 0; i < 4; i++)
                        const Padding(padding: EdgeInsets.only(bottom: 8), child: EscaSkeleton(height: 64, radius: 12)),
                    ])
                  : _error != null && _entries == null
                      ? Center(child: EscaNote('Notifications are not available: $_error', size: 14))
                      : rows.isEmpty
                          ? const Center(child: EscaNote('No notifications', size: 15))
                          : ListView(padding: EdgeInsets.zero, children: rows),
            ),
          ]),
        ),
      ),
    );
  }
}

/// `.n`: one notification of the centre.
class NoteTile extends StatelessWidget {
  const NoteTile({super.key, required this.entry});

  final NoteEntry entry;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final (bg, icon) = dotOf(t, entry);
    final body = [
      if (entry.body.isNotEmpty) entry.body,
      if (entry.count > 1) '×${entry.count}',
      hhmm(entry.time),
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 18, color: t.text2)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(body, style: TextStyle(fontSize: 13, color: t.muted)),
          ]),
        ),
      ]),
    );
  }
}

// --- N4 · alert detail --------------------------------------------------------

/// What esca-guardd does at each level (SDD-72), for "Actions taken".
List<String> actionsAt(int level) => switch (level) {
      1 => const ['Watching temperature and memory more often', 'Nothing is slowed down yet'],
      2 => const [
          'AI Perception paused, ADAS lowered to its minimum rate',
          'Android stopped (its apps closed)',
          'GPU clock capped, power mode lowered',
        ],
      3 => const ['Outputs set to their safe state', 'Log saved', 'Shutdown counting down'],
      _ => const [],
    };

/// When the level is left again (the exit of its rules in rules.d).
(String, String)? leavesWhen(GuardLevel l) {
  if (l.reasons.contains('tj-shed')) return ('< 83 °C', 'for 1 minute');
  if (l.reasons.contains('tj-watch')) return ('< 76 °C', 'for 1 minute');
  if (l.reasons.contains('tj-rising')) return ('< 1 °C/min', 'for 1 minute');
  if (l.reasons.contains('memory-low')) return ('> 800 MB free', 'for 1 minute');
  if (l.reasons.contains('memory-pressure')) return ('PSI < 5 %', 'for 1 minute');
  return null;
}

extension on (String, String) {
  String get value => $1;
  String get caption => $2;
}

class AlertPanel extends StatefulWidget {
  const AlertPanel({super.key, required this.backend, required this.onClose});

  final NotificationBackend backend;
  final VoidCallback onClose;

  @override
  State<AlertPanel> createState() => _AlertPanelState();
}

class _AlertPanelState extends State<AlertPanel> {
  LevelDetail? _d;
  StreamSubscription<GuardLevel>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = widget.backend.levels.listen((_) => _load(), onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await widget.backend.levelDetail();
    if (mounted) setState(() => _d = d);
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final d = _d;
    Widget tile(String k, String v, String c) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              EscaLabel(k),
              const SizedBox(height: 6),
              Text(v, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              Text(c, style: TextStyle(fontSize: 13, color: t.muted)),
            ]),
          ),
        );
    final level = d?.level ?? GuardLevel.normal;
    final (fg, _) = switch (level.level) { 1 => (t.wat, 0), 2 => (t.l2t, 0), 3 => (t.crt, 0), _ => (t.okt, 0) };
    final leaves = leavesWhen(level);
    final why = level.level == 0
        ? 'The board is running normally.'
        : level.reasons.any((r) => r.startsWith('tj'))
            ? 'The junction reached ${d?.junctionC?.round() ?? '—'} °C. The board has no fan, so ESCA lowers power before the hardware has to throttle.'
            : 'ESCA is reducing load: ${level.reasons.map(reasonText).join(', ')}.';
    return _Dimmed(
      onTapOutside: widget.onClose,
      child: Center(
        child: SizedBox(
          width: 800,
          child: _Pop(
            padding: const EdgeInsets.all(28),
            child: d == null
                ? const SizedBox(height: 200, child: Center(child: EscaSpinner()))
                : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Expanded(
                          child: Text(level.level == 0 ? 'L0 · Normal' : 'L${level.level} · ${level.name}',
                              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: fg))),
                      if (d.since != null) EscaTag('since ${hhmm(d.since!)}'),
                    ]),
                    const SizedBox(height: 18),
                    Text(why, style: TextStyle(fontSize: 16, color: t.text2, height: 1.45)),
                    const SizedBox(height: 18),
                    Row(children: [
                      tile('Junction', d.junctionC == null ? '—' : '${d.junctionC!.round()} °C', 'limit 95 °C'),
                      const SizedBox(width: 12),
                      tile('Power', d.powerW == null ? '—' : '${d.powerW!.toStringAsFixed(1)} W',
                          d.powerMode == null ? 'mode unknown' : 'mode ${d.powerMode}'),
                      const SizedBox(width: 12),
                      tile('Leaves L${level.level}', leaves?.value ?? '—', leaves?.caption ?? 'when its cause clears'),
                    ]),
                    if (actionsAt(level.level).isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const EscaLabel('Actions taken'),
                      const SizedBox(height: 8),
                      for (final a in actionsAt(level.level))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text('· $a', style: TextStyle(fontSize: 15, color: t.text2)),
                        ),
                    ],
                    const SizedBox(height: 18),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      EscaButton('Open log', ghost: true,
                          onPressed: () => unawaited(
                              escaAct(context, () => widget.backend.launch('vn.sparc.esca.settings', {'page': 'logs'})))),
                      const SizedBox(width: 10),
                      EscaButton('OK', onPressed: widget.onClose),
                    ]),
                  ]),
          ),
        ),
      ),
    );
  }
}

// --- N5 · L3 countdown --------------------------------------------------------

class CountdownPanel extends StatefulWidget {
  const CountdownPanel({super.key, required this.backend, this.seconds, this.reason, this.junctionC});

  final NotificationBackend backend;
  final int? seconds;
  final String? reason;
  final double? junctionC;

  @override
  State<CountdownPanel> createState() => _CountdownPanelState();
}

class _CountdownPanelState extends State<CountdownPanel> {
  late int _left = widget.seconds ?? 60;
  String? _reason;
  double? _tj;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _reason = widget.reason;
    _tj = widget.junctionC;
    // The guard says the time left every second; between its ticks, and if
    // one is lost, the screen keeps counting on its own.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _left = (_left - 1).clamp(0, 9999)));
    if (_tj == null) {
      widget.backend.levelDetail().then((d) {
        if (mounted) setState(() => _tj = d.junctionC);
      }).catchError((_) {});
    }
  }

  @override
  void didUpdateWidget(CountdownPanel old) {
    super.didUpdateWidget(old);
    if (widget.seconds != null) _left = widget.seconds!;
    if (widget.reason != null) _reason = widget.reason;
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final hot = (_reason ?? '').contains('tj') || (_reason ?? '').toLowerCase().contains('temp') || _tj != null;
    return ColoredBox(
      color: t.critbg,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.warning_amber_rounded, size: 64, color: t.crittitle),
          const SizedBox(height: 18),
          Text(hot ? 'Critical temperature${_tj == null ? '' : ' · ${_tj!.round()} °C'}' : 'Critical: ${reasonText(_reason ?? '')}',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: t.crittitle)),
          const SizedBox(height: 18),
          Text('Outputs set to safe state, log saved. The board shuts down in', style: TextStyle(fontSize: 18, color: t.critt)),
          const SizedBox(height: 18),
          Text('$_left',
              style: TextStyle(
                  fontSize: 120, fontWeight: FontWeight.w700, height: 1, color: t.text, fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 18),
          Text('seconds', style: TextStyle(fontSize: 16, color: t.critt)),
          const SizedBox(height: 18),
          EscaDangerButton('Shut down now',
              onPressed: () => unawaited(escaAct(context, () => widget.backend.shutdown('L3: shut down now')))),
          const SizedBox(height: 18),
          Text('Cannot be cancelled at L3; the hardware cuts power at 104 °C regardless',
              style: TextStyle(fontSize: 13, color: t.critt2)),
        ]),
      ),
    );
  }
}

// --- N7 · power menu ----------------------------------------------------------

class PowerPanel extends StatelessWidget {
  const PowerPanel({super.key, required this.backend, required this.onClose});

  final NotificationBackend backend;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    Widget wide(Widget b) => SizedBox(width: double.infinity, child: b);
    return _Dimmed(
      onTapOutside: onClose,
      child: Center(
        child: SizedBox(
          width: 440,
          child: _Pop(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              const Text('Power', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              wide(EscaButton('Restart', ghost: true, onPressed: () => unawaited(escaAct(context, () => backend.restart('power menu'))))),
              const SizedBox(height: 12),
              wide(EscaButton('Sleep', ghost: true, onPressed: () => unawaited(escaAct(context, backend.sleep)))),
              const SizedBox(height: 12),
              wide(EscaDangerButton('Shut down', onPressed: () => unawaited(escaAct(context, () => backend.shutdown('power menu'))))),
              const SizedBox(height: 12),
              Text('Running apps are told first; Android is stopped cleanly', style: TextStyle(fontSize: 13, color: t.muted)),
            ]),
          ),
        ),
      ),
    );
  }
}

// --- N8 · quick settings ------------------------------------------------------

class QuickPanel extends StatefulWidget {
  const QuickPanel({super.key, required this.backend, required this.onClose, required this.onPowerMenu});

  final NotificationBackend backend;
  final VoidCallback onClose;
  final VoidCallback onPowerMenu;

  @override
  State<QuickPanel> createState() => _QuickPanelState();
}

class _QuickPanelState extends State<QuickPanel> {
  QuickState? _q;

  @override
  void initState() {
    super.initState();
    widget.backend.quick().then((q) {
      if (mounted) setState(() => _q = q);
    }).catchError((_) {
      if (mounted) setState(() => _q = const QuickState());
    });
  }

  Future<void> _set(String key, int v) async {
    setState(() => _q = key == 'audio.volume' ? _q!.copyWith(volume: v) : _q!.copyWith(brightness: v));
    await escaAct(context, () => widget.backend.setPreference(key, v));
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final q = _q;
    Widget slider(String label, int value, String key) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          EscaLabel(label),
          SliderTheme(
            data: SliderThemeData(
                activeTrackColor: t.primary, inactiveTrackColor: t.chip, thumbColor: Colors.white, trackHeight: 8, overlayShape: SliderComponentShape.noOverlay),
            child: Slider(
              value: value.toDouble().clamp(0, 100),
              max: 100,
              onChanged: (v) => setState(() => _q = key == 'audio.volume' ? _q!.copyWith(volume: v.round()) : _q!.copyWith(brightness: v.round())),
              onChangeEnd: (v) => unawaited(_set(key, v.round())),
            ),
          ),
        ]);
    return _Dimmed(
      scrim: false,
      onTapOutside: widget.onClose,
      child: Stack(children: [
        Positioned.fill(child: GestureDetector(onTap: widget.onClose, behavior: HitTestBehavior.opaque)),
        Positioned(
          right: 16,
          top: 12,
          width: 440,
          child: _Pop(
            padding: const EdgeInsets.all(18),
            color: t.rail,
            child: q == null
                ? const SizedBox(height: 240, child: Center(child: EscaSpinner()))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.3,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        EscaQuickTile(label: q.link ?? 'Network', value: q.link == null ? 'no uplink' : 'connected', on: q.link != null,
                            onTap: () => unawaited(widget.backend.launch('vn.sparc.esca.settings', {'page': 'network'}))),
                        EscaQuickTile(label: 'Cloud', value: q.cloud ?? 'not running', on: q.cloud == 'connected',
                            onTap: () => unawaited(widget.backend.launch('vn.sparc.esca.settings', {'page': 'cloud'}))),
                        EscaQuickTile(label: 'BLE', value: q.ble ?? 'no dongle', on: q.ble != null && q.ble != 'none paired',
                            onTap: () => unawaited(widget.backend.launch('vn.sparc.esca.settings', {'page': 'bluetooth'}))),
                        EscaQuickTile(label: 'Android', value: q.android ?? 'not installed', on: q.android == 'ready',
                            onTap: () => unawaited(widget.backend.launch('vn.sparc.esca.settings', {'page': 'android'}))),
                        EscaQuickTile(
                          label: 'Do not disturb',
                          value: q.dnd ? 'on' : null,
                          on: q.dnd,
                          onTap: () async {
                            final on = !q.dnd;
                            setState(() => _q = q.copyWith(dnd: on));
                            await escaAct(context, () => widget.backend.setDoNotDisturb(on));
                          },
                        ),
                        EscaQuickTile(label: 'Power', value: q.powerMode ?? '—', on: q.powerMode != null, onTap: widget.onPowerMenu),
                      ],
                    ),
                    const SizedBox(height: 14),
                    slider('Volume', q.volume, 'audio.volume'),
                    const SizedBox(height: 10),
                    slider('Brightness', q.brightness, 'ui.brightness'),
                    const SizedBox(height: 14),
                    Row(children: [
                      TextButton(
                          onPressed: () => unawaited(widget.backend.launch('vn.sparc.esca.settings')),
                          child: Text('All settings', style: TextStyle(color: t.blue2, fontSize: 14))),
                      const Spacer(),
                      TextButton(onPressed: widget.onPowerMenu, child: Text('Power menu', style: TextStyle(color: t.blue2, fontSize: 14))),
                    ]),
                  ]),
          ),
        ),
      ]),
    );
  }
}

// --- T1 · boot splash and T8 · restart ----------------------------------------

class BootPanel extends StatefulWidget {
  const BootPanel({super.key, required this.backend, required this.onDone, this.expected = 12, this.poll = const Duration(seconds: 1)});

  final NotificationBackend backend;
  final VoidCallback onDone;

  /// Services the board starts, for "7 of 12" before healthd knows them all.
  final int expected;
  final Duration poll;

  @override
  State<BootPanel> createState() => _BootPanelState();
}

class _BootPanelState extends State<BootPanel> {
  List<ServiceState> _s = const [];
  String? _version;
  Timer? _timer;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    widget.backend.version().then((v) {
      if (mounted) setState(() => _version = v);
    });
    _poll();
    _timer = Timer.periodic(widget.poll, (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      final s = await widget.backend.services();
      if (!mounted) return;
      setState(() => _s = s);
      final total = s.length > widget.expected ? s.length : widget.expected;
      if (!_done && s.where((x) => x.state != 'failed').length >= total) {
        _done = true;
        widget.onDone();
      }
    } catch (_) {
      // esca-healthd is not up yet.
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final total = _s.length > widget.expected ? _s.length : widget.expected;
    final up = _s.where((x) => x.state == 'ok' || x.state == 'degraded').length;
    return ColoredBox(
      color: t.screen,
      child: Stack(children: [
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('ESCA', style: TextStyle(fontSize: 64, fontWeight: FontWeight.w700, letterSpacing: 6)),
            const SizedBox(height: 28),
            const EscaSpinner(size: 34, stroke: 3.5),
            const SizedBox(height: 22),
            Text('Starting services · $up of $total', style: TextStyle(fontSize: 15, color: t.muted)),
            const SizedBox(height: 14),
            EscaProgress(value: total == 0 ? null : up / total, width: 360),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 28,
          child: Center(child: EscaNote('DX-U2100 · ESCA ${_version ?? ''}'.trim())),
        ),
      ]),
    );
  }
}

class RestartPanel extends StatelessWidget {
  const RestartPanel({super.key, required this.notice, this.steps = const []});

  final ShutdownNotice notice;

  /// (step, done) pairs, in order.
  final List<(String, bool)> steps;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return ColoredBox(
      color: t.screen,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('ESCA', style: TextStyle(fontSize: 64, fontWeight: FontWeight.w700, letterSpacing: 6)),
          const SizedBox(height: 28),
          const EscaSpinner(size: 34, stroke: 3.5),
          const SizedBox(height: 22),
          Text(notice.restart ? 'Restarting' : 'Shutting down', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
          const SizedBox(height: 18),
          for (final (s, done) in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('$s · ${done ? 'done' : 'in progress'}', style: TextStyle(fontSize: 15, color: done ? t.muted : t.text2)),
            ),
        ]),
      ),
    );
  }
}

/// The steps of a shutdown as the services take them, by time elapsed of
/// the grace period Power1 announced.
List<(String, bool)> shutdownSteps(double elapsedFraction) {
  const steps = ['Stopping Android', 'Saving logs', 'Setting outputs to safe state'];
  final done = (elapsedFraction * steps.length).floor();
  return [for (var i = 0; i < steps.length && i <= done; i++) (steps[i], i < done)];
}
