import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

IconData weatherIcon(String code) => switch (code.length >= 2
    ? code.substring(0, 2)
    : code) {
  '01' => code.endsWith('n') ? Icons.nightlight_round : Icons.wb_sunny_rounded,
  '02' =>
    code.endsWith('n') ? Icons.nights_stay_outlined : Icons.wb_cloudy_outlined,
  '03' || '04' => Icons.cloud_rounded,
  '09' || '10' => Icons.umbrella_rounded,
  '11' => Icons.thunderstorm_outlined,
  '13' => Icons.ac_unit_rounded,
  '50' => Icons.foggy,
  _ => Icons.cloud_outlined,
};

Color weatherColor(String code) =>
    switch (code.length >= 2 ? code.substring(0, 2) : code) {
      '01' => const Color(0xFFFFA000),
      '02' => const Color(0xFF29B6F6),
      '13' => const Color(0xFF4FC3F7),
      '09' || '10' => const Color(0xFF1E88E5),
      _ => const Color(0xFF78909C),
    };

String fmtTemp(double t) => '${t.round() > 0 ? '+' : ''}${t.round()}°';

String savedLabel(DateTime t) => DateFormat('dd.MM.yyyy HH:mm').format(t);

/// Позначка «офлайн-дані від ...».
class OfflineBadge extends StatelessWidget {
  final DateTime savedAt;
  final bool compact;
  const OfflineBadge(this.savedAt, {super.key, this.compact = false});

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: compact ? 6 : 10,
      vertical: compact ? 2 : 6,
    ),
    decoration: BoxDecoration(
      color: Colors.orange.shade100,
      borderRadius: BorderRadius.circular(compact ? 8 : 10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.cloud_off,
          size: compact ? 12 : 16,
          color: Colors.orange.shade900,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            compact
                ? 'офлайн · ${DateFormat('dd.MM HH:mm').format(savedAt)}'
                : 'Офлайн: дані від ${savedLabel(savedAt)}',
            style: TextStyle(
              fontSize: compact ? 11 : 13,
              color: Colors.orange.shade900,
            ),
          ),
        ),
      ],
    ),
  );
}
