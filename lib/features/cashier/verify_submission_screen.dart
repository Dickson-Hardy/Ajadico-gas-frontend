import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operations_workspace.dart';
import '../../core/widgets/cash_submission_card.dart';
import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

import '../../core/navigation/shell_back_guard.dart';

import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_time_formatter.dart';

import '../../core/widgets/empty_state_view.dart';

import '../../core/widgets/priority_action_card.dart';

import '../../core/widgets/shift_adjustment_ledger.dart';

import '../../core/widgets/status_chip.dart';

import '../../core/widgets/evidence_preview_dialog.dart';

import '../../models/interim_cash_drop.dart';

import '../../models/pos_transaction.dart';

import '../../state/station_app_state.dart';

import '../../core/widgets/discard_changes_dialog.dart';

import '../../core/theme/semantic_tones.dart';

import '../../core/theme/app_spacing.dart';

import '../../core/widgets/operational_layout.dart';

enum SubmissionFilter {
  all,

  pendingVerification,

  largestVariance,

  missingEvidence,

  pendingDrops,

  failedSync,
}

enum SubmissionSort {
  newest,

  oldest,

  largestVariance,
}

class VerifySubmissionScreen extends StatefulWidget {
  final VoidCallback onBack;
  final bool showBackButton;

  final VoidCallback onVerified;

  final VoidCallback? onOpenExpenseEntry;

  const VerifySubmissionScreen({
    super.key,
    required this.onBack,
    this.showBackButton = true,
    required this.onVerified,
    this.onOpenExpenseEntry,
  });

  @override
  State<VerifySubmissionScreen> createState() => _VerifySubmissionScreenState();
}

