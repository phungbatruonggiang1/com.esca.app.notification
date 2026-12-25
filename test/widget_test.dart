import 'dart:async';

import 'package:esca_notification/backend.dart';
import 'package:esca_notification/kit/kit.dart';
import 'package:esca_notification/main.dart';
import 'package:esca_notification/panels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 11, 23, 14, 32);

class FakeBackend implements NotificationBackend {
  List<NoteEntry> entries = [
    NoteEntry(id: 1, source: 'guard', level: 'warning', title: 'L1 · Temperature rising', body: '82 °C, 3.4 °C/min', time: DateTime(2026, 11, 23, 14, 30)),
    NoteEntry(id: 2, source: 'anomaly', level: 'warning', title: 'Abnormal sound · Press 3', body: 'Score 0.82 for 12 s', time: DateTime(2026, 11, 23, 14, 28)),
    NoteEntry(id: 3, source: 'vision', level: 'info', title: 'Person entered Zone B', body: 'Camera 1', time: DateTime(2026, 11, 23, 14, 26)),
    NoteEntry(id: 4, source: 'iot', level: 'error', title: 'Pump relay 2 offline', body: 'Modbus address 12', time: DateTime(2026, 11, 23, 13, 58)),
    NoteEntry(id: 5, source: 'cloud', level: 'info', title: 'Update 2026.11.2 available', body: 'Settings › Cloud & updates', time: DateTime(2026, 11, 23, 9, 0)),
    NoteEntry(id: 6, source: 'iot', level: 'success', title: 'Pump relay 2 back online', body: 'Smart Device', time: DateTime(2026, 11, 22, 18, 0)),
  ];
  final closed = <int>[];
  final calls = <String>[];
  final history$ = StreamController<void>.broadcast();
  final levels$ = StreamController<GuardLevel>.broadcast();
  final countdown$ = StreamController<(int, String)>.broadcast();
  final shutdowns$ = StreamController<ShutdownNotice>.broadcast();
  LevelDetail detail = LevelDetail(
      level: const GuardLevel(2, ['tj-shed']), since: DateTime(2026, 11, 23, 14, 41), junctionC: 89, powerW: 11.8, powerMode: '15W');
  List<ServiceState> svc = const [ServiceState('esca-healthd', 'ok'), ServiceState('esca-guardd', 'ok'), ServiceState('esca-busd', 'ok')];
  QuickState q = const QuickState(link: 'LAN', cloud: 'connected', ble: null, android: 'ready', powerMode: '25W', volume: 60, brightness: 80);

  @override
  Future<List<NoteEntry>> history() async => entries;
  @override
  Future<void> close(int id) async => closed.add(id);
  @override
  Stream<void> get historyChanged => history$.stream;
  @override
  Future<LevelDetail> levelDetail() async => detail;
  @override
  Stream<GuardLevel> get levels => levels$.stream;
  @override
  Stream<(int, String)> get countdown => countdown$.stream;
  @override
  Stream<ShutdownNotice> get shutdowns => shutdowns$.stream;
  @override
  Future<List<ServiceState>> services() async => svc;
  @override
  Future<String?> version() async => '2026.11.1';
  @override
  Future<QuickState> quick() async => q;
  @override
  Future<void> setDoNotDisturb(bool on) async => calls.add('dnd $on');
  @override
  Future<void> setPreference(String key, Object value) async => calls.add('pref $key=$value');
  @override
  Future<void> shutdown(String reason) async => calls.add('shutdown $reason');
  @override
  Future<void> restart(String reason) async => calls.add('restart $reason');
  @override
  Future<void> sleep() async => calls.add('sleep');
  @override
  Future<void> launch(String appId, [Map<String, String> params = const {}]) async => calls.add('launch $appId $params');
  @override
  Future<void> dispose() async {}
}

