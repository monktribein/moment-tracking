import 'package:flutter/material.dart';

import '../../models/lead.dart';
import '../../theme/app_theme.dart';

/// Where a pending lead stands on the 2 day rule: if nobody captures it in time,
/// it goes to the Support Manager, who takes it up and gets it resolved.
class EscalationNotice extends StatelessWidget {
  const EscalationNotice({super.key, required this.lead, this.compact = false});

  final Lead lead;

  /// A single line for the list card; the details sheet shows the full steps.
  final bool compact;

  static String _left(Duration d) {
    if (d.inHours >= 24) return '${d.inDays}d ${d.inHours.remainder(24)}h';
    if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    return '${d.inMinutes.clamp(1, 59)}m';
  }

  @override
  Widget build(BuildContext context) {
    final due = lead.escalationDue;
    final left = lead.escalatesIn;
    final color = due
        ? AppColors.danger
        : lead.escalationSoon
        ? AppColors.warning
        : AppColors.info;
    final background = due
        ? AppColors.dangerLight
        : lead.escalationSoon
        ? AppColors.warningLight
        : AppColors.infoLight;

    final title = due
        ? 'Escalated to Support Manager'
        : 'Escalates to Support Manager in ${_left(left!)}';

    if (compact) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(Icons.support_agent_rounded, size: 16, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                due ? '$title · ${lead.age.inDays} days with no action' : title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Steps: captured → 2 days → Support Manager → resolved.
    final progress = (lead.age.inMinutes / Lead.escalationAfter.inMinutes)
        .clamp(0.0, 1.0)
        .toDouble();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.support_agent_rounded, size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            due
                ? 'This lead had no action for ${lead.age.inDays} days. The '
                      'Support Manager takes it up and gets it resolved.'
                : 'If this lead is not captured within 2 days, it goes to the '
                      'Support Manager, who takes it up and gets it resolved.',
            style: TextStyle(fontSize: 12, height: 1.4, color: color),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: due ? 1 : progress,
              minHeight: 6,
              color: color,
              backgroundColor: Colors.white.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: _Step('Captured', true, color)),
              Expanded(child: _Step('2 days', due, color)),
              Expanded(child: _Step('Support Manager', due, color)),
              Expanded(child: _Step('Resolved', false, color)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.label, this.reached, this.color);

  final String label;
  final bool reached;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(
        reached ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
        size: 16,
        color: reached ? color : color.withValues(alpha: 0.45),
      ),
      const SizedBox(height: 2),
      Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10,
          fontWeight: reached ? FontWeight.w800 : FontWeight.w600,
          color: reached ? color : color.withValues(alpha: 0.7),
        ),
      ),
    ],
  );
}
