import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

enum ChipType { ok, warn, bad, bank, draft }

/// Modern Sleek Status Pill (Linear / Stripe aesthetic)
class StatusChip extends StatelessWidget {
  final String label;
  final ChipType type;
  final bool showDot;

  const StatusChip({
    super.key,
    required this.label,
    this.type = ChipType.draft,
    this.showDot = true,
  });

  Color _getTone(bool dark) {
    if (dark) {
      return switch (type) {
        ChipType.ok => AppColors.darkOkInk,
        ChipType.warn => AppColors.darkWarnInk,
        ChipType.bad => AppColors.darkBadInk,
        ChipType.bank => AppColors.darkBankInk,
        ChipType.draft => AppColors.darkDraftInk,
      };
    }
    return switch (type) {
      ChipType.ok => AppColors.ok,
      ChipType.warn => AppColors.warn,
      ChipType.bad => AppColors.bad,
      ChipType.bank => AppColors.bank,
      ChipType.draft => AppColors.draft,
    };
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tone = _getTone(dark);

    return Semantics(
      label: 'Status: $label',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: dark ? 0.15 : 0.08),
          border: Border.all(
            color: tone.withValues(alpha: dark ? 0.3 : 0.22),
            width: 1,
          ),
          borderRadius: BorderRadius.circular(999), // Sleek capsule pill
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (showDot) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tone,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tone,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
