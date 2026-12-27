import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../services/api_service.dart';

class AccessLogsScreen extends StatefulWidget {
  final ApiService api;

  const AccessLogsScreen({super.key, required this.api});

  @override
  State<AccessLogsScreen> createState() => _AccessLogsScreenState();
}

class _AccessLogsScreenState extends State<AccessLogsScreen> {
  String _filter = 'All'; // All | Camera | Microphone | Location
  bool _loading = false;
  List<Map<String, dynamic>> _active = [];
  List<Map<String, dynamic>> _history = [];
  Timer? _autoRefresh;

  @override
  void initState() {
    super.initState();
    _refresh();
    _autoRefresh = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final data = await widget.api.fetchPrivacyLogs(limit: 150);
    if (!mounted) return;
    final winLogs = List<Map<String, dynamic>>.from(data['windows_history'] ?? const []);
    final dbLogs = List<Map<String, dynamic>>.from(data['logs'] ?? const []);
    final merged = [...dbLogs, ...winLogs];
    merged.sort((a, b) => (b['started_at'] ?? '').toString().compareTo((a['started_at'] ?? '').toString()));
    setState(() {
      _active = List<Map<String, dynamic>>.from(data['active'] ?? const []);
      _history = merged;
      _loading = false;
    });
  }

  String _formatDuration(dynamic seconds) {
    final s = (seconds as num?)?.toDouble() ?? 0.0;
    if (s <= 0) return '—';
    if (s < 60) return '${s.toStringAsFixed(0)}s';
    final mins = s ~/ 60;
    final rem = (s % 60).round();
    return '${mins}m ${rem}s';
  }

  String _formatTime(dynamic iso) {
    if (iso == null) return '—';
    final parsed = DateTime.tryParse(iso.toString())?.toLocal();
    if (parsed == null) return iso.toString();
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} $hh:$mm';
  }

  IconData _sensorIcon(String device) {
    if (device == 'Camera') return LucideIcons.video;
    if (device == 'Location') return LucideIcons.mapPin;
    return LucideIcons.mic;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filter == 'All'
        ? _history
        : _history.where((e) => e['device'] == _filter).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(26, 8, 26, 24),
      children: [
        // Filter bar + refresh
        Row(
          children: [
            Wrap(
              spacing: 8,
              children: ['All', 'Camera', 'Microphone', 'Location'].map((label) {
                final selected = _filter == label;
                return ChoiceChip(
                  label: Text(label),
                  selected: selected,
                  onSelected: (_) => setState(() => _filter = label),
                  selectedColor: const Color(0xFF1574F6),
                  backgroundColor: Colors.white,
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : const Color(0xFF1E3257),
                  ),
                );
              }).toList(),
            ),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: _loading ? null : _refresh,
              icon: _loading
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(LucideIcons.refreshCw, size: 14),
              label: const Text('Refresh Logs', style: TextStyle(fontSize: 12.5)),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0F1D3A),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFD0E0F7)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Live active strip
        if (_active.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8E6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFF5D080)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.radio, color: Color(0xFFD97706), size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'LIVE NOW: ${_active.map((a) => "${a['app_name']} (${a['device']})").join(", ")}',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // Detailed access log table card
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD5E4F7)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E4E9C).withValues(alpha: 0.06),
                blurRadius: 16,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFFF4F8FE),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                  border: Border(bottom: BorderSide(color: Color(0xFFDCE8F8))),
                ),
                child: const Row(
                  children: [
                    Expanded(flex: 3, child: Text('SOFTWARE', style: _hdr)),
                    Expanded(flex: 2, child: Text('SENSOR', style: _hdr)),
                    Expanded(flex: 2, child: Text('STATUS', style: _hdr)),
                    Expanded(flex: 3, child: Text('STARTED', style: _hdr)),
                    SizedBox(width: 90, child: Text('DURATION', textAlign: TextAlign.right, style: _hdr)),
                  ],
                ),
              ),
              if (filtered.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'No Camera, Microphone, or Location access records found for this filter.',
                    style: TextStyle(color: Color(0xFF4C658F), fontSize: 13),
                  ),
                )
              else
                ...filtered.take(40).map((item) {
                  final isActive = item['is_active'] == true;
                  final device = (item['device'] ?? 'Microphone').toString();
                  final statusColor = isActive ? const Color(0xFFD97706) : const Color(0xFF00B87C);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: Color(0xFFEDF3FB))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Row(
                            children: [
                              Icon(_sensorIcon(device), size: 15, color: const Color(0xFF1574F6)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  (item['app_name'] ?? 'Unknown').toString(),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF0F1D3A)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(device, style: const TextStyle(fontSize: 12, color: Color(0xFF334E7B))),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            isActive ? 'LIVE NOW' : 'Ended',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: statusColor),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(_formatTime(item['started_at']), style: const TextStyle(fontSize: 12, color: Color(0xFF4C658F))),
                        ),
                        SizedBox(
                          width: 90,
                          child: Text(
                            _formatDuration(item['duration_seconds']),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F1D3A)),
                          ),
                        ),
                      ],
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

const _hdr = TextStyle(
  fontSize: 10.5,
  letterSpacing: 0.7,
  fontWeight: FontWeight.w700,
  color: Color(0xFF4C658F),
);
