# ESCA Notification

The system panels of the ESCA interface on the DX-U2100 (SDD-12, design
board 8): the notification centre, the alert detail, the L3 shutdown
countdown, the power menu and quick settings, plus the boot and restart
screens of board 9.

Toasts, banners and alerts are not drawn here. esca-notificationmgr draws
them natively on the overlay layers, so they appear even when Flutter does
not (SDD-12 BC02). This application is the part that needs a full screen.

## How a panel opens

Every ESCA application draws the status bar; a tap on it opens the
notification centre. The application asks `vn.sparc.esca.NotificationUi1`
`Show(panel)` when this application is running, or esca-appmanagerd to start
it with `--panel=<panel>`:

| Panel | Shows |
|---|---|
| `center` | History from Notification1 by day, filtered All / Alerts / Devices / AI; Clear all |
| `alert` | The current level from Guard1, junction and power from Health1 and Power1, when it ends, what was done |
| `countdown` | Guard1 `Countdown` at L3, with Shut down now (Power1) |
| `power` | Restart and Shut down (Power1), Sleep (logind) |
| `quick` | Uplink, cloud, BLE, Android, do-not-disturb, power mode; volume and brightness preferences |
| `boot` | Services up out of those expected (Health1), until all are |
| `restart` | Power1 `PrepareForShutdown` |

A countdown or a shutdown notice takes over whatever panel is open. Closing
a panel ends the application and the one beneath is back.

## Layout

    lib/backend.dart     the services, behind an interface
    lib/panels.dart      the panels
    lib/ui_service.dart  vn.sparc.esca.NotificationUi1
    lib/kit/             the shared ESCA look, copied from ESCA Home

## Building and testing on the development host

    flutter pub get
    flutter analyze
    flutter test

`ESCA_BUS=session` runs it on the session bus, `ESCA_THEME=light` in the
light theme. `test_screenshots/` renders each panel in both themes.
