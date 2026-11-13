import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../offline/offline_sync_service.dart';
import '../theme/app_spacing.dart';

/// Semantic operational persistence and review states.
/// Satisfies REQ-005 by explicitly distinguishing local persistence,
/// pending upload, upload failure, held records, remote upload completion,
/// and review stages.
enum OperationalStatus {
  savedLocally,
  waitingToUpload,
  uploadFailed,
  /// The server refused the record repeatedly; automatic upload has stopped
  /// and an operator must review and retry it.
  rejected,
  held,
  uploaded,
  pendingReview,
  verified,
}

class OperationalStatusInfo {
  final OperationalStatus status;
  final String label;
  final String explanation;
  final IconData icon;

  const OperationalStatusInfo({
    required this.status,
    required this.label,
    required this.explanation,
    required this.icon,
  });

  static OperationalStatusInfo fromStatus(OperationalStatus status) {
    switch (status) {
      case OperationalStatus.savedLocally:
        return const OperationalStatusInfo(
          status: OperationalStatus.savedLocally,
          label: 'Saved locally',
          explanation: 'Record stored securely on this tablet; not yet queued for upload.',
          icon: Icons.save_outlined,
        );
      case OperationalStatus.waitingToUpload:
        return const OperationalStatusInfo(
          status: OperationalStatus.waitingToUpload,
          label: 'Waiting to upload',
          explanation: 'Stored on this device; queued in outbox for background synchronization.',
          icon: Icons.cloud_queue_outlined,
        );
      case OperationalStatus.uploadFailed:
        return const OperationalStatusInfo(
          status: OperationalStatus.uploadFailed,
          label: 'Upload failed',
          explanation: 'Network or transmission error. Data remains safe on tablet. Tap to retry.',
          icon: Icons.sync_problem_outlined,
        );
      case OperationalStatus.rejected:
        return const OperationalStatusInfo(
          status: OperationalStatus.rejected,
          label: 'Rejected by server',
          explanation:
              'The server refused this record repeatedly. Automatic upload has stopped; review and retry it.',
          icon: Icons.report_gmailerrorred_outlined,
        );
      case OperationalStatus.held:
        return const OperationalStatusInfo(
          status: OperationalStatus.held,
          label: 'Held',
          explanation: 'Record requires original creator credentials to release and sync.',
          icon: Icons.lock_outline,
        );
      case OperationalStatus.uploaded:
        return const OperationalStatusInfo(
          status: OperationalStatus.uploaded,
          label: 'Uploaded',
          explanation: 'Transferred and safely recorded on remote central servers.',
          icon: Icons.cloud_done_outlined,
        );
      case OperationalStatus.pendingReview:
        return const OperationalStatusInfo(
          status: OperationalStatus.pendingReview,
          label: 'Pending review',
          explanation: 'Uploaded and waiting for cashier or manager review & verification.',
          icon: Icons.hourglass_top_outlined,
        );
      case OperationalStatus.verified:
        return const OperationalStatusInfo(
          status: OperationalStatus.verified,
          label: 'Verified',
          explanation: 'Audit approved by supervisor; locked in accounting ledger.',
          icon: Icons.verified_outlined,
        );
    }
  }

  /// Map from sync queue state or string identifiers
  static OperationalStatus fromSyncState({
    required bool isOnline,
    required bool isSyncing,
    required int pendingCount,
    required int failedCount,
    int heldCount = 0,
    int deadCount = 0,
  }) {
    if (deadCount > 0) return OperationalStatus.rejected;
    if (failedCount > 0) return OperationalStatus.uploadFailed;
    if (heldCount > 0) return OperationalStatus.held;
    if (pendingCount > 0) return OperationalStatus.waitingToUpload;
    if (isOnline) return OperationalStatus.uploaded;
    return OperationalStatus.savedLocally;
  }
}

/// A shared badge displaying operational and persistence status.
class OperationalStatusBadge extends StatelessWidget {
  final OperationalStatus status;
  final String? customLabel;
  final bool showExplanation;
  final bool compact;
  final VoidCallback? onRetry;

  const OperationalStatusBadge({
    super.key,
    required this.status,
    this.customLabel,
    this.showExplanation = false,
    this.compact = false,
    this.onRetry,
  });

  /// Factory creating status from OfflineSyncService.statusInfo
  factory OperationalStatusBadge.fromSyncService({
    Key? key,
    required SyncStatusInfo info,
    int heldCount = 0,
    bool showExplanation = false,
    bool compact = false,
    VoidCallback? onRetry,
  }) {
    final status = OperationalStatusInfo.fromSyncState(
      isOnline: info.isOnline,
      isSyncing: info.isSyncing,
      pendingCount: info.pendingCount,
      failedCount: info.failedCount,
      heldCount: heldCount,
      deadCount: info.deadCount,
    );
    return OperationalStatusBadge(
      key: key,
      status: status,
      showExplanation: showExplanation,
      compact: compact,
      onRetry: onRetry,
    );
  }

  Color _accentColor(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    switch (status) {
      case OperationalStatus.savedLocally:
        return dark ? AppColors.darkDraftInk : AppColors.muted;
      case OperationalStatus.waitingToUpload:
        return dark ? AppColors.darkWarnInk : AppColors.warn;
      case OperationalStatus.uploadFailed:
        return dark ? AppColors.darkBadInk : AppColors.bad;
      case OperationalStatus.rejected:
        return dark ? AppColors.darkBadInk : AppColors.bad;
      case OperationalStatus.held:
        return dark ? AppColors.darkWarnInk : AppColors.warn;
      case OperationalStatus.uploaded:
        return dark ? AppColors.darkBankInk : AppColors.bank;
      case OperationalStatus.pendingReview:
        return dark ? AppColors.darkWarnInk : AppColors.warn;
      case OperationalStatus.verified:
        return dark ? AppColors.darkOkInk : AppColors.ok;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final info = OperationalStatusInfo.fromStatus(status);
    final color = _accentColor(theme);
    final label = customLabel ?? info.label;

    final badge = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.15 : 0.08),
        borderRadius: AppRadii.badgeRadius,
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(info.icon, size: compact ? 12 : 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          if ((status == OperationalStatus.uploadFailed ||
                  status == OperationalStatus.rejected) &&
              onRetry != null) ...[
            const SizedBox(width: 6),
            InkWell(
              onTap: onRetry,
              child: Text(
                'Retry',
                style: TextStyle(
                  fontSize: compact ? 10 : 11,
                  fontWeight: FontWeight.w700,
                  color: color,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (!showExplanation) {
      return Semantics(
        label: 'Status: $label',
        child: badge,
      );
    }

    return Semantics(
      label: 'Status: $label. ${info.explanation}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          badge,
          const SizedBox(height: 4),
          Text(
            info.explanation,
            style: TextStyle(
              fontSize: 11,
              height: 1.3,
              color: dark ? AppColors.darkMuted : AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

