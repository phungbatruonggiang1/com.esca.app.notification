// ESCA Notification: the system panels above every application (SDD-12).
//
// Started by esca-appmanagerd with the panel to show (`--panel=center`), or
// asked over vn.sparc.esca.NotificationUi1 once it runs. Toasts, banners and
// alerts are not drawn here: esca-notificationmgr draws them natively, so
// they appear even when Flutter does not.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'backend.dart';
import 'kit/kit.dart';
import 'panels.dart';
import 'ui_service.dart';

String _panelArg(List<String> args) {
  for (final a in args) {
    if (a.startsWith('--panel=')) return a.substring(8);
  }
  return Platform.environment['ESCA_PANEL'] ?? 'center';
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final panel = _panelArg(args);
  final bus = escaBus();
  final requests = StreamController<String>.broadcast();
  try {
    if (!await serveUi(bus, panel, requests.add)) {
      exit(0); // the running copy shows it
    }
  } catch (_) {
    // No bus: show the panel anyway.
  }
  runApp(NotificationApp(
    backend: DBusNotificationBackend(bus),
    initial: panelFrom(panel) ?? Panel.center,
    requests: requests.stream,
    status: DBusStatusSource(client: bus),
    tokens: tokensFor(Platform.environment['ESCA_THEME']),
  ));
}

class NotificationApp extends StatelessWidget {
  const NotificationApp({
    super.key,
    required this.backend,
    required this.initial,
    this.requests = const Stream.empty(),
    this.status,
    this.tokens = EscaTokens.dark,
    this.now,
    this.onExit = leaveApp,
  });

  final NotificationBackend backend;
  final Panel initial;
  final Stream<String> requests;
  final StatusSource? status;
  final EscaTokens tokens;
  final DateTime? now;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ESCA Notifications',
        debugShowCheckedModeBanner: false,
        theme: escaTheme(tokens),
        builder: (context, child) => status == null ? child! : StatusScope(source: status!, child: child!),
        home: Scaffold(
            body: PanelHost(backend: backend, initial: initial, requests: requests, now: now, onExit: onExit)),
      );
}

/// Shows one panel at a time and switches on requests and system events:
/// a countdown takes over at L3, a shutdown notice shows the restart screen.
class PanelHost extends StatefulWidget {
  const PanelHost({super.key, required this.backend, required this.initial, required this.requests, required this.onExit, this.now});

  final NotificationBackend backend;
  final Panel initial;
  final Stream<String> requests;
  final VoidCallback onExit;
  final DateTime? now;

  @override
  State<PanelHost> createState() => _PanelHostState();
}

class _PanelHostState extends State<PanelHost> {
  late Panel _panel = widget.initial;
  (int, String)? _countdown;
  ShutdownNotice? _shutdown;
  DateTime? _shutdownAt;
  Timer? _shutdownTick;
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _subs.add(widget.requests.listen((p) {
      final next = panelFrom(p);
      if (next != null && _panel != Panel.countdown && _panel != Panel.restart) setState(() => _panel = next);
    }));
    _subs.add(widget.backend.countdown.listen((c) => setState(() {
          _countdown = c;
          _panel = Panel.countdown;
        }), onError: (_) {}));
    _subs.add(widget.backend.shutdowns.listen((n) {
      setState(() {
        _shutdown = n;
        _shutdownAt = DateTime.now();
        _panel = Panel.restart;
      });
      _shutdownTick ??= Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));
    }, onError: (_) {}));
  }

  @override
  void dispose() {
    _shutdownTick?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _close() => widget.onExit();

  @override
  Widget build(BuildContext context) {
    final b = widget.backend;
    final Widget body = switch (_panel) {
      Panel.center => Column(children: [
          // The status bar stays where it was; the panel opens under it.
          _Bar(app: 'System', now: widget.now, onTap: _close),
          Expanded(child: CenterPanel(backend: b, onClose: _close, now: widget.now)),
        ]),
      Panel.alert => Column(children: [
          _Bar(app: 'System', now: widget.now, onTap: _close),
          Expanded(child: AlertPanel(backend: b, onClose: _close)),
        ]),
      Panel.countdown => Column(children: [
          _Bar(app: 'System', now: widget.now),
          Expanded(child: CountdownPanel(backend: b, seconds: _countdown?.$1, reason: _countdown?.$2)),
        ]),
      Panel.power => Column(children: [
          _Bar(app: 'System', now: widget.now, onTap: _close),
          Expanded(child: PowerPanel(backend: b, onClose: _close)),
        ]),
      Panel.quick => Column(children: [
          _Bar(app: 'Quick settings', now: widget.now, onTap: _close),
          Expanded(child: QuickPanel(backend: b, onClose: _close, onPowerMenu: () => setState(() => _panel = Panel.power))),
        ]),
      Panel.boot => BootPanel(backend: b, onDone: _close),
      Panel.restart => RestartPanel(
          notice: _shutdown ?? const ShutdownNotice('restart', 10, restart: true),
          steps: shutdownSteps(_shutdown == null || _shutdownAt == null || _shutdown!.seconds == 0
              ? 0
              : DateTime.now().difference(_shutdownAt!).inMilliseconds / (_shutdown!.seconds * 1000)),
        ),
    };
    return AnimatedSwitcher(duration: const Duration(milliseconds: 150), child: KeyedSubtree(key: ValueKey(_panel), child: body));
  }
}

/// The status bar over the panels. It is drawn from the same services as in
/// every application; here a tap on it closes the panel.
class _Bar extends StatefulWidget {
  const _Bar({required this.app, this.now, this.onTap});

  final String app;
  final DateTime? now;
  final VoidCallback? onTap;

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  StatusSource? _source;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _source ??= StatusScope.of(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = _source;
    if (s == null) return EscaStatusBar(app: widget.app, now: widget.now);
    return GestureDetector(
      onTap: widget.onTap,
      child: StreamBuilder<EscaStatus>(
        stream: s.updates,
        initialData: s.current,
        builder: (_, snap) => EscaStatusBar(app: widget.app, data: snap.data?.bar ?? const StatusBarData(), now: widget.now),
      ),
    );
  }
}

/// Where the panels' status bar gets its values; absent in tests.
class StatusScope extends InheritedWidget {
  const StatusScope({super.key, required this.source, required super.child});

  final StatusSource source;

  static StatusSource? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<StatusScope>()?.source;

  @override
  bool updateShouldNotify(StatusScope old) => old.source != source;
}
