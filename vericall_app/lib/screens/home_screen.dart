import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../models/analysis_result.dart';
import '../services/api_service.dart';
import '../services/privacy_monitor_service.dart';
import '../widgets/file_drop_zone.dart';
import '../widgets/risk_gauge.dart';
import '../widgets/vericall_background.dart';
import 'access_logs_screen.dart';
import 'privacy_guard_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ApiService _api = ApiService();
  int _navIndex = 0; // 0=Dashboard, 1=Detector, 2=Privacy Guard, 3=Access Logs, 4=History, 5=Settings, 6=About
  int _analysisTab = 0; // 0=Voice Analysis, 1=Face Analysis
  bool _backendOnline = false;
  bool _loading = false;
  Timer? _progressTimer;
  int _elapsedSeconds = 0;
  double _scanProgress = 0.0;
  String _scanStage = '';
  String? _error;
  AnalysisResult? _current;
  final List<AnalysisResult> _history = [];

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    await _api.loadSavedBaseUrl();
    await _checkBackend();
    if (_backendOnline) {
      final saved = await _api.fetchHistory();
      if (mounted && saved.isNotEmpty) {
        setState(() {
          _history
            ..clear()
            ..addAll(saved);
        });
      }
    }
  }

  Future<void> _checkBackend() async {
    final ok = await _api.checkHealth();
    if (mounted) setState(() => _backendOnline = ok);
  }

  Future<void> _showServerUrlDialog() async {
    final controller = TextEditingController(text: _api.baseUrl);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFD5E3F5)),
        ),
        title: const Text(
          'AI Backend Server URL',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0E2346)),
        ),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Color(0xFF0E2346)),
          decoration: const InputDecoration(
            hintText: 'https://...modal.run or http://127.0.0.1:8000',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated != null && updated.isNotEmpty) {
      await _api.saveBaseUrl(updated);
      await _loadInitialData();
    }
  }

  void _showSecurityTipsDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFD5E3F5)),
        ),
        title: const Row(
          children: [
            Icon(LucideIcons.shieldCheck, color: Color(0xFF00B87C), size: 20),
            SizedBox(width: 10),
            Text(
              'Security Tips',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0E2346)),
            ),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('• Never share OTP, PIN, or CVV over a phone or video call.', style: TextStyle(height: 1.5, color: Color(0xFF2B4268))),
            Text('• Ask callers claiming urgency to verify via a known second channel.', style: TextStyle(height: 1.5, color: Color(0xFF2B4268))),
            Text('• Watch for unnatural blinking, lip-sync lag, or robotic silence.', style: TextStyle(height: 1.5, color: Color(0xFF2B4268))),
            Text('• Review Privacy Guard regularly for background mic/camera apps.', style: TextStyle(height: 1.5, color: Color(0xFF2B4268))),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it')),
        ],
      ),
    );
  }

  Future<void> _downloadReport() async {
    final r = _current;
    if (r == null) return;
    final payload = const JsonEncoder.withIndent('  ').convert({
      'filename': r.filename,
      'verdict': r.verdict,
      'risk_score': r.riskScore,
      'risk_level': r.riskLevel,
      'confidence_percent': r.confidencePercent,
      'voice_verdict': r.voiceVerdict,
      'voice_fake_probability': r.voiceFakeProbability,
      'face_verdict': r.faceVerdict,
      'face_fake_probability': r.faceFakeProbability,
      'scam_probability': r.scamProbability,
      'reasons': r.reasons,
      'transcript': r.transcript,
      'timestamp': r.timestamp.toIso8601String(),
    });
    await Clipboard.setData(ClipboardData(text: payload));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Analysis report JSON copied to clipboard.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  bool _isVideoFilename(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.mpeg') ||
        lower.endsWith('.mpg');
  }

  bool _isImageFilename(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp');
  }

  void _startProgressTimer(bool isVideo, String filename) {
    _progressTimer?.cancel();
    _elapsedSeconds = 0;
    _scanProgress = 0.08;
    _scanStage = 'Uploading $filename...';
    _progressTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_loading) return;
      setState(() {
        _elapsedSeconds++;
        final target = isVideo ? 35.0 : 18.0;
        _scanProgress = (_elapsedSeconds / target).clamp(0.08, 0.94);
        if (_elapsedSeconds < 2) {
          _scanStage = 'Uploading $filename...';
        } else if (_elapsedSeconds < 6) {
          _scanStage = isVideo
              ? 'Extracting face frames & audio track...'
              : 'Preprocessing 16 kHz audio stream...';
        } else if (_elapsedSeconds < 14) {
          _scanStage = isVideo
              ? 'Running 3-model ViT Face Ensemble...'
              : 'Running 3-model Voice Deepfake Ensemble...';
        } else {
          _scanStage = 'Running Whisper transcription & risk fusion...';
        }
      });
    });
  }

  void _stopProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  @override
  void dispose() {
    _stopProgressTimer();
    super.dispose();
  }

  Future<void> _analyzeBytes({
    required String filename,
    required Uint8List bytes,
    required bool isVideo,
    bool isImage = false,
  }) async {
    setState(() {
      _error = null;
      _loading = true;
    });
    _startProgressTimer(isVideo || isImage, filename);
    try {
      final result = await _api.analyzeFile(
        filename: filename,
        bytes: bytes,
        isVideo: isVideo,
        isImage: isImage,
      );
      setState(() {
        _scanProgress = 1.0;
        _scanStage = 'Complete';
        _current = result;
        _history.insert(0, result);
        _backendOnline = true;
        _analysisTab = (isVideo || isImage) ? 1 : 0;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      _stopProgressTimer();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickAndAnalyze({bool? isVideo, bool isImage = false}) async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: isImage
            ? ['jpg', 'jpeg', 'png', 'webp']
            : isVideo == true
                ? ['mp4', 'mov', 'mkv', 'avi', 'webm', 'mpeg', 'mpg']
                : isVideo == false
                    ? ['wav', 'mp3', 'm4a', 'ogg', 'flac', 'mpeg', 'mpg']
                    : ['wav', 'mp3', 'm4a', 'ogg', 'flac', 'mp4', 'mov', 'mkv', 'avi', 'webm', 'mpeg', 'mpg', 'jpg', 'jpeg', 'png', 'webp'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final file = res.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        setState(() => _error = 'Could not read file bytes.');
        return;
      }
      final imgFlag = isImage || _isImageFilename(file.name);
      await _analyzeBytes(
        filename: file.name,
        bytes: bytes,
        isVideo: !imgFlag && (isVideo ?? _isVideoFilename(file.name)),
        isImage: imgFlag,
      );
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  String _formatTimestamp(DateTime dt) {
    final l = dt.toLocal();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hour12 = l.hour % 12 == 0 ? 12 : l.hour % 12;
    final ampm = l.hour >= 12 ? 'PM' : 'AM';
    final min = l.minute.toString().padLeft(2, '0');
    return '${months[l.month - 1]} ${l.day}, ${l.year} • $hour12:$min $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final monitor = context.watch<PrivacyMonitorService>();

    return Scaffold(
      body: VeriCallBackground(
        child: Row(
          children: [
            _buildSidebar(),
            Expanded(
              child: Column(
                children: [
                  _buildTopBar(),
                  Expanded(
                    child: _buildCurrentView(monitor),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentView(PrivacyMonitorService monitor) {
    switch (_navIndex) {
      case 2:
        return PrivacyGuardScreen(api: _api);
      case 3:
        return AccessLogsScreen(api: _api);
      case 4:
        return _buildHistoryTab();
      case 5:
        return _buildSettingsTab(monitor);
      case 6:
        return _buildAboutTab();
      default:
        return _buildDashboardView();
    }
  }

  Widget _buildSidebar() {
    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        border: const Border(right: BorderSide(color: Color(0xFFD5E4F7))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 22, 16, 22),
            child: Row(
              children: [
                Image.asset(
                  'assets/images/deepshield_logo_light.png',
                  width: 56,
                  height: 56,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
                const SizedBox(width: 11),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DeepShield',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                      ),
                      Text(
                        'Guard Your Voice & Face',
                        style: TextStyle(fontSize: 10, color: Color(0xFF4C658F)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _NavItem(
            icon: LucideIcons.house,
            label: 'Dashboard',
            selected: _navIndex == 0,
            onTap: () => setState(() => _navIndex = 0),
          ),
          _NavItem(
            icon: LucideIcons.scanFace,
            label: 'Deepfake Detector',
            selected: _navIndex == 1,
            onTap: () => setState(() => _navIndex = 1),
          ),
          _NavItem(
            icon: LucideIcons.shield,
            label: 'Privacy Guard',
            selected: _navIndex == 2,
            onTap: () => setState(() => _navIndex = 2),
          ),
          _NavItem(
            icon: LucideIcons.listChecks,
            label: 'Access Logs',
            selected: _navIndex == 3,
            onTap: () => setState(() => _navIndex = 3),
          ),
          _NavItem(
            icon: LucideIcons.history,
            label: 'Scan History',
            badge: _history.isEmpty ? null : '${_history.length}',
            selected: _navIndex == 4,
            onTap: () => setState(() => _navIndex = 4),
          ),
          _NavItem(
            icon: LucideIcons.settings,
            label: 'Settings',
            selected: _navIndex == 5,
            onTap: () => setState(() => _navIndex = 5),
          ),
          _NavItem(
            icon: LucideIcons.info,
            label: 'About',
            selected: _navIndex == 6,
            onTap: () => setState(() => _navIndex = 6),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: InkWell(
              onTap: _showServerUrlDialog,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _backendOnline ? const Color(0xFFB5E9D6) : const Color(0xFFF5B8C4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.shieldCheck,
                      size: 22,
                      color: _backendOnline ? const Color(0xFF00E096) : const Color(0xFFFF4D6A),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _backendOnline ? 'AI Backend Online' : 'Backend Offline',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            _backendOnline ? 'Status: Online' : 'Status: Offline',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: _backendOnline ? const Color(0xFF00B87C) : const Color(0xFFEF4444),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Text('DeepShield v1.0.0', style: TextStyle(fontSize: 10.5, color: Color(0xFF6B86B4))),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF1D8CF8), Color(0xFF0A52CE)]),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(LucideIcons.audioWaveform, color: Colors.white, size: 21),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Deepfake & Scam Detector',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4),
                ),
                Text(
                  'Detect AI-generated content and protect yourself from scams',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF4C658F)),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: _backendOnline ? const Color(0xFFE7F9F2) : const Color(0xFFFDECEF),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _backendOnline ? const Color(0xFF9EE4C8) : const Color(0xFFF5B8C4),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _backendOnline ? const Color(0xFF00E096) : const Color(0xFFFF4D6A),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _backendOnline ? 'System Secure' : 'Backend Offline',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _backendOnline ? const Color(0xFF00E096) : const Color(0xFFFF8FA3),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            onPressed: _loadInitialData,
            icon: const Icon(LucideIcons.refreshCw, size: 17, color: Color(0xFF93B4E8)),
            tooltip: 'Sync Backend',
          ),
          const SizedBox(width: 6),
          const CircleAvatar(
            radius: 17,
            backgroundColor: Color(0xFF1F3864),
            child: Text('S', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardView() {
    final result = _current;
    final voicePct = ((result?.voiceFakeProbability ?? 0.0) * 100);
    final facePct = ((result?.faceFakeProbability ?? 0.0) * 100);
    final scamPct = ((result?.scamProbability ?? 0.0) * 100);
    final deepfakeDisplayPct = _analysisTab == 1 && result?.faceFakeProbability != null ? facePct : voicePct;

    final isCurrentImage = result != null && _isImageFilename(result.filename ?? '');
    return ListView(
      padding: const EdgeInsets.fromLTRB(26, 4, 26, 24),
      children: [
        // Row 1: Dashed Upload Box + Stacked Primary Buttons
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 7,
              child: FileDropZone(
                loading: _loading,
                onTapBrowse: () => _pickAndAnalyze(),
                onFileDropped: (name, bytes) {
                  final imgFlag = _isImageFilename(name);
                  _analyzeBytes(
                    filename: name,
                    bytes: bytes,
                    isVideo: !imgFlag && _isVideoFilename(name),
                    isImage: imgFlag,
                  );
                },
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 3,
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF2B95FF), Color(0xFF0A60F0)],
                        ),
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF1D8CF8).withValues(alpha: 0.35),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ElevatedButton.icon(
                        onPressed: _loading ? null : () => _pickAndAnalyze(isVideo: false),
                        icon: const Icon(LucideIcons.search, size: 17),
                        label: const Text('Analyze Audio Call', style: TextStyle(fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _loading ? null : () => _pickAndAnalyze(isVideo: true),
                      icon: const Icon(LucideIcons.video, size: 17),
                      label: const Text('Analyze Video Call', style: TextStyle(fontWeight: FontWeight.w600)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F1D3A),
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFFD0E0F7)),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _loading ? null : () => _pickAndAnalyze(isImage: true),
                      icon: const Icon(LucideIcons.image, size: 17),
                      label: const Text('Analyze Image', style: TextStyle(fontWeight: FontWeight.w600)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F1D3A),
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFFD0E0F7)),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        if (_loading) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD0E0F7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2B95FF)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _scanStage,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF0F1D3A)),
                      ),
                    ),
                    Text(
                      '${(_scanProgress * 100).round()}%  •  ${_elapsedSeconds}s elapsed',
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF4C658F)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: _scanProgress,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE4ECF7),
                    color: const Color(0xFF1574F6),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF3B1220).withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFF4D6A)),
            ),
            child: Text(_error!, style: const TextStyle(color: Color(0xFFFFB4C2), fontSize: 12.5)),
          ),
        ],

        const SizedBox(height: 18),

        if (result != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD5E4F7)),
            ),
            child: Row(
              children: [
                Icon(
                  _isVideoFilename(result.filename ?? '') ? LucideIcons.fileVideo : LucideIcons.fileAudio,
                  size: 16,
                  color: const Color(0xFF1574F6),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Scanned File: ',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF4C658F)),
                ),
                Expanded(
                  child: Text(
                    result.filename ?? 'Media Clip',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F1D3A)),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _current = null),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF4C658F),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Clear', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Row 2: 3 SEPARATE white cards with equal height via IntrinsicHeight
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            // Card 1: Gauge + caption
            Container(
              width: 248,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: Colors.white.withValues(alpha: 0.94),
                border: Border.all(color: const Color(0xFFD5E4F7)),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1E4E9C).withValues(alpha: 0.07),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  RiskGauge(
                    score: result?.riskScore ?? 0,
                    level: result?.riskLevel ?? 'LOW',
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        result?.verdict == 'FAKE' ? LucideIcons.triangleAlert : LucideIcons.circleCheck,
                        size: 14,
                        color: result?.verdict == 'FAKE'
                            ? const Color(0xFFEF4444)
                            : result?.verdict == 'SUSPICIOUS'
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF00B87C),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        result == null
                            ? 'Ready to scan calls'
                            : result.verdict == 'FAKE'
                                ? 'Deepfake detected'
                                : result.verdict == 'SUSPICIOUS'
                                    ? 'Review recommended'
                                    : 'This call appears safe',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF334E7B), fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),

            // Card 2: Voice/Face toggle tabs + bars
            Expanded(
              flex: 5,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.white.withValues(alpha: 0.94),
                  border: Border.all(color: const Color(0xFFD5E4F7)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E4E9C).withValues(alpha: 0.07),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF4FC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFD5E4F7)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _ToggleSegment(
                              icon: LucideIcons.audioWaveform,
                              label: 'Voice Analysis',
                              active: _analysisTab == 0,
                              onTap: () => setState(() => _analysisTab = 0),
                            ),
                          ),
                          Expanded(
                            child: _ToggleSegment(
                              icon: isCurrentImage ? LucideIcons.image : LucideIcons.scanFace,
                              label: isCurrentImage ? 'Image Analysis' : 'Face Analysis',
                              active: _analysisTab == 1,
                              onTap: () => setState(() => _analysisTab = 1),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (_analysisTab == 0) ...[
                      _SignalRow(
                        title: result == null ? 'No audio analyzed yet' : 'Voice Deepfake: ${result.voiceVerdict}',
                        subtitle: result == null
                            ? 'Upload or drop an audio/video file to analyze voice'
                            : result.voiceVerdict == 'UNAVAILABLE'
                                ? 'No audio track detected (or track was silent / unreadable)'
                                : 'Confidence: ${(100 - voicePct).clamp(0, 100).toStringAsFixed(1)}% real / ${voicePct.toStringAsFixed(1)}% fake',
                        value: result?.voiceFakeProbability ?? 0.0,
                        isGood: result != null && result.voiceVerdict == 'REAL',
                        isWarn: result == null || result.voiceVerdict == 'SUSPICIOUS' || result.voiceVerdict == 'UNAVAILABLE',
                      ),
                      const SizedBox(height: 16),
                      _SignalRow(
                        title: result == null
                            ? 'Scam Intent: —'
                            : 'Scam Intent: ${scamPct >= 70 ? "HIGH" : scamPct >= 35 ? "MEDIUM" : "LOW"}',
                        subtitle: result == null ? 'Waiting for transcript' : 'Confidence: ${scamPct.toStringAsFixed(1)}%',
                        value: result?.scamProbability ?? 0.0,
                        isGood: result != null && scamPct < 35,
                        isWarn: result == null || (scamPct >= 35 && scamPct < 70),
                      ),
                      if (result != null &&
                          result.voiceVerdict != 'UNAVAILABLE' &&
                          (result.voiceModelScores.isNotEmpty ||
                              (result.faceModelScores.isEmpty && result.modelScores.isNotEmpty))) ...[
                        const SizedBox(height: 12),
                        Text(
                          result.voiceAgreement.isNotEmpty
                              ? result.voiceAgreement
                              : (result.agreement.isNotEmpty ? result.agreement : 'Voice Per-Model Scores'),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4C658F)),
                        ),
                        const SizedBox(height: 4),
                        ...(result.voiceModelScores.isNotEmpty
                                ? result.voiceModelScores
                                : result.modelScores)
                            .entries
                            .map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    e.key.split('/').last,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF4C658F)),
                                  ),
                                ),
                                Text(
                                  '${(e.value * 100).round()}% fake',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: e.value >= 0.65
                                        ? const Color(0xFFEF4444)
                                        : e.value >= 0.35
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFF00B87C),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ] else ...[
                      _SignalRow(
                        title: result == null
                            ? 'No face/image analyzed yet'
                            : isCurrentImage
                                ? 'AI Image Check: ${result.faceVerdict}'
                                : 'Face Deepfake: ${result.faceVerdict}',
                        subtitle: result == null
                            ? 'Upload or drop a video or image file to analyze authenticity'
                            : result.faceFakeProbability != null
                                ? 'Confidence: ${facePct.toStringAsFixed(1)}% fake probability'
                                : 'No face score available for this audio-only file',
                        value: result?.faceFakeProbability ?? 0.0,
                        isGood: result != null && result.faceVerdict == 'REAL',
                        isWarn: result == null || result.faceVerdict == 'SUSPICIOUS' || result.faceVerdict == 'UNAVAILABLE',
                      ),
                      const SizedBox(height: 16),
                      if (isCurrentImage)
                        _SignalRow(
                          title: result.exifFlags.isNotEmpty
                              ? 'AI Metadata: FLAGGED'
                              : 'ELA Tampering: ${((result.elaScore ?? 0) * 100).round()}%',
                          subtitle: result.exifFlags.isNotEmpty
                              ? result.exifFlags.join(' • ')
                              : (result.width != null && result.height != null)
                                  ? 'Image size: ${result.width}×${result.height} • No AI generator tags found'
                                  : 'No AI generator EXIF tags found',
                          value: result.exifFlags.isNotEmpty ? 0.90 : (result.elaScore ?? 0.0),
                          isGood: result.exifFlags.isEmpty && (result.elaScore ?? 0.0) < 0.35,
                          isWarn: result.exifFlags.isEmpty && (result.elaScore ?? 0.0) >= 0.35,
                        )
                      else
                        _SignalRow(
                          title: result == null ? 'Voice Track: —' : 'Voice Track: ${result.voiceVerdict}',
                          subtitle: result == null
                              ? 'Waiting for audio track'
                              : 'Independent voice score: ${voicePct.toStringAsFixed(1)}%',
                          value: result?.voiceFakeProbability ?? 0.0,
                          isGood: result != null && result.voiceVerdict == 'REAL',
                          isWarn: result == null || result.voiceVerdict == 'SUSPICIOUS',
                        ),
                      if (result != null &&
                          (result.faceModelScores.isNotEmpty || result.modelScores.isNotEmpty)) ...[
                        const SizedBox(height: 12),
                        Text(
                          result.faceAgreement.isNotEmpty
                              ? result.faceAgreement
                              : (result.agreement.isNotEmpty ? result.agreement : 'Face / Image Per-Model Scores'),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4C658F)),
                        ),
                        const SizedBox(height: 4),
                        ...(result.faceModelScores.isNotEmpty
                                ? result.faceModelScores
                                : result.modelScores)
                            .entries
                            .map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    e.key.split('/').last,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF4C658F)),
                                  ),
                                ),
                                Text(
                                  '${(e.value * 100).round()}% fake',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: e.value >= 0.65
                                        ? const Color(0xFFEF4444)
                                        : e.value >= 0.35
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFF00B87C),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Card 3: Analysis Details
            Expanded(
              flex: 3,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFD5E4F7)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E4E9C).withValues(alpha: 0.07),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(LucideIcons.chartColumn, size: 15, color: Color(0xFF00B87C)),
                        SizedBox(width: 8),
                        Text('Analysis Details', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFF0F1D3A))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _DetailLine(
                      isCurrentImage ? 'Resolution' : 'Audio Quality',
                      result == null
                          ? '-'
                          : isCurrentImage
                              ? (result.width != null && result.height != null
                                  ? '${result.width}×${result.height}'
                                  : 'Image')
                              : 'Excellent',
                      const Color(0xFF00B87C),
                    ),
                    _DetailLine(
                      isCurrentImage ? 'AI Image Prob.' : 'Deepfake Prob.',
                      result == null ? '-' : '${deepfakeDisplayPct.toStringAsFixed(1)}%',
                      deepfakeDisplayPct >= 70 ? const Color(0xFFEF4444) : const Color(0xFF0F1D3A),
                    ),
                    _DetailLine(
                      isCurrentImage ? 'EXIF / AI Tags' : 'Scam Indicators',
                      result == null
                          ? '-'
                          : isCurrentImage
                              ? (result.exifFlags.isEmpty ? 'None Found' : '${result.exifFlags.length} Flagged')
                              : (result.matchedPhrases.isEmpty ? 'None Detected' : '${result.matchedPhrases.length} Found'),
                      result == null
                          ? const Color(0xFF4C658F)
                          : (isCurrentImage ? result.exifFlags.isEmpty : result.matchedPhrases.isEmpty)
                              ? const Color(0xFF00B87C)
                              : const Color(0xFFF59E0B),
                    ),
                    _DetailLine(
                      'Scan Time',
                      result == null ? '-' : _formatTimestamp(result.timestamp),
                      const Color(0xFF334E7B),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: result == null ? null : _downloadReport,
                        icon: const Icon(LucideIcons.download, size: 14),
                        label: const Text('Download Report', style: TextStyle(fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F1D3A),
                          side: const BorderSide(color: Color(0xFFD0E0F7)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          ),
        ),

        const SizedBox(height: 18),

        // Row 3: Bottom 4 Quick-Action Cards
        Row(
          children: [
            Expanded(
              child: _QuickCard(
                icon: LucideIcons.lock,
                title: 'Privacy Guard',
                subtitle: 'Check permissions &\nprotect your data',
                onTap: () => setState(() => _navIndex = 2),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _QuickCard(
                icon: LucideIcons.history,
                title: 'Scan History',
                subtitle: 'View past scans\nand reports',
                onTap: () => setState(() => _navIndex = 4),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _QuickCard(
                icon: LucideIcons.shieldAlert,
                title: 'Security Tips',
                subtitle: 'Stay safe from\nscams & deepfakes',
                onTap: _showSecurityTipsDialog,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                height: 92,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xFF36A9FF), Color(0xFF1565E8)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1565E8).withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: const Row(
                  children: [
                    Icon(LucideIcons.shieldCheck, color: Colors.white, size: 30),
                    SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Your Safety\nOur Priority',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.2, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHistoryTab() {
    if (_history.isEmpty) {
      return const Center(
        child: Text('No scan history yet.', style: TextStyle(color: Color(0xFF93B4E8))),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(26),
      itemCount: _history.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        final h = _history[i];
        return InkWell(
          onTap: () => setState(() {
            _current = h;
            _navIndex = 0;
          }),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD5E4F7)),
            ),
            child: Row(
              children: [
                Icon(
                  _isVideoFilename(h.filename ?? '') ? LucideIcons.video : LucideIcons.audioWaveform,
                  color: const Color(0xFF2B95FF),
                  size: 20,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(h.filename ?? 'Media Clip', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        'Voice: ${h.voiceVerdict} • Face: ${h.faceVerdict} • ${_formatTimestamp(h.timestamp)}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF93B4E8)),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${h.verdict} • ${h.riskScore}%',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: h.verdict == 'FAKE'
                        ? const Color(0xFFFF4D6A)
                        : h.verdict == 'SUSPICIOUS'
                            ? const Color(0xFFFFB020)
                            : const Color(0xFF00E096),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSettingsTab(PrivacyMonitorService monitor) {
    return ListView(
      padding: const EdgeInsets.all(26),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFD5E4F7)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Backend Engine', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Current URL: ${_api.baseUrl}', style: const TextStyle(color: Color(0xFF93B4E8))),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _showServerUrlDialog,
                icon: const Icon(LucideIcons.server, size: 15),
                label: const Text('Change Backend / GPU Server URL'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFD5E4F7)),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Spoken TTS Privacy Alerts', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text('Announce when an unapproved app uses camera or microphone.', style: TextStyle(color: Color(0xFF93B4E8), fontSize: 12.5)),
                  ],
                ),
              ),
              Switch(
                value: monitor.voiceAlert.enabled,
                onChanged: (v) => setState(() => monitor.voiceAlert.enabled = v),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAboutTab() {
    return ListView(
      padding: const EdgeInsets.all(26),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFD5E4F7)),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('DeepShield Desktop Guard v1.0.0', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              SizedBox(height: 8),
              Text(
                'Real-time Deepfake Voice, AI Face, Scam Call Detector & Background Camera/Microphone Privacy Guard.',
                style: TextStyle(color: Color(0xFFB5CCE9), height: 1.5),
              ),
              SizedBox(height: 14),
              Text('• Voice Ensemble: MelodyMachine V2, mo-thecreator, Hemgg', style: TextStyle(color: Color(0xFF93B4E8))),
              Text('• Face Ensemble: prithivMLmods v2, dima806, Wvolf ViT', style: TextStyle(color: Color(0xFF93B4E8))),
              Text('• Speech-to-Text: faster-whisper (large-v3-turbo CUDA / base CPU)', style: TextStyle(color: Color(0xFF93B4E8))),
              Text('• Persistence: Local SQLite History + Windows Registry Monitor', style: TextStyle(color: Color(0xFF93B4E8))),
            ],
          ),
        ),
      ],
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    this.badge,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(colors: [Color(0xFF2B95FF), Color(0xFF0A5CE8)])
                : null,
            borderRadius: BorderRadius.circular(11),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: const Color(0xFF1D8CF8).withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: selected ? Colors.white : const Color(0xFF3A5A8C)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? Colors.white : const Color(0xFF1E3257),
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D8CF8),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(badge!, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToggleSegment extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ToggleSegment({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          gradient: active
              ? const LinearGradient(colors: [Color(0xFF2B95FF), Color(0xFF0A5CE8)])
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: active ? Colors.white : const Color(0xFF3A5A8C)),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? Colors.white : const Color(0xFF3A5A8C),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignalRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final double value;
  final bool isGood;
  final bool isWarn;

  const _SignalRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.isGood,
    required this.isWarn,
  });

  @override
  Widget build(BuildContext context) {
    final color = isGood
        ? const Color(0xFF00E096)
        : isWarn
            ? const Color(0xFFFFB020)
            : const Color(0xFFFF4D6A);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              isGood ? LucideIcons.circleCheck : LucideIcons.triangleAlert,
              color: color,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: color)),
                  Text(subtitle, style: const TextStyle(fontSize: 11.5, color: Color(0xFF4C658F))),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: value.clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: const Color(0xFFE4ECF7),
            color: color,
          ),
        ),
      ],
    );
  }
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _DetailLine(this.label, this.value, this.valueColor);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF4C658F))),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 92,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: Colors.white.withValues(alpha: 0.92),
          border: Border.all(color: const Color(0xFFD5E4F7)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E4E9C).withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFE8F2FF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: const Color(0xFF1574F6), size: 18),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F1D3A))),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 10.5, color: Color(0xFF4C658F), height: 1.25)),
                ],
              ),
            ),
            const Icon(LucideIcons.arrowRight, size: 15, color: Color(0xFF6482B0)),
          ],
        ),
      ),
    );
  }
}
