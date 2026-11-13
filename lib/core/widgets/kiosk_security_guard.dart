import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../offline/offline_sync_service.dart';
import '../security/kiosk_security_manager.dart';
import 'management_unlock_dialog.dart';
import '../theme/app_spacing.dart';
import 'tactile_bounce.dart';

/// Wraps the application with forecourt security watchdog and 15-minute lockout overlay
class KioskSecurityGuard extends StatefulWidget {
  final Widget child;
  final VoidCallback onLockedOutLogout;

  const KioskSecurityGuard({
    super.key,
    required this.child,
    required this.onLockedOutLogout,
  });

  @override
  State<KioskSecurityGuard> createState() => _KioskSecurityGuardState();
}

class _KioskSecurityGuardState extends State<KioskSecurityGuard> {
  final _securityManager = KioskSecurityManager.instance;
  final _syncService = OfflineSyncService.instance;

  @override
  void initState() {
    super.initState();
    _securityManager.addListener(_onSecurityStateChanged);
    _syncService.addListener(_onSecurityStateChanged);
  }

  @override
  void dispose() {
    _securityManager.removeListener(_onSecurityStateChanged);
    _syncService.removeListener(_onSecurityStateChanged);
    super.dispose();
  }

  void _onSecurityStateChanged() {
    if (mounted) setState(() {});
  }

  void _showManagerOverrideDialog() {
    showManagementUnlockDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _securityManager.recordUserInteraction(),
      onPointerMove: (_) => _securityManager.recordUserInteraction(),
      child: Stack(
        children: [
          // Main Application Content
          widget.child,

          // 1. Inactivity Warning Banner (Appears at 50s idle time; offset
          // below the heads-up alert toast so the two never overlap)
          if (_securityManager.isWarningActive && !_securityManager.isLockedOut)
            Positioned(
              top: 136,
              left: 20,
              right: 20,
              child: TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 200),
                curve: const Cubic(0.23, 1.0, 0.32, 1.0),
                tween: Tween<double>(begin: 0.0, end: 1.0),
                builder: (context, value, child) {
                  return Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(0, (1 - value) * -10),
                      child: child,
                    ),
                  );
                },
                child: Material(
                  elevation: 10,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? AppColors.darkCard
                          : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: AppColors.amber.withValues(alpha: 0.4), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.timer_outlined,
                            color: AppColors.amber, size: 24),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Session ending soon',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    letterSpacing: -0.2,
                                    color: Theme.of(context).colorScheme.onSurface),
                              ),
                              Text(
                                'Screen auto-locks in ${_securityManager.secondsRemaining}s to protect shift records. Tap screen to stay signed in.',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        TactileBounce(
                          onTap: () => _securityManager.recordUserInteraction(),
                          child: ElevatedButton(
                            onPressed: () =>
                                _securityManager.recordUserInteraction(),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.ink,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            child: const Text('Stay Signed In',
                                style: TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 2. 15-Minute Brute-Force Lockout Screen Overlay
          if (_securityManager.isLockedOut)
            Positioned.fill(
              child: Material(
                color: Colors.black.withValues(alpha: 0.92),
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 480),
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: AppColors.cardSurface,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.redAccent.withValues(alpha: 0.3),
                          blurRadius: 30,
                          spreadRadius: 5,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircleAvatar(
                          radius: 36,
                          backgroundColor: Color(0xFFFEE2E2),
                          child: Icon(Icons.lock_clock,
                              size: 40, color: Colors.redAccent),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        const Text(
                          'FORECOURT TABLET LOCKED',
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: AppColors.ink),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '3 consecutive invalid PIN attempts were entered. This terminal is locked for security.',
                          textAlign: TextAlign.center,
                          style:
                              TextStyle(fontSize: 13, color: AppColors.slate),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        // Countdown timer
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.lightBackground,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: Colors.redAccent.withValues(alpha: 0.4)),
                          ),
                          child: Column(
                            children: [
                              const Text('LOCKOUT COOLDOWN',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.slate)),
                              const SizedBox(height: 4),
                              Text(
                                '${(_securityManager.lockoutSecondsRemaining ~/ 60).toString().padLeft(2, '0')}:${(_securityManager.lockoutSecondsRemaining % 60).toString().padLeft(2, '0')}',
                                style: const TextStyle(
                                  fontSize: 36,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.redAccent,
                                  fontFeatures: [],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        SizedBox(
                          width: double.infinity,
                          child: TactileBounce(
                            onTap: _showManagerOverrideDialog,
                            child: ElevatedButton.icon(
                              onPressed: _showManagerOverrideDialog,
                              icon: const Icon(Icons.shield_outlined,
                                  color: Colors.white, size: 18),
                              label: const Text('Management unlock',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