Future<void> pumpPanel(WidgetTester tester, FakeBackend b, Panel p,
    {Stream<String> requests = const Stream.empty(), VoidCallback? onExit, EscaTokens tokens = EscaTokens.dark}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(NotificationApp(
      backend: b, initial: p, requests: requests, now: now, tokens: tokens, onExit: onExit ?? () {}));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  test('notifications fall into the centre filters by source', () {
    final b = FakeBackend();
    expect(b.entries.map(groupOf).toList(),
        [NoteGroup.alerts, NoteGroup.ai, NoteGroup.ai, NoteGroup.devices, NoteGroup.other, NoteGroup.devices]);
    expect(dayLabel(DateTime(2026, 11, 22, 9), now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 11, 20, 9), now), '20 Nov');
  });

  testWidgets('the centre lists the history by day, newest first, and filters it', (tester) async {
    final b = FakeBackend();
    await pumpPanel(tester, b, Panel.center);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(find.text('L1 · Temperature rising'), findsOneWidget);
    expect(find.text('82 °C, 3.4 °C/min · 14:30'), findsOneWidget);
    final first = tester.getTopLeft(find.text('L1 · Temperature rising')).dy;
    final later = tester.getTopLeft(find.text('Person entered Zone B')).dy;
    expect(first, lessThan(later));

    await tester.tap(find.text('Devices'));
    await tester.pump();
    expect(find.text('Pump relay 2 offline'), findsOneWidget);
    expect(find.text('Abnormal sound · Press 3'), findsNothing);

    await tester.tap(find.text('AI'));
    await tester.pump();
    expect(find.text('Abnormal sound · Press 3'), findsOneWidget);
    expect(find.text('Pump relay 2 offline'), findsNothing);
  });

  testWidgets('Clear all closes what is open and empties the centre', (tester) async {
    final b = FakeBackend();
    await pumpPanel(tester, b, Panel.center);
    await tester.tap(find.text('Clear all'));
    await tester.pump();
    expect(b.closed, containsAll([1, 2, 3, 4, 5, 6]));
    expect(find.text('No notifications'), findsOneWidget);
  });

  testWidgets('a tap outside the centre leaves the application', (tester) async {
    final b = FakeBackend();
    var left = 0;
    await pumpPanel(tester, b, Panel.center, onExit: () => left++);
    await tester.tapAt(const Offset(200, 400));
    expect(left, 1);
  });

  testWidgets('the alert detail explains L2 and what was done', (tester) async {
    final b = FakeBackend();
    var left = 0;
    await pumpPanel(tester, b, Panel.alert, onExit: () => left++);
    expect(find.text('L2 · Reducing load'), findsOneWidget);
    expect(find.text('since 14:41'), findsOneWidget);
    expect(find.text('89 °C'), findsOneWidget);
    expect(find.text('11.8 W'), findsOneWidget);
    expect(find.text('mode 15W'), findsOneWidget);
    expect(find.text('< 83 °C'), findsOneWidget);
    expect(find.text('· Android stopped (its apps closed)'), findsOneWidget);
    await tester.tap(find.text('Open log'));
    await tester.pump();
    expect(b.calls, contains('launch vn.sparc.esca.settings {page: logs}'));
    await tester.tap(find.text('OK'));
    expect(left, 1);
  });

  testWidgets('the countdown takes over at L3 and counts what the guard says', (tester) async {
    final b = FakeBackend();
    b.detail = const LevelDetail(level: GuardLevel(3, ['tj-protect']), junctionC: 96);
    await pumpPanel(tester, b, Panel.center);
    b.countdown$.add((27, 'tj-protect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    b.countdown$.add((27, 'tj-protect'));
    await tester.pump();
    expect(find.text('27'), findsOneWidget);
    expect(find.text('Critical temperature · 96 °C'), findsOneWidget);
    await tester.tap(find.text('Shut down now'));
    await tester.pump();
    expect(b.calls, contains('shutdown L3: shut down now'));
  });

  testWidgets('the power menu restarts, sleeps and shuts down through Power1', (tester) async {
    final b = FakeBackend();
    await pumpPanel(tester, b, Panel.power);
    await tester.tap(find.text('Restart'));
    await tester.pump();
    await tester.tap(find.text('Sleep'));
    await tester.pump();
    await tester.tap(find.text('Shut down'));
    await tester.pump();
    expect(b.calls, ['restart power menu', 'sleep', 'shutdown power menu']);
  });

  testWidgets('quick settings show the state of each part and switch do-not-disturb', (tester) async {
    final b = FakeBackend();
    await pumpPanel(tester, b, Panel.quick);
    expect(find.text('connected'), findsNWidgets(2));
    expect(find.text('no dongle'), findsOneWidget);
    expect(find.text('ready'), findsOneWidget);
    expect(find.text('25W'), findsOneWidget);
    await tester.tap(find.text('Do not disturb'));
    await tester.pump();
    expect(b.calls, contains('dnd true'));
    await tester.tap(find.text('All settings'));
    await tester.pump();
    expect(b.calls, contains('launch vn.sparc.esca.settings {}'));
    await tester.tap(find.text('Power menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Shut down'), findsOneWidget);
  });

  testWidgets('another application asking for a panel switches to it', (tester) async {
    final b = FakeBackend();
    final requests = StreamController<String>.broadcast();
    await pumpPanel(tester, b, Panel.center, requests: requests.stream);
    requests.add('power');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Restart'), findsOneWidget);
  });

  testWidgets('the boot splash counts services and ends when they are all up', (tester) async {
    final b = FakeBackend();
    var done = 0;
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: escaTheme(EscaTokens.dark),
        home: BootPanel(backend: b, onDone: () => done++, expected: 4, poll: const Duration(milliseconds: 100))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('Starting services · 3 of 4'), findsOneWidget);
    expect(find.text('DX-U2100 · ESCA 2026.11.1'), findsOneWidget);
    expect(done, 0);
    b.svc = [...b.svc, const ServiceState('esca-iotd', 'ok')];
    await tester.pump(const Duration(milliseconds: 150));
    expect(done, 1);
  });

  testWidgets('a shutdown notice shows the restart screen with its steps', (tester) async {
    final b = FakeBackend();
    await pumpPanel(tester, b, Panel.center);
    b.shutdowns$.add(const ShutdownNotice('restart requested', 10, restart: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Restarting'), findsOneWidget);
    expect(find.text('Stopping Android · in progress'), findsOneWidget);
    expect(shutdownSteps(0.5).map((s) => s.$1).toList(), ['Stopping Android', 'Saving logs']);
    expect(shutdownSteps(0.5).first.$2, isTrue);
  });
}
