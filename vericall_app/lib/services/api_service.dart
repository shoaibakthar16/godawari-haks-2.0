import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/analysis_result.dart';

class ApiService {
  static const String _baseUrlKey = 'vericall_backend_url';
  static const String defaultBaseUrl =
      'https://shoaibakthar1632--vericall-api-fastapi-app.us-east.modal.run';
  static const String defaultLocalPrivacyUrl = 'http://127.0.0.1:8000';

  String baseUrl;
  String localPrivacyUrl;

  ApiService({
    this.baseUrl = defaultBaseUrl,
    this.localPrivacyUrl = defaultLocalPrivacyUrl,
  });

  Future<void> loadSavedBaseUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_baseUrlKey);
      if (saved != null && saved.trim().isNotEmpty) {
        baseUrl = saved.trim().replaceAll(RegExp(r'/+$'), '');
      }
    } catch (_) {}
  }

  Future<void> saveBaseUrl(String url) async {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (normalized.isEmpty) return;
    baseUrl = normalized;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_baseUrlKey, normalized);
    } catch (_) {}
  }

  Future<bool> checkHealth() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<List<AnalysisResult>> fetchHistory({int limit = 50}) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/history?limit=$limit'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final items = (data['items'] as List<dynamic>?) ?? const [];
      return items
          .map((e) => AnalysisResult.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, dynamic>> fetchPrivacyLogs({int limit = 100}) async {
    try {
      final res = await http
          .get(Uri.parse('$localPrivacyUrl/privacy/logs?limit=$limit'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) {
        return {'active': [], 'logs': [], 'summary': [], 'windows_history': []};
      }
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return {'active': [], 'logs': [], 'summary': [], 'windows_history': []};
    }
  }

  Future<AnalysisResult> analyzeFile({
    required String filename,
    required Uint8List bytes,
    bool isVideo = false,
    bool isImage = false,
  }) async {
    final endpoint = isImage
        ? '/analyze-image'
        : isVideo
            ? '/analyze-video'
            : '/analyze';
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl$endpoint'))
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));

    final streamed = await request.send().timeout(const Duration(minutes: 10));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200) {
      throw Exception('Server error ${streamed.statusCode}: $body');
    }
    return AnalysisResult.fromJson(jsonDecode(body) as Map<String, dynamic>);
  }
}
