// What the Notification application reads and does, behind an interface so
// every panel can be tested without the bus.
//
// History and do-not-disturb: Notification1 (esca-notificationmgr, SDD-12).
// Level, countdown and its reasons: Guard1 (SDD-72). Readings: Health1.
// Power mode, shutdown and restart: Power1 (SDD-74). Quick settings: the
// preferences of Settings1, Cloud1, Ble1 and Android1.

import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'kit/kit.dart';

/// One entry of the notification history.
@immutable
class NoteEntry {
  const NoteEntry({
    required this.id,
    required this.source,
    required this.level,
    required this.title,
    required this.body,
    required this.time,
    this.count = 1,
  });

  final int id;

  /// The posting service, such as "anomaly" or "guard".
  final String source;

  /// info, success, warning or error.
  final String level;
  final String title, body;
  final DateTime time;

  /// Repeats merged into this one.
  final int count;
}

/// What the alert detail (N4) shows about the current level.
@immutable
class LevelDetail {
  const LevelDetail({required this.level, this.since, this.junctionC, this.powerW, this.powerMode});

  final GuardLevel level;
  final DateTime? since;
  final double? junctionC;
  final double? powerW;
  final String? powerMode;
}

/// One service as esca-healthd knows it.
@immutable
class ServiceState {
  const ServiceState(this.name, this.state, [this.reason = '']);

  final String name;

  /// ok, degraded or failed.
  final String state;
  final String reason;
}

@immutable
class QuickState {
  const QuickState({
    this.link,
    this.cloud,
    this.ble,
    this.android,
    this.dnd = false,
    this.powerMode,
    this.volume = 70,
    this.brightness = 80,
  });

  /// "LAN · 1 Gb/s" or null when there is no uplink.
  final String? link;

  /// connected, offline or null when the client is absent.
  final String? cloud;
  final String? ble;
  final String? android;
  final bool dnd;
  final String? powerMode;
  final int volume, brightness;

  QuickState copyWith({bool? dnd, int? volume, int? brightness}) => QuickState(
      link: link,
      cloud: cloud,
      ble: ble,
      android: android,
      dnd: dnd ?? this.dnd,
      powerMode: powerMode,
      volume: volume ?? this.volume,
      brightness: brightness ?? this.brightness);
}

/// A shutdown or restart under way (Power1.PrepareForShutdown).
@immutable
class ShutdownNotice {
  const ShutdownNotice(this.reason, this.seconds, {this.restart = false});

  final String reason;
  final int seconds;
  final bool restart;
}

abstract interface class NotificationBackend {
  Future<List<NoteEntry>> history();
  Future<void> close(int id);
  Stream<void> get historyChanged;

  Future<LevelDetail> levelDetail();
  Stream<GuardLevel> get levels;

  /// Guard1.Countdown(seconds, reason) at L3.
  Stream<(int, String)> get countdown;
  Stream<ShutdownNotice> get shutdowns;

  Future<List<ServiceState>> services();
  Future<String?> version();

  Future<QuickState> quick();
  Future<void> setDoNotDisturb(bool on);
  Future<void> setPreference(String key, Object value);

  Future<void> shutdown(String reason);
  Future<void> restart(String reason);
  Future<void> sleep();

  /// Opens another application through esca-appmanagerd.
  Future<void> launch(String appId, [Map<String, String> params = const {}]);
  Future<void> dispose();
}

class DBusNotificationBackend implements NotificationBackend {
  DBusNotificationBackend([DBusClient? client]) : _c = client ?? escaBus();

  final DBusClient _c;
  DateTime? _levelSince;

  static const _note = 'vn.sparc.esca.Notification1';
  static const _guard = 'vn.sparc.esca.Guard1';
  static const _power = 'vn.sparc.esca.Power1';
  static const _health = 'vn.sparc.esca.Health1';
  static const _settings = 'vn.sparc.esca.Settings1';

  @override
  Future<List<NoteEntry>> history() async {
    final r = await escaCall(_c, _note, 'List', [escaVariants({'limit': 500})]);
    return [
      for (final e in (r.first as DBusArray).children)
        if (e is DBusStruct)
          NoteEntry(
            id: e.children[0].asUint32(),
            source: e.children[1].asString(),
            level: e.children[2].asString(),
            title: e.children[3].asString(),
            body: e.children[4].asString(),
            time: DateTime.fromMillisecondsSinceEpoch(_ms(e.children[5].asInt64())),
            count: e.children[6].asUint32(),
          ),
    ];
  }

  /// The history stores seconds or milliseconds since the epoch; take either.
  static int _ms(int t) => t < 100000000000 ? t * 1000 : t;

  @override
  Future<void> close(int id) async {
    await escaCall(_c, _note, 'Close', [DBusUint32(id)]);
  }

  @override
  Stream<void> get historyChanged => StreamGroup.merge([
        escaSignals(_c, _note, 'Shown'),
        escaSignals(_c, _note, 'Closed'),
      ]).map((_) {});

