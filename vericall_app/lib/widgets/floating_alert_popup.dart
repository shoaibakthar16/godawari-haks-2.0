import 'package:flutter/material.dart';

/// Minimalist midnight-navy floating alert popup anchored above the taskbar.
class FloatingAlertPopup extends StatelessWidget {
  final String title;
  final String subtitle;
  final String severity; // safe | warning | high
  final IconData icon;
  final VoidCallback? onAllow;
  final VoidCallback onDismiss;

  const FloatingAlertPopup({
    super.key,
    required this.title,
    required this.subtitle,
    required this.severity,
    required this.icon,
    this.onAllow,
    required this.onDismiss,
  });

  Color get _accentColor {
    switch (severity) {
      case 'high':
        return const Color(0xFFFF4D6A);
      case 'warning':
        return const Color(0xFFFFB020);
      default:
        return const Color(0xFF00E096);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 348,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF102447), Color(0xFF09152B)],
          ),
          border: Border.all(color: _accentColor.withValues(alpha: 0.55), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: _accentColor.withValues(alpha: 0.18),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: _accentColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: _accentColor, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Color(0xFF9FB7DD), fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (onAllow != null)
                        TextButton(
                          onPressed: onAllow,
                          style: TextButton.styleFrom(
                            backgroundColor: const Color(0xFF1D8CF8),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                          ),
                          child: const Text('Allow App', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        ),
                      if (onAllow != null) const SizedBox(width: 8),
                      TextButton(
                        onPressed: onDismiss,
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF9FB7DD),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Dismiss', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
