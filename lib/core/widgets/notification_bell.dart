import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../notifications/forecourt_notification.dart';
import '../notifications/notification_service.dart';
import '../../models/user_profile.dart';
import '../theme/app_spacing.dart';
import 'tactile_bounce.dart';

/// Notification Bell with unread counter and interactive drawer
class NotificationBell extends StatelessWidget {
  final UserRole currentRole;
  final ValueChanged<String>? onNavigateToScreen;

  const NotificationBell({
    super.key,
    required this.currentRole,
    this.onNavigateToScreen,
  });

  @override
  Widget build(BuildContext context) {
    final notifService = NotificationService.instance;

    return AnimatedBuilder(
      animation: notifService,
      builder: (context, _) {
        final unreadCount = notifService.unreadCountForRole(currentRole);

        return TactileBounce(
          onTap: () => _showNotificationSheet(context),
          child: IconButton(
            icon: Badge(
              isLabelVisible: unreadCount > 0,
              label: Text('$unreadCount'),
              backgroundColor: AppColors.bad,
              child: Icon(
                Icons.notifications_outlined,
                color: Theme.of(context).colorScheme.onSurface,
                size: 22,
              ),
            ),
            tooltip: 'Forecourt Alerts ($unreadCount unread)',
            onPressed: () => _showNotificationSheet(context),
          ),
        );
      },
    );
  }

  void _showNotificationSheet(BuildContext context) {
    final notifService = NotificationService.instance;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final list = notifService.notificationsForRole(currentRole);
            final unreadTotal = notifService.unreadCountForRole(currentRole);
            final scheme = Theme.of(ctx).colorScheme;
            final dark = Theme.of(ctx).brightness == Brightness.dark;

            return DraggableScrollableSheet(
              initialChildSize: 0.7,
              minChildSize: 0.4,
              maxChildSize: 0.95,
              expand: false,
              builder: (ctx, scrollController) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        children: [
                          Flexible(
                            child: Row(
                              children: [
                                const Icon(Icons.notifications_active, color: AppColors.primary, size: 22),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  'Forecourt Alerts',
                                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: scheme.onSurface),
                                ),
                                if (unreadTotal > 0) ...[
                                  const SizedBox(width: AppSpacing.xs),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.bad,
                                      borderRadius: AppRadii.dialogRadius,
                                    ),
                                    child: Text(
                                      '$unreadTotal new',
                                      style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (unreadTotal > 0)
                                TextButton(
                                  onPressed: () {
                                    notifService.markAllAsRead();
                                    setSheetState(() {});
                                  },
                                  child: const Text('Mark all read', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 20),
                                tooltip: 'Close',
                                onPressed: () => Navigator.pop(ctx),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),

                      if (list.isEmpty)
                        Expanded(
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.check_circle_outline, size: 48, color: scheme.primary),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  'All caught up!',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: scheme.onSurface),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'No pending operational alerts for your role.',
                                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        Expanded(
                          child: ListView.separated(
                            controller: scrollController,
                            itemCount: list.length,
                            separatorBuilder: (context, index) => Divider(height: 1, color: scheme.outlineVariant),
                            itemBuilder: (context, index) {
                              final notif = list[index];

                              return InkWell(
                                onTap: () {
                                  notifService.markAsRead(notif.id);
                                  setSheetState(() {});
                                  if (notif.actionRouteName != null && onNavigateToScreen != null) {
                                    Navigator.pop(ctx);
                                    onNavigateToScreen!(notif.actionRouteName!);
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                                  color: notif.isRead
                                      ? Colors.transparent
                                      : scheme.primary.withValues(alpha: dark ? 0.08 : 0.04),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // Type Icon
                                      _buildTypeAvatar(context, notif.type),
                                      const SizedBox(width: AppSpacing.sm),

                                      // Content
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    notif.title,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight: notif.isRead ? FontWeight.w600 : FontWeight.w800,
                                                      color: scheme.onSurface,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: AppSpacing.xs),
                                                Text(
                                                  notif.timeAgo,
                                                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              notif.message,
                                              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              children: [
                                                if (notif.targetRole != null)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: scheme.onSurface.withValues(alpha: 0.06),
                                                      borderRadius: AppRadii.badgeRadius,
                                                    ),
                                                    child: Text(
                                                      notif.targetRole!.name.toUpperCase(),
                                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: scheme.onSurface),
                                                    ),
                                                  ),
                                                if (notif.actionRouteName != null)
                                                  Text(
                                                    'Tap to view ${_friendlyRouteName(notif.actionRouteName!)} →',
                                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: scheme.primary),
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
                            },
                          ),
                        ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  String _friendlyRouteName(String route) {
    var name = route.trim().replaceFirst(RegExp(r'_?screen$', caseSensitive: false), '');
    name = name.replaceFirst(RegExp(r'^\d+'), '');
    final words = name.split('_').where((w) => w.trim().isNotEmpty).toList();
    if (words.isEmpty) return 'this screen';
    return words.map((w) => '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
  }

  Widget _buildTypeAvatar(BuildContext context, NotificationType type) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Color bg;
    Color iconColor;
    IconData icon;

    switch (type) {
      case NotificationType.critical:
        bg = dark ? AppColors.darkBadSurface : AppColors.lightCherry;
        iconColor = dark ? AppColors.darkBadInk : AppColors.bad;
        icon = Icons.error_outline;
        break;
      case NotificationType.warning:
        bg = dark ? AppColors.darkWarnSurface : AppColors.warnSurface;
        iconColor = dark ? AppColors.darkWarnInk : AppColors.warnInk;
        icon = Icons.warning_amber_rounded;
        break;
      case NotificationType.success:
        bg = dark ? AppColors.darkOkSurface : AppColors.lightEmerald;
        iconColor = dark ? AppColors.darkOkInk : AppColors.okInk;
        icon = Icons.check_circle_outline;
        break;
      case NotificationType.info:
        bg = dark ? AppColors.darkInput : AppColors.lightBackground;
        iconColor = dark ? AppColors.darkBankInk : AppColors.bank;
        icon = Icons.info_outline;
        break;
    }

    return CircleAvatar(
      radius: 18,
      backgroundColor: bg,
      child: Icon(icon, color: iconColor, size: 18),
    );
  }
}