  @override
  Future<LevelDetail> levelDetail() async {
    final l = await escaTry(_c, _guard, 'GetLevel');
    final level = l == null ? GuardLevel.normal : GuardLevel(l[0].asUint32(), l[1].asStringArray().toList());
    if (level.level == 0) {
      _levelSince = null;
    } else {
      _levelSince ??= DateTime.now();
    }
    double? tj, mw;
    final h = await escaTry(_c, _health, 'GetSnapshot');
    if (h != null) {
      final m = escaDict(h.first);
      double? metric(String k) {
        final v = m[k];
        return v is List && v.isNotEmpty ? asDouble(v.first) : asDouble(v);
      }

      tj = metric('tj_c');
      mw = metric('vdd_in_mw');
    }
    final mode = await escaTry(_c, _power, 'GetMode');
    return LevelDetail(
        level: level, since: _levelSince, junctionC: tj, powerW: mw == null ? null : mw / 1000, powerMode: mode?.first.asString());
  }

  @override
  Stream<GuardLevel> get levels => escaSignals(_c, _guard, 'LevelChanged').map((s) {
        _levelSince = s.values[0].asUint32() == 0 ? null : DateTime.now();
        return GuardLevel(s.values[0].asUint32(), s.values[2].asStringArray().toList());
      });

  @override
  Stream<(int, String)> get countdown =>
      escaSignals(_c, _guard, 'Countdown').map((s) => (s.values[0].asUint32(), s.values[1].asString()));

  @override
  Stream<ShutdownNotice> get shutdowns => escaSignals(_c, _power, 'PrepareForShutdown').map((s) {
        final reason = s.values[0].asString();
        return ShutdownNotice(reason, s.values[1].asUint32(), restart: reason.toLowerCase().contains('restart'));
      });

  @override
  Future<List<ServiceState>> services() async {
    final r = await escaCall(_c, _health, 'GetServices', const []);
    return [
      for (final e in (r.first as DBusArray).children)
        if (e is DBusStruct) ServiceState(e.children[0].asString(), e.children[1].asString(), e.children[2].asString()),
    ];
  }

  /// The image's version, from os-release.
  @override
  Future<String?> version() async {
    try {
      for (final line in await File('/etc/os-release').readAsLines()) {
        if (line.startsWith('VERSION_ID=')) return line.substring(11).replaceAll('"', '');
      }
    } catch (_) {}
    return null;
  }

  Future<Object?> _pref(String key) async {
    final r = await escaTry(_c, _settings, 'Get', [DBusString(key)], 'vn.sparc.esca.Settings1.Preferences');
    return r == null ? null : escaJson(r.first);
  }

  @override
  Future<QuickState> quick() async {
    final up = await escaTry(_c, _settings, 'GetUplink', const [], 'vn.sparc.esca.Settings1.Ethernet');
    final iface = up?.first.asString() ?? '';
    final cloud = await escaTry(_c, 'vn.sparc.esca.Cloud1', 'GetStatus');
    final ble = await escaTry(_c, 'vn.sparc.esca.Ble1', 'ListDevices');
    final android = await escaTry(_c, 'vn.sparc.esca.Android1', 'GetState');
    final mode = await escaTry(_c, _power, 'GetMode');
    String? bleText;
    if (ble != null) {
      final paired = (ble.first as DBusArray).children.where((d) => d is DBusStruct && d.children[3].asBoolean()).length;
      bleText = paired == 0 ? 'none paired' : '$paired paired';
    }
    return QuickState(
      link: iface.isEmpty ? null : linkLabel(iface),
      cloud: cloud == null ? null : (escaDict(cloud.first)['connected'] == true ? 'connected' : 'offline'),
      ble: bleText,
      android: android?.first.asString(),
      dnd: await _pref('notify.dnd') == true,
      powerMode: mode?.first.asString(),
      volume: asInt(await _pref('audio.volume')) ?? 70,
      brightness: asInt(await _pref('ui.brightness')) ?? 80,
    );
  }

  @override
  Future<void> setDoNotDisturb(bool on) async {
    await escaCall(_c, _note, 'SetDoNotDisturb', [DBusBoolean(on)]);
    await setPreference('notify.dnd', on);
  }

  @override
  Future<void> setPreference(String key, Object value) async {
    await escaCall(_c, _settings, 'Set', [DBusString(key), DBusString(value is String ? '"$value"' : '$value')],
        iface: 'vn.sparc.esca.Settings1.Preferences');
  }

  @override
  Future<void> shutdown(String reason) async {
    await escaCall(_c, _power, 'Shutdown', [DBusString(reason)]);
  }

  @override
  Future<void> restart(String reason) async {
    await escaCall(_c, _power, 'Restart', [DBusString(reason)]);
  }

  @override
  Future<void> sleep() async {
    await escaCall(_c, 'org.freedesktop.login1', 'Suspend', const [DBusBoolean(true)],
        iface: 'org.freedesktop.login1.Manager', path: '/org/freedesktop/login1');
  }

  @override
  Future<void> launch(String appId, [Map<String, String> params = const {}]) async {
    await escaCall(_c, 'vn.sparc.esca.AppManager1', 'Launch', [
      DBusString(appId),
      DBusDict(DBusSignature('s'), DBusSignature('s'), {for (final e in params.entries) DBusString(e.key): DBusString(e.value)}),
    ]);
  }

  @override
  Future<void> dispose() => _c.close();
}

/// Merges streams (a tiny StreamGroup, so no package is needed for it).
class StreamGroup {
  static Stream<T> merge<T>(List<Stream<T>> streams) {
    late StreamController<T> c;
    final subs = <StreamSubscription<T>>[];
    c = StreamController<T>.broadcast(
      onListen: () {
        for (final s in streams) {
          subs.add(s.listen(c.add, onError: c.addError));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
        subs.clear();
      },
    );
    return c.stream;
  }
}
