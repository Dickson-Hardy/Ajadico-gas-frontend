import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../offline/offline_sync_service.dart';
import '../security/kiosk_security_manager.dart';
import 'tactile_bounce.dart';

/// Modern Sleek Forecourt Network, Hardware Station, and Sync Status Bar
class ForecourtSyncBar extends StatelessWidget {
  final String stationName;
  final bool showStationName;

  const ForecourtSyncBar({
    super.key,
    this.stationName = 'Station unavailable',
    this.showStationName = true,
  });

  @override
  Widget build(BuildContext context) {
    final syncService = OfflineSyncService.instance;
    final securityManager = KioskSecurityManager.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([syncService, securityManager]),
      builder: (context, _) {
        final isOnline = syncService.isOnline;
        final isSyncing = syncService.isSyncing;
        final pending = syncService.pendingCount;
        final failed = syncService.failedCount;
        final dead = syncService.deadCount;
        final dark = Theme.of(context).brightness == Brightness.dark;

        Color bannerBg;
        Color textColor;
        IconData? statusIcon;
        String statusText;
        bool isAlert = false;

        if (!isOnline) {
          bannerBg = dark ? AppColors.darkWarnSurface : AppColors.warnSurface;
          textColor = dark ? AppColors.darkWarnInk : AppColors.warnInk;
          statusIcon = Icons.wifi_off_rounded;
          statusText = 'Offline · $pending queued';
          isAlert = true;
        } else if (isSyncing) {
          bannerBg = dark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
          textColor = dark ? AppColors.darkPrimary : AppColors.primary;
          statusText =
              'Syncing: ${syncService.statusInfo.activeItemTitle ?? "Saving"}';
          isAlert = true;
        } else if (dead > 0) {
          bannerBg = dark ? AppColors.darkBadSurface : AppColors.badSurface;
          textColor = dark ? AppColors.darkBadInk : AppColors.badInk;
          statusIcon = Icons.report_gmailerrorred_rounded;
          statusText = '$dead rejected';
          isAlert = true;
        } else if (failed > 0) {
          bannerBg = dark ? AppColors.darkBadSurface : AppColors.badSurface;
          textColor = dark ? AppColors.darkBadInk : AppColors.badInk;
          statusIcon = Icons.error_outline_rounded;
          statusText = '$failed failed sync';
          isAlert = true;
        } else if (syncService.heldCount > 0) {
          bannerBg = dark ? AppColors.darkWarnSurface : AppColors.warnSurface;
          textColor = dark ? AppColors.darkWarnInk : AppColors.warnInk;
          statusIcon = Icons.lock_outline;
          statusText = '${syncService.heldCount} records held';
          isAlert = true;
        } else if (pending > 0) {
          bannerBg = dark ? AppColors.darkWarnSurface : AppColors.warnSurface;
          textColor = dark ? AppColors.darkWarnInk : AppColors.warnInk;
          statusIcon = Icons.cloud_queue_rounded;
          statusText = '$pending pending sync';
          isAlert = true;
        } else {
          // Normal clean healthy state: minimal low-profile bar
          bannerBg = dark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
          textColor = dark ? AppColors.darkOkInk : AppColors.okInk;
          statusText = 'Live';
        }

        Widget banner = AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: const Cubic(0.23, 1.0, 0.32, 1.0),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: bannerBg,
            border: Border(
              bottom: BorderSide(
                color: isAlert
                    ? textColor.withValues(alpha: 0.25)
                    : (dark ? AppColors.darkLine : AppColors.line),
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              // Online / Sync status indicator (soft glowing dot or spinner)
              if (isSyncing) ...[
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: textColor,
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (isAlert && statusIcon != null) ...[
                Icon(statusIcon, size: 14, color: textColor),
                const SizedBox(width: 6),
              ] else ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: textColor,
                    boxShadow: [
                      BoxShadow(
                        color: textColor.withValues(alpha: 0.4),
                        blurRadius: 4,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ],

              // Status label
              Flexible(
                flex: 3,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Text(
                    statusText,
                    key: ValueKey(statusText),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: textColor,
                    ),
                  ),
                ),
              ),

              if (showStationName) ...[
                const SizedBox(width: 8),
                Flexible(
                  flex: 2,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFF0F172A).withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: dark ? AppColors.darkLine : AppColors.line,
                        width: 1,
                      ),
                    ),
                    child: Text(
                      stationName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: dark ? AppColors.darkMuted : AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ],

              const Spacer(),

              // Forecourt 60s Inactivity countdown chip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: securityManager.secondsRemaining <= 15
                      ? (dark ? AppColors.darkBadSurface : AppColors.badSurface)
                      : (dark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFF0F172A).withValues(alpha: 0.04)),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: securityManager.secondsRemaining <= 15
                        ? AppColors.bad.withValues(alpha: 0.3)
                        : (dark ? AppColors.darkLine : AppColors.line),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 12,
                      color: securityManager.secondsRemaining <= 15
                          ? (dark ? AppColors.darkBadInk : AppColors.bad)
                          : (dark ? AppColors.darkMuted : AppColors.muted),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${securityManager.secondsRemaining}s',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: securityManager.secondsRemaining <= 15
                            ? (dark ? AppColors.darkBadInk : AppColors.bad)
                            : (dark ? AppColors.darkMuted : AppColors.muted),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),

              // Retry / Sync Button if pending/failed
              if (pending > 0 || failed > 0 || dead > 0) ...[
                const SizedBox(width: 8),
                TactileBounce(
                  onTap: !isOnline ||
                          syncService.heldCount == syncService.queue.length
                      ? null
                      : () {
                          if (failed > 0 || dead > 0) {
                            syncService.retryFailedItems();
                          } else {
                            syncService.triggerSync();
                          }
                        },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: textColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      syncService.heldCount == syncService.queue.length
                          ? 'Held'
                          : (failed > 0 || dead > 0)
                              ? 'Retry'
                              : 'Sync',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

        return banner;
      },
    );
  }
}
