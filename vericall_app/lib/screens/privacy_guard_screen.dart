import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../services/api_service.dart';
import '../services/privacy_monitor_service.dart';

class PrivacyGuardScreen extends StatefulWidget {
  final ApiService api;

  const PrivacyGuardScreen({super.key, required this.api});

  @override
  State<PrivacyGuardScreen> createState() => _PrivacyGuardScreenState();
}

class _PrivacyGuardScreenState extends State<PrivacyGuardScreen> {
  final _controller = TextEditingController();
  bool _loadingLogs = false;
  List<Map<String, dynamic>> _liveActive = [];
  List<Map<String, dynamic>> _summary = [];
  List<Map<String, dynamic>> _windowsHistory = [];

  @override
  void initState() {
    super.initState();
    _refreshBackendLogs();
  }

  Future<void> _refreshBackendLogs() async {
    setState(() => _loadingLogs = true);
    final data = await widget.api.fetchPrivacyLogs();
    if (!mounted) return;
    setState(() {
      _liveActive = List<Map<String, dynamic>>.from(data['active'] ?? const []);
      _summary = List<Map<String, dynamic>>.from(data['summary'] ?? const []);
      _windowsHistory = List<Map<String, dynamic>>.from(data['windows_history'] ?? const []);
      _loadingLogs = false;
    });
  }

  String _formatDuration(dynamic seconds) {
    final s = (seconds as num?)?.toDouble() ?? 0.0;
    if (s < 60) return '${s.toStringAsFixed(0)}s';
    final mins = (s ~/ 60);
    final rem = (s % 60).round();
    return '${mins}m ${rem}s';
  }

  String _formatTime(dynamic iso) {
    if (iso == null) return '-';
    final parsed = DateTime.tryParse(iso.toString())?.toLocal();
    if (parsed == null) return iso.toString();
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} $hh:$mm';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final monitor = context.watch<PrivacyMonitorService>();

    final activeCam = _liveActive
        .where((e) => e['device'] == 'Camera')
        .map((e) => e['app_name'].toString())
        .toList();
    final activeMic = _liveActive
        .where((e) => e['device'] == 'Microphone')
        .map((e) => e['app_name'].toString())
        .toList();

    final activeLoc = _liveActive
        .where((e) => e['device'] == 'Location')
        .map((e) => e['app_name'].toString())
        .toList();

    final camLabel = monitor.activeCameraApp ?? (activeCam.isNotEmpty ? activeCam.join(', ') : null);
    final micLabel = monitor.activeMicApp ?? (activeMic.isNotEmpty ? activeMic.join(', ') : null);
    final locLabel = monitor.activeLocationApp ?? (activeLoc.isNotEmpty ? activeLoc.join(', ') : null);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: _StatusTile(
                title: 'Camera (Live)',
                activeApp: camLabel,
                icon: LucideIcons.video,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _StatusTile(
                title: 'Microphone (Live)',
                activeApp: micLabel,
                icon: LucideIcons.mic,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _StatusTile(
                title: 'Location (Live)',
                activeApp: locLabel,
                icon: LucideIcons.mapPin,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _CardSection(
          title: 'Spoken Voice Alert & Strict Mode',
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Speaks a warning when an app accesses your camera, microphone, or location.',
                      style: TextStyle(color: Color(0xFF4C658F), fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => monitor.triggerTestPopup(),
                    icon: const Icon(LucideIcons.bellRing, size: 15),
                    label: const Text('Test Popup & Voice'),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    value: monitor.voiceAlert.enabled,
                    onChanged: (val) => setState(() => monitor.voiceAlert.enabled = val),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Alert on all apps (including Chrome/Edge websites & allowlisted apps)',
                      style: TextStyle(color: Color(0xFF334E7B), fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Switch(
                    value: monitor.alertOnAllApps,
                    onChanged: (val) => setState(() => monitor.alertOnAllApps = val),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _CardSection(
          title: 'Allowed Apps (Allowlist)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        hintText: 'Add executable (e.g. obs64.exe, zoom.exe)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (val) {
                        monitor.addAllowedApp(val);
                        _controller.clear();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: () {
                      monitor.addAllowedApp(_controller.text);
                      _controller.clear();
                    },
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: monitor.allowedApps
                    .map(
                      (app) => Chip(
                        label: Text(app),
                        deleteIcon: const Icon(Icons.close, size: 16),
                        onDeleted: () => monitor.removeAllowedApp(app),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _CardSection(
          title: 'Windows Camera & Mic Access History',
          trailing: IconButton(
            onPressed: _loadingLogs ? null : _refreshBackendLogs,
            icon: _loadingLogs
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.refreshCw, size: 17),
            tooltip: 'Refresh from backend',
          ),
          child: _windowsHistory.isEmpty && _summary.isEmpty
              ? const Text(
                  'No previous Camera/Mic history returned yet. Make sure the Windows backend is running.',
                  style: TextStyle(color: Color(0xFF64748B)),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_summary.isNotEmpty) ...[
                      const Text(
                        'App Access Summary (Count & Total Time)',
                        style: TextStyle(fontSize: 12, color: Color(0xFF334E7B), fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      ..._summary.take(8).map((s) {
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            s['device'] == 'Camera' ? Icons.videocam : Icons.mic,
                            color: const Color(0xFF06D6A0),
                          ),
                          title: Text('${s['app_name']} (${s['device']})'),
                          subtitle: Text(
                            'Accessed ${s['access_count']}× • Total ${_formatDuration(s['total_duration_seconds'])}',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF4C658F)),
                          ),
                        );
                      }),
                      const Divider(height: 20),
                    ],
                    ..._windowsHistory.take(15).map((item) {
                      final isActive = item['is_active'] == true;
                      final color = isActive ? const Color(0xFFFFB703) : const Color(0xFF06D6A0);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          item['device'] == 'Camera' ? Icons.videocam : Icons.mic,
                          color: color,
                        ),
                        title: Text(
                          '${item['app_name']} • ${item['device']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          isActive
                              ? 'LIVE NOW • Started ${_formatTime(item['started_at'])}'
                              : 'Last used ${_formatTime(item['started_at'])} • Duration ${_formatDuration(item['duration_seconds'])}',
                          style: TextStyle(color: isActive ? color : const Color(0xFF4C658F), fontSize: 12),
                        ),
                      );
                    }),
                  ],
                ),
        ),
      ],
    );
  }
}

class _StatusTile extends StatelessWidget {
  final String title;
  final String? activeApp;
  final IconData icon;

  const _StatusTile({
    required this.title,
    required this.activeApp,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final active = activeApp != null;
    final color = active ? const Color(0xFFFFB703) : const Color(0xFF06D6A0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD5E4F7)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  active ? 'Active: $activeApp' : 'Idle',
                  style: TextStyle(color: color, fontSize: 12.5),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CardSection extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;

  const _CardSection({
    required this.title,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD5E4F7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
