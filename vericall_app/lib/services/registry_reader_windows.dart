import 'dart:io';
import 'package:win32_registry/win32_registry.dart';

/// Scans BOTH NonPackaged desktop apps (chrome.exe, zoom.exe, etc.) AND
/// packaged Microsoft Store / UWP apps (Windows Camera, WhatsApp, Location).
String? findActiveMediaApp(String device) {
  if (!Platform.isWindows) return null;

  for (final suffix in [r'\NonPackaged', '']) {
    final basePath =
        r'SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\'
        '$device$suffix';
    try {
      final key = Registry.openPath(RegistryHive.currentUser, path: basePath);
      for (final subName in key.subkeyNames) {
        if (subName == 'NonPackaged') continue;
        try {
          final sub = Registry.openPath(
            RegistryHive.currentUser,
            path: '$basePath\\$subName',
          );
          final stop = sub.getValueAsInt('LastUsedTimeStop');
          final start = sub.getValueAsInt('LastUsedTimeStart');
          sub.close();
          if (start != null && start > 0 && (stop == null || stop == 0)) {
            final cleaned = subName.replaceAll('#', '\\');
            final parts = cleaned.split('\\');
            key.close();
            return parts.isNotEmpty ? parts.last : cleaned;
          }
        } catch (_) {
          continue;
        }
      }
      key.close();
    } catch (_) {
      continue;
    }
  }
  return null;
}
