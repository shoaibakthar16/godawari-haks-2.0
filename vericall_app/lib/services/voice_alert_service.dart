import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

class VoiceAlertService {
  final FlutterTts _tts = FlutterTts();
  bool enabled = true;
  final Map<String, DateTime> _lastSpokenByKey = {};

  Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.5);
    await _tts.setVolume(1.0);
  }

  Future<void> speak(String message, {String key = 'default', bool force = false}) async {
    if (!enabled && !force) return;
    final now = DateTime.now();
    final last = _lastSpokenByKey[key];
    if (!force && last != null && now.difference(last) < const Duration(seconds: 8)) {
      return;
    }
    _lastSpokenByKey[key] = now;
    try {
      await _tts.stop();
      await _tts.speak(message);
    } catch (_) {
      // Ignore TTS errors on headless/unsupported hosts
    }
  }

  Future<void> speakDeviceAlert(String device, String appName) {
    return speak(
      'Warning: $device is being accessed in the background by $appName.',
      key: '${device}_$appName',
    );
  }

  Future<void> testAlert() {
    return speak(
      'DeepShield voice alert test. Background microphone, camera, and location guard is active.',
      key: 'test',
      force: true,
    );
  }
}
