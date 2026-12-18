import 'package:bfclash/common/common.dart';
import 'package:bfclash/common/komari.dart';
import 'package:material_ui/material_ui.dart';

class KomariUsageCard extends StatelessWidget {
  const KomariUsageCard({
    super.key,
    required this.row,
    required this.now,
    required this.label,
    required this.manualRule,
    required this.onEdit,
  });

  final KomariUsage row;
  final DateTime now;
  final String? label;
  final String? manualRule;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final label = this.label;
    final l = context.appLocalizations;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final rule = r.rule(manualRule);
    final expiry = r.expiry?.toLocal();
    final next = rule?.$1.next(now).toLocal();
    final ratio = r.used / r.limit;

    String gib(int n) => (n / 1073741824).toStringAsFixed(2);
    String duration(Duration d) =>
        '${d.inDays}${l.kmDays} ${d.inHours % 24}${l.kmHours}';
    String stamp(DateTime d) => d.toString().substring(0, 16);
    final source = switch (rule?.$2) {
      'manual' => l.kmManual,
      'tag' => l.kmTag,
      _ => l.kmEstimate,
    };
    final end = r.longTerm
        ? l.kmLong
        : expiry == null || expiry.year < 2000
        ? l.kmUnknown
        : !expiry.isAfter(now)
        ? l.kmExpired
        : duration(expiry.difference(now));
    final accent = ratio >= .9 ? colors.error : colors.primary;
    final remaining = gib((r.limit - r.used).clamp(0, r.limit));
    final reset = next == null ? l.kmUnknown : duration(next.difference(now));
    final uptime = r.uptime == null
        ? l.kmUnknown
        : duration(Duration(seconds: r.uptime!));
    Widget metric(IconData icon, String title, String value, [String? detail]) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 7,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleSmall,
                ),
                if (detail != null)
                  Text(detail, textAlign: TextAlign.end, style: muted),
              ],
            ),
          ),
        ],
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedSuperellipseBorder(
        borderRadius: AppRadius.lg,
        side: BorderSide(color: colors.onSurface.withValues(alpha: .075)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.circle,
                            size: 9,
                            color: r.online ? colors.primary : colors.error,
                          ),
                          const SizedBox(width: 9),
                          Flexible(
                            child: Text(
                              r.name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (label != null) ...[
                            const SizedBox(width: 6),
                            Tooltip(
                              message: label,
                              child: Icon(
                                Icons.link_rounded,
                                size: 18,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(width: 6),
                        ],
                      ),
                      if (label != null && label != r.name)
                        Text(label, style: muted),
                      Text(
                        '${r.online ? '' : '${l.komariOffline} · '}${l.kmSaved}  ${stamp(r.time)}',
                        style: muted,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onEdit,
                  tooltip: l.edit,
                  icon: const Icon(Icons.edit_outlined, size: 19),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: gib(r.used),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(
                          text: ' / ${gib(r.limit)} GiB',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    semanticsLabel:
                        '${l.komariTotal} ${gib(r.used)} / ${gib(r.limit)} GiB',
                  ),
                  Text(
                    '${(ratio * 100).toStringAsFixed(1)}%',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: ratio.clamp(0, 1),
              minHeight: 6,
              borderRadius: AppRadius.full,
              color: accent,
              backgroundColor: colors.onSurface.withValues(alpha: .09),
            ),
            const SizedBox(height: 6),
            Text('${l.kmLeft}  $remaining GiB', style: muted),
            const Divider(height: 26),
            metric(
              Icons.event_repeat_outlined,
              l.kmReset,
              reset,
              next == null ? '' : '${stamp(next)} · $source',
            ),
            const SizedBox(height: 10),
            metric(Icons.schedule_outlined, l.kmUptime, uptime),
            const SizedBox(height: 10),
            metric(
              Icons.event_available_outlined,
              l.kmExpiry,
              end,
              expiry != null && !r.longTerm && expiry.year >= 2000
                  ? stamp(expiry).substring(0, 10)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
