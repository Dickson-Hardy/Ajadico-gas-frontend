import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../theme/app_typography.dart';
import 'tactile_bounce.dart';

/// Semantic tone applied to a KPI value.
enum KpiTone { neutral, ok, warn, bad, bank }

/// Shared Modern KPI tile (Stripe / Linear metric card)
class KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final double? width;
  final KpiTone tone;
  final VoidCallback? onTap;

  const KpiCard({
    super.key,
    required this.label,
    required this.value,
    this.width,
    this.tone = KpiTone.neutral,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final valueColor = switch (tone) {
      KpiTone.ok => isDark ? AppColors.darkOkInk : AppColors.ok,
      KpiTone.warn => isDark ? AppColors.darkWarnInk : AppColors.warn,
      KpiTone.bad => isDark ? AppColors.darkBadInk : AppColors.bad,
      KpiTone.bank => isDark ? AppColors.darkBankInk : AppColors.bank,
      KpiTone.neutral => isDark ? AppColors.darkInk : AppColors.ink,
    };

    Widget cardContent = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppColors.darkLine : AppColors.line,
          width: 1,
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.1,
              color: isDark ? AppColors.darkMuted : AppColors.muted,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: const Cubic(0.23, 1.0, 0.32, 1.0),
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.12),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: Text(
                value,
                key: ValueKey<String>(value),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.monoNumeric(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: valueColor,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap != null) {
      cardContent = TactileBounce(
        onTap: onTap,
        child: cardContent,
      );
    }

    return SizedBox(
      width: width,
      child: cardContent,
    );
  }
}
