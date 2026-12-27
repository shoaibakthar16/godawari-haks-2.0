import 'dart:io';
import 'package:local_notifier/local_notifier.dart';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

class _VeriCallTrayHandler with TrayListener, WindowListener {
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized || !Platform.isWindows) return;
    _initialized = true;

    try {
      await windowManager.ensureInitialized();
      await windowManager.setPreventClose(true);
      await windowManager.setTitle('DeepShield — Deepfake & Privacy Guard');
      windowManager.addListener(this);
    } catch (e) {
      stderr.writeln('[VeriCall] windowManager init failed: $e');
    }

    try {
      await localNotifier.setup(
        appName: 'DeepShield',
        shortcutPolicy: ShortcutPolicy.requireCreate,
      );
    } catch (e) {
      stderr.writeln('[VeriCall] localNotifier init failed: $e');
    }

    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final iconPath = '$exeDir\\data\\flutter_assets\\windows\\runner\\resources\\app_icon.ico';
      const fallbackIcon = 'windows\\runner\\resources\\app_icon.ico';
      final resolvedIcon = File(iconPath).existsSync()
          ? iconPath
          : (File(fallbackIcon).existsSync() ? fallbackIcon : '');

      if (resolvedIcon.isNotEmpty) {
        await trayManager.setIcon(resolvedIcon);
      }
      await trayManager.setToolTip('DeepShield — Background Guard Active');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'open', label: 'Open DeepShield'),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: 'Quit DeepShield'),
          ],
        ),
      );
      trayManager.addListener(this);
    } catch (e) {
      stderr.writeln('[VeriCall] trayManager init failed: $e');
    }
  }

  @override
  void onWindowClose() async {
    final preventClose = await windowManager.isPreventClose();
    if (preventClose) {
      await windowManager.hide();
    }
  }

  @override
  void onTrayIconMouseDown() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    if (menuItem.key == 'open') {
      await windowManager.show();
      await windowManager.focus();
    } else if (menuItem.key == 'quit') {
      await windowManager.setPreventClose(false);
      await trayManager.destroy();
      exit(0);
    }
  }
}

final _handler = _VeriCallTrayHandler();

Future<void> initDesktopTray() => _handler.init();

/// Fires a native Windows toast notification + guaranteed bottom-right popup
/// fallback using PowerShell Toast/NotifyIcon so alerts appear even when
/// Windows blocks unpackaged AUMID toasts.
Future<void> showNativePrivacyNotification(String device, String appName) async {
  if (!Platform.isWindows) return;

  final safeTitle = 'DeepShield Alert: $device Accessed';
  final safeBody = '$appName is accessing your ${device.toLowerCase()} in the background.';

  // 1) Native Windows Toast via local_notifier
  bool toastSent = false;
  try {
    final notification = LocalNotification(
      identifier: 'vericall_${device}_${DateTime.now().millisecondsSinceEpoch}',
      title: safeTitle,
      body: safeBody,
    );
    await notification.show();
    toastSent = true;
  } catch (e) {
    stderr.writeln('[VeriCall] localNotifier.show failed: $e');
  }

  // 2) PowerShell NotifyIcon balloon fallback ONLY if native toast failed
  if (toastSent) return;
  try {
    final escapedTitle = safeTitle.replaceAll("'", "''");
    final escapedBody = safeBody.replaceAll("'", "''");
    final psScript = '''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
\$n = New-Object System.Windows.Forms.NotifyIcon
\$n.Icon = [System.Drawing.SystemIcons]::Shield
\$n.Visible = \$true
\$n.ShowBalloonTip(5000, '$escapedTitle', '$escapedBody', [System.Windows.Forms.ToolTipIcon]::Warning)
Start-Sleep -Seconds 6
\$n.Dispose()
''';
    await Process.start(
      'powershell',
      ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', psScript],
      mode: ProcessStartMode.detached,
    );
  } catch (e) {
    stderr.writeln('[VeriCall] balloon fallback failed: $e');
  }
}
