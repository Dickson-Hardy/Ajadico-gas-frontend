import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import 'status_chip.dart';
import '../theme/app_spacing.dart';
import 'tactile_bounce.dart';

enum PriorityCardStatus {
  actionRequired,
  blocked,
  inProgress,
  completed,
  informational,
}

/// A priority-first card presenting the next recommended operational action,
/// any active blocking conditions, and optional semantic status.
class PriorityActionCard extends StatelessWidget {
  final String title;
  final String description;
  final String? statusLabel;
  final PriorityCardStatus status;
  final String? blockerReason;
  final String? disabledReason;
  final String actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final IconData? secondaryActionIcon;
  final VoidCallback? onSecondaryAction;
  final bool compact;
  final Widget? trailingBadge;
  final List<Widget>? details;

  const PriorityActionCard({
    super.key,
    required this.title,
    required this.description,
    required this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.statusLabel,
    this.status = PriorityCardStatus.actionRequired,
    this.blockerReason,
    this.disabledReason,
    this.secondaryActionLabel,
    this.secondaryActionIcon,
    this.onSecondaryAction,
    this.compact = false,
    this.trailingBadge,
    this.details,
  });

  ChipType _chipTypeForStatus() {
    switch (status) {
      case PriorityCardStatus.actionRequired:
        return ChipType.warn;
      case PriorityCardStatus.blocked:
        return ChipType.bad;
      case PriorityCardStatus.inProgress:
        return ChipType.bank;
      case PriorityCardStatus.completed:
        return ChipType.ok;
      case PriorityCardStatus.informational:
        return ChipType.draft;
    }
  }

  Color _accentColor(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    switch (status) {
      case PriorityCardStatus.actionRequired:
        return dark ? AppColors.darkWarnInk : AppColors.warn;
      case PriorityCardStatus.blocked:
        return dark ? AppColors.darkBadInk : AppColors.bad;
      case PriorityCardStatus.inProgress:
        return dark ? AppColors.darkBankInk : AppColors.bank;
      case PriorityCardStatus.completed:
        return dark ? AppColors.darkOkInk : AppColors.ok;
      case PriorityCardStatus.informational:
        return dark ? AppColors.darkDraftInk : AppColors.muted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = _accentColor(theme);
    final isBlocked = status == PriorityCardStatus.blocked ||
        (blockerReason != null && blockerReason!.isNotEmpty);
    final isActionDisabled = onAction == null || isBlocked;

    return Semantics(
      container: true,
      label: 'Priority: $title. ${isBlocked ? "Blocked: $blockerReason" : ""}',
      child: Container(
        decoration: BoxDecoration(
          color: dark ? AppColors.darkCard : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isBlocked
                ? (dark ? AppColors.darkBadBorder : AppColors.lightCherry)
                : (dark ? AppColors.darkLine : AppColors.line),
            width: isBlocked ? 1.5 : 1,
          ),
          boxShadow: dark
              ? null
              : [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top indicator bar
            Container(
              height: 3,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(8),
                  topRight: Radius.circular(8),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(compact ? 14 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (statusLabel != null) ...[
                                  StatusChip(
                                    label: statusLabel!,
                                    type: _chipTypeForStatus(),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                ],
                                Expanded(
                                  child: Text(
                                    title,
                                    style: TextStyle(
                                      fontSize: compact ? 14 : 18,
                                      fontWeight: FontWeight.w700,
                                      color: colors.onSurface,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              description,
                              style: TextStyle(
                                fontSize: compact ? 12 : 14,
                                height: 1.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (trailingBadge != null) ...[
                        const SizedBox(width: AppSpacing.sm),
                        trailingBadge!,
                      ],
                    ],
                  ),
                  if (blockerReason != null && blockerReason!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: dark
                            ? const Color(0xFF381E1C)
                            : AppColors.badSurface,
                        borderRadius: AppRadii.badgeRadius,
                        border: Border.all(
                          color: (dark ? AppColors.darkBadInk : AppColors.bad)
                              .withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.block_outlined,
                            size: 14,
                            color: dark ? AppColors.darkBadInk : AppColors.bad,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              blockerReason!,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color:
                                    dark ? AppColors.darkBadInk : AppColors.bad,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (disabledReason != null &&
                      disabledReason!.isNotEmpty &&
                      isActionDisabled &&
                      (blockerReason == null || blockerReason!.isEmpty)) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      disabledReason!,
                      style: TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (details != null && details!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    ...details!,
                  ],
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, actionConstraints) {
                      final maxBtnWidth = actionConstraints.maxWidth;
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: maxBtnWidth),
                            child: TactileBounce(
                              onTap: isActionDisabled ? null : onAction,
                              child: ElevatedButton.icon(
                                onPressed: isActionDisabled ? null : onAction,
                                icon: actionIcon != null
                                    ? Icon(actionIcon, size: 16)
                                    : const SizedBox.shrink(),
                                label: Text(
                                  actionLabel,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: ElevatedButton.styleFrom(
                                  minimumSize:
                                      Size(compact ? 0 : maxBtnWidth, 48),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 8),
                                  backgroundColor: dark
                                      ? const Color(0xFF24534C)
                                      : AppColors.primary,
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: dark
                                      ? const Color(0xFF263330)
                                      : colors.surfaceContainerHighest,
                                  disabledForegroundColor: colors.onSurfaceVariant
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                            ),
                          ),
                          if (secondaryActionLabel != null)
                            ConstrainedBox(
                              constraints:
                                  BoxConstraints(maxWidth: maxBtnWidth),
                              child: TactileBounce(
                                onTap: onSecondaryAction,
                                child: OutlinedButton.icon(
                                  onPressed: onSecondaryAction,
                                  icon: secondaryActionIcon != null
                                      ? Icon(secondaryActionIcon, size: 16)
                                      : const SizedBox.shrink(),
                                  label: Text(
                                    secondaryActionLabel!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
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
