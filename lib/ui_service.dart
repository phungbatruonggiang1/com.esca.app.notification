// The Notification application's own bus name, vn.sparc.esca.NotificationUi1:
// other applications ask it to show a panel instead of starting a second copy.
//
//   Show(s panel)   center, alert, countdown, power, quick, boot or restart

import 'dart:async';

import 'package:dbus/dbus.dart';

const kUiName = 'vn.sparc.esca.NotificationUi1';

class _UiObject extends DBusObject {
  _UiObject(this.onShow) : super(DBusObjectPath('/vn/sparc/esca/NotificationUi1'));

  final void Function(String panel) onShow;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface == kUiName && call.name == 'Show' && call.signature == DBusSignature('s')) {
      onShow(call.values.first.asString());
      return DBusMethodSuccessResponse();
    }
    return DBusMethodErrorResponse.unknownMethod();
  }
}

/// Owns the name and calls [onShow] for each request. Returns false when
/// another copy already owns it; that copy has then been asked to show
/// [panel], and this one should exit.
Future<bool> serveUi(DBusClient client, String panel, void Function(String) onShow) async {
  final reply = await client.requestName(kUiName, flags: {DBusRequestNameFlag.doNotQueue});
  if (reply != DBusRequestNameReply.primaryOwner && reply != DBusRequestNameReply.alreadyOwner) {
    try {
      await DBusRemoteObject(client, name: kUiName, path: DBusObjectPath('/vn/sparc/esca/NotificationUi1'))
          .callMethod(kUiName, 'Show', [DBusString(panel)]);
    } catch (_) {}
    return false;
  }
  await client.registerObject(_UiObject(onShow));
  return true;
}
