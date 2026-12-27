import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/analysis_result.dart';
import 'api_service.dart';
import 'desktop_tray.dart';
import 'registry_reader.dart';
import 'voice_alert_service.dart';

class PrivacyMonitorService extends ChangeNotifier {
  static const _allowlistKey = 'vericall_allowed_apps';

  final VoiceAlertService voiceAlert;
  Timer? _timer;

  // Empty by default so websites in Chrome/Edge and all apps trigger alerts until user allows them
  List<String> allowedApps = [];
  bool alertOnAllApps = true;

  String? activeCameraApp;
  String? activeMicApp;
  String? activeLocationApp;
  final Map<String, DateTime> _lastAlertByKey = {};
  final List<PrivacyAlertEvent> events = [];
  PrivacyAlertEvent? activePopupEvent;

  PrivacyMonitorService({required this.voiceAlert});

  Future<void> init() async {
    await voiceAlert.init();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_allowlistKey);
    if (saved != null) {
      allowedApps = saved;
    }
    startPolling();
  }

  void startPolling() {
    _timer?.cancel();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _pollRegistry());
    _pollRegistry();
  }

  Future<void> addAllowedApp(String appExe) async {
    final normalized = appExe.trim().toLowerCase();
    if (normalized.isEmpty || allowedApps.contains(normalized)) return;
    allowedApps.add(normalized);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_allowlistKey, allowedApps);
    if (activePopupEvent?.appName.toLowerCase() == normalized) {
      activePopupEvent = null;
    }
    notifyListeners();
  }

  Future<void> removeAllowedApp(String appExe) async {
    allowedApps.remove(appExe.toLowerCase());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_allowlistKey, allowedApps);
    notifyListeners();
  }

  void dismissPopup() {
    activePopupEvent = null;
    notifyListeners();
  }

  void triggerTestPopup({String device = 'Microphone', String appName = 'unknown_app.exe'}) {
    final evt = PrivacyAlertEvent(device: device, appName: appName, isAllowed: false);
    events.insert(0, evt);
    activePopupEvent = evt;
    showNativePrivacyNotification(device, appName);
    notifyListeners();
  }

  Future<void> _pollRegistry() async {
    String? cam = _findActiveApp('webcam');
    String? mic = _findActiveApp('microphone');
    String? loc = _findActiveApp('location');

    // Fallback to live WASAPI Core Audio detector via backend (fixes Windows 11 26H2 ConsentStore lag)
    try {
      final res = await http
          .get(Uri.parse('${ApiService.defaultLocalPrivacyUrl}/privacy/live'))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final active = (data['active'] as List<dynamic>?) ?? const [];
        for (final item in active) {
          final m = item as Map<String, dynamic>;
          final dev = (m['device'] ?? '').toString();
          final app = (m['app_name'] ?? '').toString();
          if (app.isEmpty) continue;
          if (dev == 'Microphone') mic ??= app;
          if (dev == 'Camera') cam ??= app;
          if (dev == 'Location') loc ??= app;
        }
      }
    } catch (_) {}

    final camChanged = cam != activeCameraApp;
    final micChanged = mic != activeMicApp;
    final locChanged = loc != activeLocationApp;

    activeCameraApp = cam;
    activeMicApp = mic;
    activeLocationApp = loc;

    // Collect newly activated devices so a video call (Camera + Mic together)
    // fires ONE combined popup instead of overwriting each other!
    final newByApp = <String, List<String>>{};
    void record(String device, String? app, bool changed) {
      if (app == null || !changed) return;
      final exe = app.toLowerCase();
      final isAllowed = allowedApps.any((a) => exe.contains(a));
      final evt = PrivacyAlertEvent(device: device, appName: app, isAllowed: isAllowed);
      events.insert(0, evt);
      if (events.length > 50) events.removeLast();
      if (alertOnAllApps || !isAllowed) {
        newByApp.putIfAbsent(app, () => []).add(device);
      }
    }

    record('Camera', cam, camChanged);
    record('Microphone', mic, micChanged);
    record('Location', loc, locChanged);

    final now = DateTime.now();
    _lastAlertByKey.removeWhere((_, ts) => now.difference(ts) > const Duration(minutes: 5));

    for (final entry in newByApp.entries) {
      final appName = entry.key;
      final devicesToAlert = entry.value.where((d) {
        final key = '${d.toLowerCase()}_${appName.toLowerCase()}';
        final last = _lastAlertByKey[key];
        return last == null || now.difference(last) >= const Duration(seconds: 30);
      }).toList();
      if (devicesToAlert.isEmpty) continue;

      for (final d in devicesToAlert) {
        _lastAlertByKey['${d.toLowerCase()}_${appName.toLowerCase()}'] = now;
      }
      final devicesLabel = devicesToAlert.join(' & ');
      showNativePrivacyNotification(devicesLabel, appName);
      for (final d in devicesToAlert) {
        _postLogToBackend(d, appName);
      }
    }

    if (camChanged || micChanged || locChanged) {
      notifyListeners();
    }
  }

  Future<void> _postLogToBackend(String device, String appName) async {
    try {
      await http
          .post(
            Uri.parse('${ApiService.defaultLocalPrivacyUrl}/privacy/logs'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'device': device,
              'app_name': appName,
              'is_allowed': allowedApps.any((a) => appName.toLowerCase().contains(a)),
              'started_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  String? _findActiveApp(String device) => findActiveMediaApp(device);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
