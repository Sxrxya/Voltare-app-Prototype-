import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';

String formatShortDate(String iso) {
  if (iso.trim().isEmpty) return '—';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso.split('T').first;
  return DateFormat('dd MMM yyyy').format(parsed);
}

/// Accessible icon + text status readout (never color alone, never cluttered pill boxes).
class StatusReadout extends StatelessWidget {
  const StatusReadout({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final lower = status.toLowerCase();
    Color color = VoltareColors.inkSecondary;
    IconData icon = Icons.info_outline_rounded;

    if (lower == 'shortlisted' ||
        lower == 'selected' ||
        lower == 'placed' ||
        lower == 'verified' ||
        lower == 'active' ||
        lower == 'open' ||
        lower == 'success' ||
        lower == 'published') {
      color = VoltareColors.success;
      icon = Icons.check_circle_outline_rounded;
    } else if (lower == 'under review' ||
        lower == 'interview scheduled' ||
        lower == 'pending' ||
        lower == 'upcoming' ||
        lower == 'queued' ||
        lower == 'simulated') {
      color = VoltareColors.warning;
      icon = Icons.schedule_rounded;
    } else if (lower == 'rejected' ||
        lower == 'failed' ||
        lower == 'closed') {
      color = VoltareColors.danger;
      icon = Icons.cancel_outlined;
    } else if (lower == 'submitted' || lower == 'applied' || lower == 'draft') {
      color = VoltareColors.maroon;
      icon = Icons.auto_awesome_outlined;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VoltareTheme.bodySans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// Explicit banner shown only when DEMO_MODE=true so evaluators know external services are simulated.
class DemoModeBanner extends StatelessWidget {
  const DemoModeBanner({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.demoMode) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: compact ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: VoltareColors.warningBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: VoltareColors.warning.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.science_outlined,
            size: 16,
            color: VoltareColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              compact
                  ? 'Demo Mode Active · Local persistent database & simulated integrations'
                  : 'Demo Mode Active — Using isolated demo credentials, local persistent storage, and clearly labeled simulated integrations.',
              style: VoltareTheme.bodySans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF7A4E00),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class VoltareCard extends StatelessWidget {
  const VoltareCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final container = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: VoltareColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    return container;
  }
}

class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.valueColor = VoltareColors.ink,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return VoltareCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VoltareTheme.bodySans(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: VoltareColors.inkSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: VoltareTheme.bodySans(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: valueColor,
              tabular: true,
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyStateCard extends StatelessWidget {
  const EmptyStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return VoltareCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: VoltareColors.inkMuted),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 12.5,
                color: VoltareColors.inkSecondary,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