class _VerifySubmissionScreenState extends State<VerifySubmissionScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;

  int _selectedSubmissionIndex = 0;

  SubmissionFilter _activeFilter = SubmissionFilter.all;

  SubmissionSort _activeSort = SubmissionSort.newest;

  bool _todayOnly = false;

  bool _cashChecked = false;

  bool _posCardChecked = false;

  bool _posTransferChecked = false;

  bool _bankTransferChecked = false;

  bool _creditChecked = false;

  int _currentEvidenceIndex = 0;

  final TextEditingController _commentController = TextEditingController();

  final FocusNode _remarkFocus = FocusNode();

  bool _showItemizedDrops = false;

  String _commentError = '';

  @override
  bool get hasUnsavedWork => _commentController.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();

    ShellBackGuard.register(this);

    state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    ShellBackGuard.unregister(this);

    state.removeListener(_onStateChanged);

    _commentController.dispose();

    _remarkFocus.dispose();

    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _onSubmissionChanged(int index) {
    if (index == _selectedSubmissionIndex) return;

    if (hasUnsavedWork) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Switch to another shift?'),
          content: const Text(
              'Your note belongs to this shift. Switching shifts will clear it.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);

                if (mounted) setState(() {});
              },
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Keep reviewing'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);

                _applySubmissionChange(index);
              },
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Switch shift'),
            ),
          ],
        ),
      );

      return;
    }

    _applySubmissionChange(index);
  }

  void _applySubmissionChange(int index) {
    setState(() {
      _selectedSubmissionIndex = index;

      _currentEvidenceIndex = 0;

      _showItemizedDrops = false;

      _commentError = '';

      _commentController.clear();

      _cashChecked = false;

      _posCardChecked = false;

      _posTransferChecked = false;

      _bankTransferChecked = false;

      _creditChecked = false;
    });
  }

  List<ShiftSubmission> _getFilteredSubmissions(
      List<ShiftSubmission> submissions) {
    final now = DateTime.now();
    var list = submissions.where((s) {
      if (_todayOnly) {
        final localSubmitted = s.submittedAt.toLocal();
        final isToday = localSubmitted.year == now.year &&
            localSubmitted.month == now.month &&
            localSubmitted.day == now.day;
        if (!isToday) return false;
      }
      switch (_activeFilter) {
        case SubmissionFilter.all:
          return true;

        case SubmissionFilter.pendingVerification:
          return s.status == 'Pending Verification';

        case SubmissionFilter.largestVariance:
          return s.variance.abs() >= 1.0;

        case SubmissionFilter.missingEvidence:
          final needsPhotos = (s.posCardDeclared > 0 ||
              s.posTransferDeclared > 0 ||
              s.bankTransferDeclared > 0);

          return needsPhotos && s.evidencePhotos.isEmpty;

        case SubmissionFilter.pendingDrops:
          return state.cashDrops.any((d) =>
              d.attendantId == s.attendantId &&
              d.shiftId == s.shiftId &&
              !d.isAcknowledged);

        case SubmissionFilter.failedSync:
          return s.status == 'Flagged Unresolved';
      }
    }).toList();

    switch (_activeSort) {
      case SubmissionSort.oldest:
        list.sort((a, b) => a.submittedAt.compareTo(b.submittedAt));

        break;

      case SubmissionSort.newest:
        list.sort((a, b) => b.submittedAt.compareTo(a.submittedAt));

        break;

      case SubmissionSort.largestVariance:
        list.sort((a, b) => b.variance.abs().compareTo(a.variance.abs()));

        break;
    }

    return list;
  }

  Widget _buildRecommendedActionCard(ShiftSubmission sub) {
    final pendingDropsForAttendant = state.cashDrops
        .where((d) =>
            d.attendantId == sub.attendantId &&
            d.shiftId == sub.shiftId &&
            !d.isAcknowledged)
        .toList();

    final needsEvidence = sub.posCardDeclared > 0 ||
        sub.posTransferDeclared > 0 ||
        sub.bankTransferDeclared > 0;

    final missingEvidence = needsEvidence && sub.evidencePhotos.isEmpty;

    final isShortage = sub.variance < -1.0;

    final isSurplus = sub.variance > 1.0;

    if (sub.status == 'Verified') {
      return const PriorityActionCard(
        status: PriorityCardStatus.completed,
        title: 'Handover verified',
        description:
            'The payments have been checked and the cash has been received. This handover is complete.',
        actionLabel: 'Verified in Safe',
      );
    }

    if (sub.status == 'Flagged Unresolved') {
      return PriorityActionCard(
        status: PriorityCardStatus.actionRequired,
        title: 'Shift Flagged Difference — Sent to Director',
        description:
            'A variance of ${CurrencyFormatter.formatVariance(sub.variance)} was unresolved by the cashier and routed to Director salary review.',
        actionLabel: 'Add a review note',
        onAction: _focusRemarks,
      );
    }

    if (pendingDropsForAttendant.isNotEmpty) {
      final pendingTotal =
          pendingDropsForAttendant.fold(0.0, (s, d) => s + d.amount);

      return PriorityActionCard(
        status: PriorityCardStatus.actionRequired,
        title:
            'Confirm ${pendingDropsForAttendant.length} earlier cash handover(s)',
        description:
            'Attendant has ${CurrencyFormatter.formatNaira(pendingTotal)} in pending mid-shift cash drops awaiting safe receipt. Confirm you received this cash before verifying this account.',
        actionLabel: 'View cash to confirm',
        onAction: () => setState(() => _showItemizedDrops = true),
      );
    }

    if (missingEvidence) {
      return PriorityActionCard(
        status: PriorityCardStatus.actionRequired,
        title: 'Payment evidence is missing',
        description:
            'POS or transfer payments were entered without receipt photos, so this account cannot be verified yet. Ask the attendant to attach the receipts to their handover, or write a note and save the shift as unresolved.',
        actionLabel: 'Write a note',
        onAction: _focusRemarks,
      );
    }

    if (isShortage) {
      return PriorityActionCard(
        status: PriorityCardStatus.actionRequired,
        title:
            'Action Required: Check the shortfall of ${CurrencyFormatter.formatVariance(sub.variance)}',
        description:
            'Total accounted value is less than metered dispenser sales. Document audit explanations in review notes below before verifying or flagging.',
        actionLabel: 'Add a review note',
        onAction: _focusRemarks,
      );
    }

    if (isSurplus) {
      return PriorityActionCard(
        status: PriorityCardStatus.actionRequired,
        title:
            'Action Required: Check the extra amount of ${CurrencyFormatter.formatVariance(sub.variance)}',
        description:
            'Total declared collections exceed metered expected sales by ${CurrencyFormatter.formatVariance(sub.variance)}. Verify money counts and record notes.',
        actionLabel: 'Add a review note',
        onAction: _focusRemarks,
      );
    }

    return PriorityActionCard(
      status: PriorityCardStatus.actionRequired,
      title: 'Check the payments and accept the handover',
      description:
          'The totals match. Check each payment section and confirm the cash you received.',
      actionLabel: 'Verify account',
      onAction: () => _verify(sub),
    );
  }

  Widget _buildReconciliationOverview(ShiftSubmission sub, bool isNarrow) {
    final theme = Theme.of(context);

    final colors = theme.colorScheme;

    final totalAccounted = sub.totalMoneyDeclared +
        sub.creditSalesDeclared +
        sub.approvedPumpExpenses;

    final variance = sub.variance;

    final isBalanced = variance.abs() < 1.0;

    final isShortage = variance < -1.0;

    final pendingDropsForAttendant = state.cashDrops
        .where((d) =>
            d.attendantId == sub.attendantId &&
            d.shiftId == sub.shiftId &&
            !d.isAcknowledged)
        .toList();

    final ackDropsForAttendant = state.cashDrops
        .where((d) => d.attendantId == sub.attendantId && d.isAcknowledged)
        .toList();

    final needsEvidence = sub.posCardDeclared > 0 ||
        sub.posTransferDeclared > 0 ||
        sub.bankTransferDeclared > 0;

    final evidenceStatus = !needsEvidence
        ? 'No slip needed'
        : (sub.evidencePhotos.isNotEmpty
            ? '${sub.evidencePhotos.length} slip(s) attached'
            : 'Missing slip photos');

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(Icons.receipt_long_outlined, size: 20),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          'Check the totals',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                StatusChip(
                  label: isBalanced
                      ? 'Balanced'
                      : (isShortage ? 'Shortfall' : 'Surplus'),
                  type: isBalanced
                      ? ChipType.ok
                      : (isShortage ? ChipType.bad : ChipType.warn),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              children: [
                _buildMetricBlock(
                  'Expected sales',
                  CurrencyFormatter.formatNaira(sub.expectedSalesValue),
                  'From meter readings',
                  colors.onSurface,
                ),
                _buildMetricBlock(
                  'Accounted for',
                  CurrencyFormatter.formatNaira(totalAccounted),
                  'Cash, POS, transfers, credit',
                  colors.primary,
                ),
                _buildMetricBlock(
                  'Difference',
                  CurrencyFormatter.formatVariance(variance),
                  isBalanced
                      ? 'Zero variance'
                      : (isShortage
                          ? 'Shortfall recorded'
                          : 'Surplus recorded'),
                  isBalanced
                      ? semanticOk(context)
                      : (isShortage
                          ? semanticBad(context)
                          : semanticWarn(context)),
                ),
                _buildMetricBlock(
                  'Payment evidence',
                  evidenceStatus,
                  needsEvidence && sub.evidencePhotos.isEmpty
                      ? 'Requires slip photos'
                      : 'Review the attached evidence',
                  needsEvidence && sub.evidencePhotos.isEmpty
                      ? semanticWarn(context)
                      : semanticOk(context),
                ),
                _buildMetricBlock(
                  'Earlier cash handovers',
                  '${ackDropsForAttendant.length} Accepted',
                  pendingDropsForAttendant.isNotEmpty
                      ? '${pendingDropsForAttendant.length} pending safe drop(s)'
                      : 'All drops in safe',
                  pendingDropsForAttendant.isNotEmpty
                      ? semanticWarn(context)
                      : semanticOk(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricBlock(
      String label, String value, String subtext, Color valueColor) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 140, maxWidth: 220),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtext,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterAndSortBar(List<ShiftSubmission> rawSubmissions) {
    final pendingCount =
        rawSubmissions.where((s) => s.status == 'Pending Verification').length;

    final varianceCount =
        rawSubmissions.where((s) => s.variance.abs() >= 1.0).length;

    final missingEvidenceCount = rawSubmissions.where((s) {
      final needs = (s.posCardDeclared > 0 ||
          s.posTransferDeclared > 0 ||
          s.bankTransferDeclared > 0);

      return needs && s.evidencePhotos.isEmpty;
    }).length;

    final pendingDropsCount = rawSubmissions.where((s) {
      return state.cashDrops.any((d) =>
          d.attendantId == s.attendantId &&
          d.shiftId == s.shiftId &&
          !d.isAcknowledged);
    }).length;

    final failedSyncCount =
        rawSubmissions.where((s) => s.status == 'Flagged Unresolved').length;

    final now = DateTime.now();
    final todayCount = rawSubmissions.where((s) {
      final local = s.submittedAt.toLocal();
      return local.year == now.year &&
          local.month == now.month &&
          local.day == now.day;
    }).length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilterChip(
                    selected: _todayOnly,
                    label: Text('Today ($todayCount)'),
                    onSelected: (_) => setState(() {
                      _todayOnly = !_todayOnly;
                      _selectedSubmissionIndex = 0;
                    }),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _buildFilterChip(
                    SubmissionFilter.all,
                    'All (${rawSubmissions.length})',
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _buildFilterChip(
                    SubmissionFilter.pendingVerification,
                    'Pending ($pendingCount)',
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _buildFilterChip(
                    SubmissionFilter.largestVariance,
                    'Variance ($varianceCount)',
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _buildFilterChip(
                    SubmissionFilter.missingEvidence,
                    'Missing Slips ($missingEvidenceCount)',
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _buildFilterChip(
                    SubmissionFilter.pendingDrops,
                    'Pending Drops ($pendingDropsCount)',
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  _buildFilterChip(
                    SubmissionFilter.failedSync,
                    'Flagged ($failedSyncCount)',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          PopupMenuButton<SubmissionSort>(
            tooltip: 'Sort Submissions',
            icon: const Icon(Icons.sort),
            initialValue: _activeSort,
            onSelected: (sort) => setState(() => _activeSort = sort),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: SubmissionSort.newest,
                child: Text('Newest First'),
              ),
              PopupMenuItem(
                value: SubmissionSort.oldest,
                child: Text('Oldest First'),
              ),
              PopupMenuItem(
                value: SubmissionSort.largestVariance,
                child: Text('Largest Variance'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(SubmissionFilter filter, String label) {
    final isSelected = _activeFilter == filter;

    return FilterChip(
      selected: isSelected,
      label: Text(label),
      onSelected: (_) => setState(() {
        _activeFilter = filter;

        _selectedSubmissionIndex = 0;
      }),
    );
  }

  bool get _allSectionsChecked =>
      _cashChecked &&
      _posCardChecked &&
      _posTransferChecked &&
      _bankTransferChecked &&
      _creditChecked;

  Future<void> _confirmDiscard(VoidCallback onDiscard) async {
    if (!hasUnsavedWork) {
      onDiscard();

      return;
    }

    final discard = await confirmDiscardChanges(
      context,
      title: 'Discard audit comment?',
      message:
          'Your review notes for this submission have not been used yet. Leaving now discards them.',
      confirmLabel: 'Leave',
    );

    if (discard) onDiscard();
  }

  void _focusRemarks() {
    if (!_remarkFocus.hasFocus) _remarkFocus.requestFocus();
  }

  void _verify(ShiftSubmission sub) {
    final blocker = state.verificationBlocker(sub, _commentController.text);

    if (blocker != null) {
      setState(() => _commentError = blocker);

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(blocker)));

      return;
    }

    if (!_allSectionsChecked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.warn,
          behavior: SnackBarBehavior.floating,
          content: Text(
              'Check off every section (cash, card, POS transfer, bank transfer, credit) before verifying.'),
        ),
      );

      return;
    }

    showDialog<void>(
      context: context,
      builder: (ctx) {
        final dlgScheme = Theme.of(ctx).colorScheme;

        return AlertDialog(
          title: const Text('Verify this shift submission?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${sub.attendantName} · ${sub.shiftType} Shift'),
              const SizedBox(height: AppSpacing.xs),
              Text(
                  'Declared physical cash: ${CurrencyFormatter.formatNaira(sub.cashDeclared)}'),
              const SizedBox(height: 6),
              Text(
                'Shift variance: ${CurrencyFormatter.formatVariance(sub.variance)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: sub.variance < 0
                      ? semanticBad(ctx)
                      : (sub.variance > 0
                          ? semanticOk(ctx)
                          : dlgScheme.onSurface),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'The declared cash will be accepted into the station safe and this submission will be closed.',
                style:
                    TextStyle(fontSize: 13, color: dlgScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);

                _performVerify(sub);
              },
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Verify & Accept'),
            ),
          ],
        );
      },
    );
  }

  void _performVerify(ShiftSubmission sub) {
    try {
      state.verifyShiftSubmission(
        submissionId: sub.id,
        cashierComment: sub.isBalanced && _commentController.text.trim().isEmpty
            ? 'Audited and verified against interim cash drops and POS printouts'
            : _commentController.text.trim(),
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.ok,
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Shift ${sub.id} verified! ${CurrencyFormatter.formatNaira(sub.cashDeclared)} recorded in station safe.',
          ),
        ),
      );

      widget.onVerified();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Could not verify this submission. Please retry.'),
          ),
        );
      }
    }
  }

  void _flagUnresolved(ShiftSubmission sub) {
    if (_commentController.text.trim().isEmpty) {
      setState(() => _commentError =
          'Explain why this submission is unresolved before flagging it.');

      return;
    }

    setState(() => _commentError = '');

    try {
      state.flagShiftUnresolved(
        submissionId: sub.id,
        cashierComment: _commentController.text.trim(),
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Shift flagged as unresolved! Shortfall of ${CurrencyFormatter.formatVariance(sub.variance)} routed to Director salary ledger.',
          ),
        ),
      );

      widget.onVerified();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Could not flag this submission. Please retry.'),
          ),
        );
      }
    }
  }

  PreferredSizeWidget? _buildAppBar({StatusChip? queueChip}) {
    if (OperationsWorkspace.isMainPage(context)) return null;
    return WorkspaceAppBar(
      context: context,
      toolbarHeight: 76,
      automaticallyImplyLeading: false,
      leading: widget.showBackButton
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Back',
              onPressed: () => _confirmDiscard(widget.onBack),
            )
          : null,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Verify shift accounts',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Text('${state.currentUser.displayName} · Cashier',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
      actions: [
        IconButton(
            tooltip: 'Refresh cash submissions',
            onPressed:
                state.isSyncingWithRemote ? null : state.syncWithSupabase,
            icon: const Icon(Icons.refresh)),
        if (!OperationsWorkspace.isMainPage(context))
          IconButton(
            icon: Icon(state.isDarkMode
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined),
            tooltip: state.isDarkMode ? 'Light mode' : 'Dark mode',
            onPressed: () => state.toggleTheme(),
          ),
        if (widget.onOpenExpenseEntry != null)
          IconButton(
            icon: const Icon(Icons.receipt_long),
            tooltip: 'Record an expense',
            onPressed: widget.onOpenExpenseEntry,
          ),
        if (queueChip != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            alignment: Alignment.center,
            child: queueChip,
          ),
      ],
    );
  }

  Widget _buildInlineShellHeader({
    StatusChip? queueChip,
    bool includeTitle = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (includeTitle)
            OperationalPageHeader(
              eyebrow: state.currentStationName,
              title: 'Verify shift accounts',
              description:
                  'Check each payment route and its evidence before accepting a handover.',
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (queueChip != null) queueChip,
              OutlinedButton.icon(
                onPressed:
                    state.isSyncingWithRemote ? null : state.syncWithSupabase,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh cash submissions'),
              ),
              if (widget.onOpenExpenseEntry != null)
                OutlinedButton.icon(
                  onPressed: widget.onOpenExpenseEntry,
                  icon: const Icon(Icons.receipt_long, size: 18),
                  label: const Text('Record an expense'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cashLoadWarning() => Card(
          child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(state.cashSubmissionsLoadError!),
          TextButton.icon(
              onPressed:
                  state.isSyncingWithRemote ? null : state.syncWithSupabase,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry cash submissions')),
        ]),
      ));

  @override
  Widget build(BuildContext context) {
    final submissions = state.submissions;

    final pendingDrops =
        state.cashDrops.where((d) => !d.isAcknowledged).toList();

    final acknowledgedDropsToday =
        state.cashDrops.where((d) => d.isAcknowledged).toList();

    // If no submissions are in queue, show the Live Cash Drops Hub

    if (submissions.isEmpty) {
      final pendingCount = pendingDrops.length;

      return Scaffold(
        appBar: _buildAppBar(
          queueChip: pendingCount > 0
              ? StatusChip(label: '$pendingCount pending', type: ChipType.warn)
              : null,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 950),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (OperationsWorkspace.isMainPage(context))
                    _buildInlineShellHeader(
                      queueChip: pendingCount > 0
                          ? StatusChip(
                              label: '$pendingCount pending',
                              type: ChipType.warn)
                          : null,
                    ),
                  if (state.cashSubmissionsLoadError != null)
                    _cashLoadWarning(),

                  // Pending Cash Drops Banner

                  if (state.shiftAdjustments.isNotEmpty) ...[
                    Text('Pump expenses & non-sale fuel',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: AppSpacing.sm),
                    ShiftAdjustmentLedger(
                        entries: state.shiftAdjustments, review: true),
                  ],

                  if (pendingDrops.isNotEmpty) ...[
                    _buildPendingDropsBanner(pendingDrops),
                    const SizedBox(height: AppSpacing.lg),
                  ],

                  // Queue Empty Info Card

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? AppColors.darkCard
                          : AppColors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppColors.darkLine
                            : AppColors.line,
                      ),
                    ),
                    child: EmptyStateView(
                      icon: Icons.checklist_rtl_rounded,
                      title: 'No handovers to review yet',
                      message:
                          'Attendants currently dispensing fuel on the forecourt have not yet submitted their shift closures. Intra-shift cash drops can be received and acknowledged above at any time.',
                      iconColor: semanticOk(context),
                    ),
                  ),

                  const SizedBox(height: AppSpacing.xl),

                  // Today's Acknowledged Cash Drops Log

                  if (acknowledgedDropsToday.isNotEmpty) ...[
                    Text(
                      'Today\'s Acknowledged Mid-Shift Drops',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface),
                    ),
                    const SizedBox(height: 10),
                    ...acknowledgedDropsToday
                        .map((drop) => _buildAcknowledgedDropTile(drop)),
                  ],

                  if (state.posTransactions.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Today\'s Mid-Shift POS & Transfer Slips (${state.posTransactions.length})',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface),
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          children: state.posTransactions
                              .map((tx) => _buildPosSlipAuditItem(tx))
                              .toList(),
                        ),
                      ),
                    ),
                  ],

                  if (state.creditSalesRecords.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Today\'s Credit Sales (${state.creditSalesRecords.length})',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface),
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          children: state.creditSalesRecords
                              .map((c) => _buildCreditSaleAuditItem(c))
                              .toList(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final filtered = _getFilteredSubmissions(submissions);

    if (filtered.isEmpty) {
      return Scaffold(
        appBar: _buildAppBar(
          queueChip: StatusChip(
            label:
                '${submissions.where((s) => s.status == "Pending Verification").length} Pending',
            type: ChipType.warn,
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 950),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (OperationsWorkspace.isMainPage(context))
                    _buildInlineShellHeader(
                      queueChip: StatusChip(
                        label:
                            '${submissions.where((s) => s.status == "Pending Verification").length} Pending',
                        type: ChipType.warn,
                      ),
                    ),
                  if (pendingDrops.isNotEmpty) ...[
                    _buildPendingDropsBanner(pendingDrops),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  _buildFilterAndSortBar(submissions),
                  const SizedBox(height: AppSpacing.xl),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? AppColors.darkCard
                          : AppColors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppColors.darkLine
                            : AppColors.line,
                      ),
                    ),
                    child: EmptyStateView(
                      icon: Icons.filter_alt_off_outlined,
                      title: 'No handovers match this filter',
                      message:
                          'No submissions in queue match the selected queue filter. Select "All" to view all shift submissions.',
                      iconColor: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final currentIndex = _selectedSubmissionIndex < filtered.length
        ? _selectedSubmissionIndex
        : 0;

    final sub = filtered[currentIndex];

    return Scaffold(
      appBar: _buildAppBar(
        queueChip: StatusChip(
          label:
              '${submissions.where((s) => s.status == "Pending Verification").length} Pending',
          type: ChipType.warn,
        ),
      ),
      body: LayoutBuilder(builder: (context, viewport) {
        final wide = viewport.maxWidth >= 1100;

        final review = SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OperationalPageHeader(
                      eyebrow: state.currentStationName,
                      title: 'Verify shift accounts',
                      description:
                          'Check each payment route and its evidence before accepting a handover.'),
                  if (OperationsWorkspace.isMainPage(context))
                    _buildInlineShellHeader(
                      includeTitle: false,
                      queueChip: StatusChip(
                        label:
                            '${submissions.where((s) => s.status == "Pending Verification").length} Pending',
                        type: ChipType.warn,
                      ),
                    ),

                  if (state.cashSubmissionsLoadError != null)
                    _cashLoadWarning(),

                  // Top Pending Drops Banner if any attendant has pending drops

                  if (pendingDrops.isNotEmpty) ...[
                    _buildPendingDropsBanner(pendingDrops),
                    const SizedBox(height: AppSpacing.md),
                  ],

                  // Queue Filter & Sort Controls (TASK-012)

                  _buildFilterAndSortBar(submissions),

                  // Submission Selector if multiple in filtered list

                  if (filtered.length > 1 && !wide) ...[
                    Row(
                      children: [
                        const Text('Choose a shift:',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: DropdownButton<int>(
                            value: currentIndex,
                            isExpanded: true,
                            selectedItemBuilder: (context) => filtered
                                .map(
                                  (s) => Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      '${s.attendantName} (${s.shiftType}) - Expected: ${CurrencyFormatter.formatNaira(s.expectedSalesValue)} [${s.status}]',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            items: filtered.asMap().entries.map((entry) {
                              final idx = entry.key;

                              final s = entry.value;

                              return DropdownMenuItem(
                                value: idx,
                                child: Text(
                                  '${s.attendantName} (${s.shiftType}) - Expected: ${CurrencyFormatter.formatNaira(s.expectedSalesValue)} [${s.status}]',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                _onSubmissionChanged(val);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],

                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 700;

                      final header = Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              '${sub.attendantName} · ${sub.shiftType} shift',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          StatusChip(
                            label: sub.status,
                            type: sub.status == 'Verified'
                                ? ChipType.ok
                                : (sub.status == 'Flagged Unresolved'
                                    ? ChipType.bad
                                    : ChipType.warn),
                          ),
                        ],
                      );

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          isNarrow
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${sub.attendantName} · ${sub.shiftType} shift',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    StatusChip(
                                      label: sub.status,
                                      type: sub.status == 'Verified'
                                          ? ChipType.ok
                                          : (sub.status == 'Flagged Unresolved'
                                              ? ChipType.bad
                                              : ChipType.warn),
                                    ),
                                  ],
                                )
                              : header,

                          const SizedBox(height: 4),

                          Text(
                            'Count earlier and final cash handovers. Check POS and transfer receipts against the amounts entered.',
                            style: TextStyle(
                                fontSize: 14,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                          ),

                          const SizedBox(height: AppSpacing.sm),

                          // Leading Recommended Action Card (REQ-001, TASK-011)

                          _buildRecommendedActionCard(sub),

                          const SizedBox(height: 14),

                          // Leading Check the totals (REQ-004, TASK-011)

                          _buildReconciliationOverview(sub, isNarrow),

                          const SizedBox(height: AppSpacing.md),

                          _buildAuditColumns(sub, isNarrow),

                          const SizedBox(height: AppSpacing.sm),

                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '5. Pump expenses & non-sale fuel',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                      'Approved pump expenses: ${CurrencyFormatter.formatNaira(sub.approvedPumpExpenses)}'),
                                  Text(
                                      'Approved non-sale fuel: ${CurrencyFormatter.formatNaira(sub.approvedNonSaleFuel)}'),
                                  const SizedBox(height: AppSpacing.xs),
                                  ShiftAdjustmentLedger(
                                      entries: state.adjustmentsForShift(
                                          sub.shiftId, sub.attendantId)),
                                ],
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
          ),
        );

        if (!wide) return review;

        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
              width: 260, child: _buildReviewQueue(filtered, currentIndex)),
          const VerticalDivider(width: 1),
          Expanded(child: review),
        ]);
      }),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? AppColors.darkCard
              : AppColors.background,
          border: Border(
            top: BorderSide(
              color: Theme.of(context).brightness == Brightness.dark
                  ? AppColors.darkLine
                  : AppColors.border,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final verificationReason =
                  state.verificationBlocker(sub, _commentController.text);
              final verifyBtn = Tooltip(
                  message: verificationReason ??
                      'Check each payment section before verifying.',
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.check),
                    onPressed:
                        verificationReason != null ? null : () => _verify(sub),
                    style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 48)),
                    label: Text(sub.status == 'Verified'
                        ? 'Already verified'
                        : 'Verify account'),
                  ));

              // Secondary, outlined: flagging must never outweigh verifying.
              final flagTone =
                  Theme.of(context).brightness == Brightness.dark
                      ? AppColors.darkBadInk
                      : AppColors.bad;
              final flagBtn = OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: flagTone,
                  side: BorderSide(color: flagTone),
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(Icons.flag),
                onPressed: sub.status == 'Verified'
                    ? null
                    : () => _flagUnresolved(sub),
                label: const Text('Save as unresolved'),
              );

              final backBtn = OutlinedButton(
                onPressed: () => _confirmDiscard(widget.onBack),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Back'),
              );

              if (constraints.maxWidth < 420) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    verifyBtn,
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        Expanded(child: flagBtn),
                        if (widget.showBackButton) ...[
                          const SizedBox(width: AppSpacing.xs),
                          backBtn,
                        ],
                      ],
                    ),
                  ],
                );
              } else if (constraints.maxWidth < 620) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    verifyBtn,
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        Expanded(child: flagBtn),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(child: backBtn),
                      ],
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(flex: 2, child: verifyBtn),
                  const SizedBox(width: 10),
                  Expanded(child: flagBtn),
                  const SizedBox(width: 10),
                  Expanded(child: backBtn),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildReviewQueue(List<ShiftSubmission> entries, int selected) {
    final colors = Theme.of(context).colorScheme;

    return Material(
        color: colors.surface,
        child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
            children: [
              Text('Shift accounts (${entries.length})',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Choose an account to review.',
                  style:
                      TextStyle(color: colors.onSurfaceVariant, fontSize: 13)),
              const SizedBox(height: 20),
              for (var index = 0; index < entries.length; index++) ...[
                ListTile(
                    key: ValueKey('review-queue-$index'),
                    selected: index == selected,
                    selectedTileColor: colors.primary.withValues(alpha: .08),
                    selectedColor: colors.onSurface,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    title: Text(entries[index].attendantName,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${entries[index].shiftType} · ${entries[index].status}\n${formatDateAndTime(entries[index].submittedAt)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: index == selected
                        ? Icon(Icons.chevron_right, color: colors.primary)
                        : null,
                    onTap: () => _onSubmissionChanged(index)),
                const Divider(height: 12),
              ],
            ]));
  }

  Widget _buildAuditColumns(ShiftSubmission sub, bool isNarrow) {
    final colors = Theme.of(context).colorScheme;

    final dark = Theme.of(context).brightness == Brightness.dark;

    final subDrops = sub.cashDrops.isNotEmpty
        ? sub.cashDrops
        : state.cashDrops
            .where((d) =>
                d.attendantId == sub.attendantId &&
                (d.shiftId == null || d.shiftId == sub.shiftId))
            .toList();

    final ackDrops = subDrops.where((d) => d.isAcknowledged).toList();

    final ackDropsTotal = ackDrops.fold(0.0, (sum, d) => sum + d.amount);

    final finalCashInHand = sub.finalCashHandover > 0
        ? sub.finalCashHandover
        : (sub.cashDeclared >= ackDropsTotal
            ? sub.cashDeclared - ackDropsTotal
            : sub.cashDeclared);

    final subPosTransactions = sub.posTransactions.isNotEmpty
        ? sub.posTransactions
        : state.posTransactions
            .where((p) =>
                p.attendantId == sub.attendantId &&
                (p.shiftId == null || p.shiftId == sub.shiftId))
            .toList();

    final cardTxs = subPosTransactions
        .where((p) => p.paymentChannel == 'pos_card')
        .toList();

    final posTransferTxs = subPosTransactions
        .where((p) => p.paymentChannel == 'pos_transfer')
        .toList();

    final bankTransferTxs = subPosTransactions
        .where((p) => p.paymentChannel == 'bank_transfer')
        .toList();

    final subCreditSales = state.creditSalesRecords
        .where((c) =>
            (c.shiftId != null && c.shiftId == sub.shiftId) ||
            (c.shiftId == null && c.attendantId == sub.attendantId))
        .toList();

    final leftColumn = Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '1. Meter readings breakdown',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colors.onSurface),
            ),

            const SizedBox(height: 10),

            if (sub.nozzles.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Pump readings not synced for this submission',
                  style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                      fontStyle: FontStyle.italic),
                ),
              )
            else
              ...sub.nozzles.map((n) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final label = Text(
                        '${n.label} (${n.productName})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      );
                      final reading = Text(
                        '${CurrencyFormatter.formatLitres(n.openingReading)} → ${CurrencyFormatter.formatLitres(n.closingReading ?? n.openingReading)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      );
                      if (constraints.maxWidth < 320) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label,
                            const SizedBox(height: 2),
                            reading,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: label),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(child: reading),
                        ],
                      );
                    },
                  ),
                );
              }).toList(),

            const Divider(color: AppColors.line),

            Row(
              children: [
                const Expanded(
                  child: Text('Target Expected sales',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  CurrencyFormatter.formatNaira(sub.expectedSalesValue),
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface),
                ),
              ],
            ),

            const SizedBox(height: AppSpacing.md),

            Text(
              '2. Check off physical money & proof',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colors.onSurface),
            ),

            const SizedBox(height: AppSpacing.xs),

            // Cash Tile with Itemized Interim Drops Sub-Card

            _buildCheckTile(
              'Physical Drawer Cash',
              sub.cashDeclared,
              _cashChecked,
              (v) => setState(() => _cashChecked = v!),
            ),

            // Sub-breakdown of cash: Drops + Final Handover

            Container(
              margin: EdgeInsets.only(left: isNarrow ? 12 : 36, bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: dark ? AppColors.darkInput : AppColors.lightBackground,
                borderRadius: AppRadii.controlRadius,
                border: Border.all(
                    color: dark ? AppColors.darkLine : AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '• Intra-Shift Sweeps (${ackDrops.length} drops):',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: colors.onSurfaceVariant),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        CurrencyFormatter.formatNaira(ackDropsTotal),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: semanticOk(context)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '• Final Cash Handover at Close:',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: colors.onSurfaceVariant),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        CurrencyFormatter.formatNaira(finalCashInHand),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: colors.onSurface),
                      ),
                    ],
                  ),
                  if (ackDrops.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    InkWell(
                      onTap: () => setState(
                          () => _showItemizedDrops = !_showItemizedDrops),
                      borderRadius: AppRadii.controlRadius,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 14, horizontal: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _showItemizedDrops
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 18,
                              color: AppColors.brandPrimary,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                _showItemizedDrops
                                    ? 'Hide itemized drop log'
                                    : 'View itemized drop log',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.brandPrimary,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showItemizedDrops) ...[
                      const SizedBox(height: 2),
                      ...ackDrops.map((d) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '  - ${formatClockTime(d.createdAt)} (${d.notes ?? "Sweep"}):',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  CurrencyFormatter.formatNaira(d.amount),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          )),
                    ],
                  ],
                ],
              ),
            ),

            _buildCheckTile(
              'POS Card Swipes (${cardTxs.length} slips)',
              sub.posCardDeclared,
              _posCardChecked,
              (v) => setState(() => _posCardChecked = v!),
            ),

            _buildCheckTile(
              'POS Terminal Transfer (${posTransferTxs.length} slips)',
              sub.posTransferDeclared,
              _posTransferChecked,
              (v) => setState(() => _posTransferChecked = v!),
            ),

            _buildCheckTile(
              'Company Bank Direct Transfer (${bankTransferTxs.length} slips)',
              sub.bankTransferDeclared,
              _bankTransferChecked,
              (v) => setState(() => _bankTransferChecked = v!),
            ),

            _buildCheckTile(
              'Credit Sales on signed requisition (${subCreditSales.length} records)',
              sub.creditSalesDeclared,
              _creditChecked,
              (v) => setState(() => _creditChecked = v!),
            ),

            if (subCreditSales.isNotEmpty)
              Container(
                margin: EdgeInsets.only(left: isNarrow ? 12 : 36, bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: dark ? AppColors.darkInput : AppColors.lightBackground,
                  borderRadius: AppRadii.controlRadius,
                  border: Border.all(
                      color: dark ? AppColors.darkLine : AppColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: subCreditSales
                      .map((c) => _buildCreditSaleAuditItem(c))
                      .toList(),
                ),
              ),

            if (!_allSectionsChecked) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(Icons.info_outline,
                      size: 16, color: semanticWarn(context)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Check off every section above before verifying this shift.',
                      style: TextStyle(
                          fontSize: 12,
                          color: semanticWarn(context),
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ],

            const Divider(color: AppColors.line),

            Row(
              children: [
                const Expanded(
                  child: Text('Difference',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  CurrencyFormatter.formatVariance(sub.variance),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: sub.variance < 0
                        ? semanticBad(context)
                        : (sub.variance > 0
                            ? semanticOk(context)
                            : (dark ? AppColors.darkMuted : AppColors.muted)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final rightColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 3. In-Shift Digital POS Slips Audit

        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '3. In-Shift POS & Transfer Slips',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: colors.onSurface),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color:
                            dark ? AppColors.darkInput : AppColors.background,
                        borderRadius: AppRadii.cardRadius,
                        border: Border.all(
                            color: dark ? AppColors.darkLine : AppColors.line),
                      ),
                      child: Text(
                        '${subPosTransactions.length} slips',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: colors.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                if (subPosTransactions.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: dark ? AppColors.darkInput : AppColors.background,
                      borderRadius: AppRadii.cardRadius,
                      border: Border.all(
                          color: dark ? AppColors.darkLine : AppColors.line),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline,
                            size: 20, color: colors.onSurfaceVariant),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'No individual POS slips logged in-between sales for this shift. Check physical thermal roll printouts.',
                            style: TextStyle(
                                fontSize: 12, color: colors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: subPosTransactions.length,
                      separatorBuilder: (_, __) => Divider(
                          height: 8,
                          color: dark ? AppColors.darkLine : AppColors.line),
                      itemBuilder: (context, idx) {
                        final tx = subPosTransactions[idx];

                        return _buildPosSlipAuditItem(tx);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),

        const SizedBox(height: AppSpacing.md),

        // 4. Uploaded Evidence Slips & Comments

        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '4. Uploaded evidence slips',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface),
                ),
                const SizedBox(height: 10),
                Container(
                  constraints: const BoxConstraints(minHeight: 140),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: sub.evidencePhotos.isEmpty
                        ? (dark
                            ? AppColors.darkBadSurface
                            : AppColors.badSurface)
                        : (dark ? AppColors.darkInput : AppColors.background),
                    borderRadius: AppRadii.cardRadius,
                    border: Border.all(
                      color: sub.evidencePhotos.isEmpty
                          ? semanticBad(context)
                          : (dark ? AppColors.darkLine : AppColors.line),
                    ),
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            sub.evidencePhotos.isEmpty
                                ? Icons.warning_amber_rounded
                                : Icons.receipt_long,
                            size: 36,
                            color: sub.evidencePhotos.isEmpty
                                ? semanticBad(context)
                                : (dark
                                    ? AppColors.darkBankInk
                                    : AppColors.bank),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            sub.evidencePhotos.isNotEmpty
                                ? sub.evidencePhotos[_currentEvidenceIndex %
                                    sub.evidencePhotos.length]
                                : 'No evidence photo uploaded by the attendant',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: colors.onSurface),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            sub.evidencePhotos.isEmpty
                                ? 'Ask the attendant for the POS printouts before verifying'
                                : 'Proof ${_currentEvidenceIndex + 1} of ${sub.evidencePhotos.length}',
                            style: TextStyle(
                                fontSize: 12, color: colors.onSurfaceVariant),
                          ),
                          if (sub.evidencePhotos.isNotEmpty)
                            TextButton.icon(
                                onPressed: () => EvidencePreviewDialog.show(
                                    context,
                                    title: 'Remittance evidence',
                                    reference: sub.evidencePhotos[
                                        _currentEvidenceIndex %
                                            sub.evidencePhotos.length]),
                                icon: const Icon(Icons.image_outlined),
                                label: const Text('View evidence')),
                        ],
                      ),
                    ),
                  ),
                ),
                if (sub.evidencePhotos.length > 1) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _currentEvidenceIndex > 0
                              ? () => setState(() => _currentEvidenceIndex--)
                              : null,
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48)),
                          child: const Text('Previous'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _currentEvidenceIndex <
                                  sub.evidencePhotos.length - 1
                              ? () => setState(() => _currentEvidenceIndex++)
                              : null,
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48)),
                          child: const Text('Next'),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Text('Review note',
                    style: TextStyle(
                        fontSize: 13, color: colors.onSurfaceVariant)),
                const SizedBox(height: 4),
                TextField(
                  controller: _commentController,
                  focusNode: _remarkFocus,
                  onChanged: (_) => setState(() => _commentError = ''),
                  decoration: InputDecoration(
                    hintText: 'Explain any missing evidence or difference...',
                    errorText: _commentError.isEmpty ? null : _commentError,
                    errorMaxLines: 2,
                  ),
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    if (isNarrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          leftColumn,
          const SizedBox(height: AppSpacing.md),
          rightColumn,
        ],
      );
    }

    return Flex(
      direction: Axis.horizontal,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 6, child: leftColumn),
        const SizedBox(width: AppSpacing.md),
        Expanded(flex: 5, child: rightColumn),
      ],
    );
  }

  /// Banner showing pending mid-shift cash drops with one-tap cashier acknowledgement

  Widget _buildPendingDropsBanner(List<InterimCashDrop> pendingDrops) {
    final bannerDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bannerDark ? AppColors.darkWarnSurface : AppColors.warnSurface,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: semanticWarn(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt, color: semanticWarn(context), size: 22),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Cash submitted - awaiting confirmation (${pendingDrops.length})',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Theme.of(context).colorScheme.onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Count the cash received from each attendant, then confirm the amount below.',
            style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          for (final drop in pendingDrops)
            CashSubmissionCard(drop: drop, allowReview: true),
        ],
      ),
    );
  }

  /// Tile showing an acknowledged cash drop

  Widget _buildAcknowledgedDropTile(InterimCashDrop drop) =>
      CashSubmissionCard(drop: drop);

  /// List item displaying a single logged POS card / transfer transaction

  Widget _buildPosSlipAuditItem(PosTransaction tx) {
    final itemDark = Theme.of(context).brightness == Brightness.dark;

    IconData icon;

    Color iconColor;

    switch (tx.paymentChannel) {
      case 'pos_card':
        icon = Icons.credit_card;

        iconColor = itemDark ? AppColors.darkOkInk : AppColors.brandPrimary;

        break;

      case 'pos_transfer':
        icon = Icons.phonelink_ring;

        iconColor = semanticWarn(context);

        break;

      case 'bank_transfer':
        icon = Icons.account_balance;

        iconColor = itemDark ? AppColors.darkBankInk : AppColors.bank;

        break;

      default:
        icon = Icons.payment;

        iconColor = itemDark ? AppColors.darkOkInk : AppColors.brandPrimary;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        tx.channelDisplayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      CurrencyFormatter.formatNaira(tx.amount),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: semanticOk(context)),
                    ),
                  ],
                ),
                Text(
                  '${tx.terminalName ?? "POS"} • Ref: ${tx.referenceNumber ?? "N/A"}${tx.customerVehicle != null ? " • Plate: ${tx.customerVehicle}" : ""} • ${formatClockTime(tx.createdAt)}',
                  style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCreditSaleAuditItem(ShiftCreditSaleRecord sale) {
    final colors = Theme.of(context).colorScheme;
    final pumpLabel = (sale.pumpName != null && sale.pumpName!.isNotEmpty)
        ? sale.pumpName!
        : 'Pump ${sale.nozzleNumber}';
    final details = [
      pumpLabel,
      CurrencyFormatter.formatLitres(sale.litres),
      if (sale.vehiclePlate.trim().isNotEmpty) 'Plate: ${sale.vehiclePlate}',
      if (sale.driverName.trim().isNotEmpty) 'Driver: ${sale.driverName}',
      formatClockTime(sale.recordedAt),
    ].join(' • ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(Icons.assignment_ind_outlined,
              size: 18, color: colors.primary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        sale.customerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: colors.onSurface),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      CurrencyFormatter.formatNaira(sale.amount),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: colors.onSurface),
                    ),
                  ],
                ),
                Text(
                  details,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCheckTile(String label, double amount, bool isChecked,
      ValueChanged<bool?> onChanged) {
    return CheckboxListTile(
      value: isChecked,
      onChanged: onChanged,
      contentPadding: EdgeInsets.zero,
      dense: false,
      title: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 14, color: Theme.of(context).colorScheme.onSurface),
      ),
      secondary: Text(
        CurrencyFormatter.formatNaira(amount),
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
      ),
      controlAffinity: ListTileControlAffinity.leading,
    );
  }
}
