import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../theme/app_theme.dart';

/// Accessible semantic status pill that ALWAYS pairs an icon with explicit
/// Spanish text (never relying on color alone).
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.status,
    this.compact = false,
  });

  final MaintenanceStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Brightness brightness = theme.brightness;
    final Color fg = AppTheme.statusColor(status, brightness);
    final Color bg = AppTheme.statusContainerColor(status, brightness);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            AppTheme.statusIcon(status),
            size: compact ? 14 : 16,
            color: fg,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              status.labelEs,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact badge communicating maintenance criticality (`Alta` / `Media` / `Baja`).
class CriticalityBadge extends StatelessWidget {
  const CriticalityBadge({
    super.key,
    required this.criticality,
  });

  final Criticality criticality;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = AppTheme.criticalityColor(
      criticality,
      theme.brightness,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.18 : 0.09,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'Criticidad ${criticality.labelEs}',
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
