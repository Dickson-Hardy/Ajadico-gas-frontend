import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/operations_workspace.dart';
import '../../core/widgets/restricted_access_view.dart';
import '../../models/shift_adjustment.dart';
import '../../core/widgets/forecourt_tank_gauge.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/evidence_preview_dialog.dart';
import '../../models/station.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../manager/tank_changeover_dialog.dart';
import '../../core/theme/semantic_tones.dart';
import '../../core/theme/app_spacing.dart';

class CompanyReportsScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback? onOpenStationSetup;
  final VoidCallback? onOpenStaffManagement;
  final VoidCallback? onOpenExpenseEntry;
  final VoidCallback? onOpenCompanySetup;

  const CompanyReportsScreen({
    super.key,
    required this.onBack,
    this.onOpenStationSetup,
    this.onOpenStaffManagement,
    this.onOpenExpenseEntry,
    this.onOpenCompanySetup,
  });

  @override
  State<CompanyReportsScreen> createState() => _CompanyReportsScreenState();
}

class _CompanyReportsScreenState extends State<CompanyReportsScreen> {
  final state = StationAppState.instance;
  int _selectedView =
      0; // 0 = Overview & Stations, 1 = Flagged Issues, 2 = Financials, 3 = Fuel Stock

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    state.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _showReceiptPreview(BranchExpense expense) {
    EvidencePreviewDialog.show(context,
        title: '${expense.category} receipt', reference: expense.receiptUrl);
  }

  Future<void> _approveExpenseDialog(BranchExpense exp) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dlgScheme = Theme.of(ctx).colorScheme;
        final dlgDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          title: const Text('Approve Expense?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${exp.category} · ${CurrencyFormatter.formatNaira(exp.amount)}',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: dlgScheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(exp.description,
                  style: TextStyle(
                      fontSize: 13, color: dlgScheme.onSurfaceVariant)),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Approving locks this expense into the consolidated company ledger as Director-authorized.',
                style:
                    TextStyle(fontSize: 12, color: dlgScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(AppSpacing.xs),
                decoration: BoxDecoration(
                  color: dlgDark
                      ? AppColors.darkInput
                      : AppColors.tableHeaderSurface,
                  borderRadius: AppRadii.controlRadius,
                  border: Border.all(
                      color: dlgDark ? AppColors.darkLine : AppColors.border),
                ),
                child: Row(
                  children: [
                    Icon(Icons.shield_outlined,
                        size: 15,
                        color: dlgDark
                            ? AppColors.darkBankInk
                            : AppColors.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Dual-custody audit trail: Approved under Director authority (${state.currentUser.fullName}) and irreversibly committed to consolidated financial reports.',
                        style: TextStyle(
                            fontSize: 11, color: dlgScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.ok,
                foregroundColor: dlgScheme.onPrimary,
                minimumSize: const Size(48, 48),
              ),
              child: const Text('Approve', style: TextStyle(fontSize: 13)),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    try {
      if (!state.approveExpense(
          expenseId: exp.id, approverNotes: 'Director approval')) {
        throw StateError(
            'Approval not permitted by the current policy or record status.');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Approved ${CurrencyFormatter.formatNaira(exp.amount)} (${exp.category})'),
            backgroundColor: AppColors.ok,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to approve expense: $e'),
              backgroundColor: AppColors.bad),
        );
      }
    }
  }

  Future<void> _rejectExpenseDialog(BranchExpense exp) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final dlgScheme = Theme.of(ctx).colorScheme;
        final dlgDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final canSubmit = reasonCtrl.text.trim().isNotEmpty;
            return AlertDialog(
              title: const Text('Reject Expense?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${exp.category} · ${CurrencyFormatter.formatNaira(exp.amount)}',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: dlgScheme.onSurface),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(exp.description,
                      style: TextStyle(
                          fontSize: 13, color: dlgScheme.onSurfaceVariant)),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Rejection Reason *',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: dlgScheme.onSurface),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 3,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText:
                          'e.g. Missing original vendor receipt; resubmit with proof of purchase.',
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  if (!canSubmit)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'A reason is required before rejecting.',
                        style: TextStyle(
                            fontSize: 12, color: semanticBad(context)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: dlgDark
                          ? AppColors.darkInput
                          : AppColors.tableHeaderSurface,
                      borderRadius: AppRadii.controlRadius,
                      border: Border.all(
                          color:
                              dlgDark ? AppColors.darkLine : AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.shield_outlined,
                            size: 15,
                            color: dlgDark
                                ? AppColors.darkBankInk
                                : AppColors.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Dual-custody audit trail: Rejection recorded under Director authority (${state.currentUser.fullName}) and returned to branch expense outbox.',
                            style: TextStyle(
                                fontSize: 11,
                                color: dlgScheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                ElevatedButton(
                  onPressed: canSubmit
                      ? () => Navigator.pop(ctx, reasonCtrl.text.trim())
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.bad,
                    foregroundColor: dlgScheme.onPrimary,
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('Reject', style: TextStyle(fontSize: 13)),
                ),
              ],
            );
          },
        );
      },
    );
    reasonCtrl.dispose();

    if (reason == null || reason.isEmpty || !mounted) return;
    try {
      if (!state.rejectExpense(expenseId: exp.id, reason: reason)) {
        throw StateError(
            'Rejection not permitted by the current policy or record status.');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Rejected ${CurrencyFormatter.formatNaira(exp.amount)} — reason recorded.'),
            backgroundColor: AppColors.ink,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to reject expense: $e'),
              backgroundColor: AppColors.bad),
        );
      }
    }
  }

  Widget _buildRestrictedAccess() {
    return RestrictedAccessView(
      title: 'Company Consolidated Executive View',
      message:
          'Consolidated financials, expense approvals and storage oversight are limited to the Director role.',
      onBack: widget.onBack,
    );
  }

  DateTimeRange? _reportRange;

  bool _inPeriod(DateTime date) {
    final range = _reportRange;
    if (range == null) return true;
    final day = DateTime(date.year, date.month, date.day);
    return !day.isBefore(range.start) && !day.isAfter(range.end);
  }

  String _dateLabel(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  Future<void> _selectPeriod() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _reportRange,
      helpText: 'Select reporting period',
    );
    if (range != null && mounted) setState(() => _reportRange = range);
  }

  Widget _empty(String title, String description, {Widget? action}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      child: Column(children: [
        Icon(Icons.receipt_long_outlined,
            size: 30, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(height: AppSpacing.sm),
        Text(title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(description,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall),
        if (action != null) ...[const SizedBox(height: AppSpacing.md), action],
      ]),
    );
  }

  Widget _metricGrid(List<Widget> cards) =>
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 820
            ? 4
            : constraints.maxWidth >= 460
                ? 2
                : 1;
        final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: cards
                .map((card) => SizedBox(width: width, child: card))
                .toList());
      });

  Widget _expenseRow(BranchExpense expense) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(builder: (context, constraints) {
        final details =
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(expense.category,
              style:
                  const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 5),
          Text(expense.description,
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
          const SizedBox(height: 6),
          Text(
              '${expense.paymentSource} · ${expense.recordedBy} · ${_dateLabel(expense.recordedAt)}',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11)),
        ]);
        final actions = Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(CurrencyFormatter.formatNaira(expense.amount),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14)),
              if (expense.receiptUrl != null && expense.receiptUrl!.isNotEmpty)
                IconButton(
                    tooltip: 'View receipt',
                    onPressed: () => _showReceiptPreview(expense),
                    icon: const Icon(Icons.attach_file, size: 18)),
              if (expense.isPending) ...[
                OutlinedButton(
                    onPressed: () => _rejectExpenseDialog(expense),
                    child: const Text('Reject')),
                ElevatedButton(
                    onPressed: () => _approveExpenseDialog(expense),
                    child: const Text('Approve')),
              ] else
                Text(expense.status,
                    style: TextStyle(
                        fontSize: 11,
                        color: expense.isRejected
                            ? semanticBad(context)
                            : semanticOk(context))),
            ]);
        if (constraints.maxWidth < 760) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                details,
                const SizedBox(height: AppSpacing.sm),
                actions,
              ]);
        }
        return Row(children: [
          Expanded(child: details),
          const SizedBox(width: 18),
          actions
        ]);
      }),
    );
  }

  Widget _buildEmptyStationsView(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.local_gas_station_outlined,
                size: 38, color: colors.primary),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'No Stations Attached Yet',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              'The system database is clear. Attach your first station branch to start managing tanks, pumps, fuel prices, and shift operations.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (widget.onOpenStationSetup != null)
                FilledButton.icon(
                  onPressed: widget.onOpenStationSetup,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add First Station'),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.controlRadius),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                  ),
                ),
              if (widget.onOpenCompanySetup != null)
                OutlinedButton.icon(
                  onPressed: widget.onOpenCompanySetup,
                  icon: const Icon(Icons.checklist_rtl_outlined, size: 18),
                  label: const Text('Launch Onboarding Wizard'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.controlRadius),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStationCard(Station s, BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isSelected = state.currentStationId == s.id;
    final stationPendingExpenses =
        isSelected ? state.expenses.where((e) => e.isPending).length : 0;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: isSelected
            ? colors.primary.withValues(alpha: 0.04)
            : colors.surface,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(
          color: isSelected ? colors.primary : colors.outlineVariant,
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: AppRadii.controlRadius,
                ),
                child: Icon(Icons.storefront_outlined,
                    size: 20, color: colors.primary),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.name,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Code: ${s.code} · ${s.state ?? 'Station'}',
                      style: TextStyle(
                          fontSize: 12, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              StatusChip(
                label: s.isActive ? 'Active' : 'Inactive',
                type: s.isActive ? ChipType.ok : ChipType.warn,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Divider(height: 1, color: colors.outlineVariant),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.person_outline,
                      size: 15, color: colors.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text(
                    'Manager: ${s.managerName ?? 'Unassigned'}',
                    style:
                        TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
              if (s.phone != null && s.phone!.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.phone_outlined,
                        size: 15, color: colors.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(
                      s.phone!,
                      style: TextStyle(
                          fontSize: 12, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              if (stationPendingExpenses > 0)
                StatusChip(
                  label:
                      '$stationPendingExpenses pending expense${stationPendingExpenses > 1 ? 's' : ''}',
                  type: ChipType.warn,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              if (!isSelected)
                OutlinedButton.icon(
                  onPressed: () {
                    state.switchStation(s);
                  },
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text('View Station'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.controlRadius),
                  ),
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.1),
                    borderRadius: AppRadii.controlRadius,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.visibility_outlined,
                          size: 14, color: colors.primary),
                      const SizedBox(width: 6),
                      Text(
                        'Active Viewing Context',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.primary),
                      ),
                    ],
                  ),
                ),
              const Spacer(),
              if (widget.onOpenStationSetup != null)
                TextButton.icon(
                  onPressed: () {
                    state.switchStation(s);
                    widget.onOpenStationSetup?.call();
                  },
                  icon: const Icon(Icons.settings_outlined, size: 16),
                  label: const Text('Configure'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFlaggedIssuesBanner(
    BuildContext context, {
    required List<BranchExpense> pendingExpenses,
    required List<ShiftSubmission> unbalancedShifts,
    required List<LiveTankStock> lowTanks,
    required List<ShiftAdjustment> pendingAdjustments,
  }) {
    final colors = Theme.of(context).colorScheme;
    final totalIssues = pendingExpenses.length +
        unbalancedShifts.length +
        lowTanks.length +
        pendingAdjustments.length;

    if (totalIssues == 0) {
      return Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: AppRadii.cardRadius,
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline,
                size: 22, color: semanticOk(context)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'All Forecourt Operations Normal',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Zero flagged discrepancies, zero pending expense approvals, and all tank stock levels within normal tolerance.',
                    style:
                        TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: 0.25),
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: colors.error.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 22, color: colors.error),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      '$totalIssues Flagged Issue${totalIssues > 1 ? 's' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: colors.error,
                      ),
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: () => setState(() => _selectedView = 1),
                child: const Text('Review Issues'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (pendingExpenses.isNotEmpty)
                StatusChip(
                  label:
                      '${pendingExpenses.length} Expense${pendingExpenses.length > 1 ? 's' : ''} Awaiting Approval',
                  type: ChipType.warn,
                ),
              if (unbalancedShifts.isNotEmpty)
                StatusChip(
                  label:
                      '${unbalancedShifts.length} Shift Variance${unbalancedShifts.length > 1 ? 's' : ''}',
                  type: ChipType.bad,
                ),
              if (lowTanks.isNotEmpty)
                StatusChip(
                  label:
                      '${lowTanks.length} Low / Deficit Tank${lowTanks.length > 1 ? 's' : ''}',
                  type: ChipType.bad,
                ),
              if (pendingAdjustments.isNotEmpty)
                StatusChip(
                  label:
                      '${pendingAdjustments.length} Pump Adjustment${pendingAdjustments.length > 1 ? 's' : ''} Pending',
                  type: ChipType.warn,
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (state.currentUser.role != UserRole.director)
      return _buildRestrictedAccess();
    final colors = Theme.of(context).colorScheme;
    final submissions =
        state.submissions.where((s) => _inPeriod(s.submittedAt)).toList();
    final verified = submissions.where((s) => s.status == 'Verified').toList();
    final expenses =
        state.expenses.where((e) => _inPeriod(e.recordedAt)).toList();
    final revenue = verified.fold(0.0, (sum, s) => sum + s.expectedSalesValue);
    final expenseTotal = expenses.fold(0.0, (sum, e) => sum + e.amount);
    final pumpEntries =
        state.shiftAdjustments.where((e) => _inPeriod(e.createdAt)).toList();
    final pending = expenses.where((e) => e.isPending).toList();
    final tanks = state.tanks;
    final pmsStock = tanks
        .where((t) => t.product == 'PMS')
        .fold(0.0, (sum, t) => sum + t.physicalDip);
    final agoStock = tanks
        .where((t) => t.product == 'AGO')
        .fold(0.0, (sum, t) => sum + t.physicalDip);
    final attention =
        tanks.where((t) => t.isLowStock || state.dipCheckFlagged(t)).length;
    final periodLabel = _reportRange == null
        ? 'Loaded records'
        : '${_dateLabel(_reportRange!.start)} – ${_dateLabel(_reportRange!.end)}';

    final unbalancedShifts = submissions.where((s) => !s.isBalanced).toList();
    final lowTanks =
        tanks.where((t) => t.isLowStock || state.dipCheckFlagged(t)).toList();
    final pendingAdjustments = pumpEntries.where((p) => p.isPending).toList();
    final totalFlagged = pending.length +
        unbalancedShifts.length +
        lowTanks.length +
        pendingAdjustments.length;

    return OperationalFormScaffold(
      stationName: 'Company workspace',
      taskTitle: 'Company reports',
      guidance: const [
        'Choose the station and reporting period.',
        'Review sales, payments and items that need attention.',
        'Open the detailed records before making an adjustment or decision.'
      ],
      appBar: WorkspaceAppBar(
        context: context,
        automaticallyImplyLeading: false,
        leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onBack),
        title: const Text('Financial overview'),
        actions: [
          IconButton(
            tooltip: 'Refresh records',
            onPressed: state.isSyncingWithRemote
                ? null
                : () => state.syncWithSupabase(),
            icon: state.isSyncingWithRemote
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SingleChildScrollView(
        padding:
            EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 28),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1240),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              OperationalPageHeader(
                eyebrow: state.stations.isEmpty
                    ? 'COMPANY WORKSPACE'
                    : state.currentStationName,
                title: 'Company reports',
                description:
                    'Review station sales, payments and items that need attention.',
              ),
              Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final entry in <int, String>{
                        0: 'All Stations & Overview',
                        1: totalFlagged > 0
                            ? 'Flagged Issues ($totalFlagged)'
                            : 'Flagged Issues',
                        2: 'Financials',
                        3: 'Fuel stock',
                      }.entries)
                        ChoiceChip(
                            label: Text(entry.value),
                            selected: _selectedView == entry.key,
                            onSelected: (_) =>
                                setState(() => _selectedView = entry.key)),
                    ]),
                    OutlinedButton.icon(
                        onPressed: _selectPeriod,
                        icon: const Icon(Icons.date_range_outlined, size: 17),
                        label: Text(periodLabel)),
                    if (_reportRange != null)
                      TextButton(
                          onPressed: () => setState(() => _reportRange = null),
                          child: const Text('Clear dates')),
                    if (widget.onOpenExpenseEntry != null)
                      ElevatedButton.icon(
                          onPressed: widget.onOpenExpenseEntry,
                          icon: const Icon(Icons.add, size: 17),
                          label: const Text('Record expense')),
                    if (widget.onOpenStationSetup != null)
                      OutlinedButton.icon(
                          onPressed: widget.onOpenStationSetup,
                          icon:
                              const Icon(Icons.add_business_outlined, size: 17),
                          label: const Text('Station setup')),
                  ]),
              const SizedBox(height: AppSpacing.md),

              // Scope and Dual-Custody Audit Bar
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border.all(color: colors.outlineVariant),
                  borderRadius: AppRadii.cardRadius,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.shield_outlined,
                                size: 16, color: colors.primary),
                            const SizedBox(width: AppSpacing.xs),
                            Flexible(
                              child: Text(
                                'Company-wide view',
                                maxLines: 2,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: colors.onSurface),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Attached Stations: ${state.stations.length} · Context: ${state.currentStationName}',
                          style: TextStyle(
                              fontSize: 11, color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'All consolidated revenue, verified cash remittances, and operating expenses are tied to forecourt shift audits and Director approvals.',
                      style: TextStyle(
                          fontSize: 11, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              if (_selectedView == 0) ...[
                // Metric cards
                _metricGrid([
                  WorkspaceMetric(
                      label: 'Verified sales',
                      value: CurrencyFormatter.formatNaira(revenue),
                      detail: '${verified.length} verified submissions'),
                  WorkspaceMetric(
                      label: 'Recorded expenses',
                      value: CurrencyFormatter.formatNaira(expenseTotal +
                          pumpEntries
                              .where((e) => !e.isFuel)
                              .fold(0.0, (sum, e) => sum + e.amount)),
                      detail:
                          '${pending.length + pumpEntries.where((e) => !e.isFuel && e.isPending).length} awaiting approval'),
                  WorkspaceMetric(
                      label: 'Gross profit',
                      value: 'Unavailable',
                      detail: 'Fuel cost accounting required',
                      color: colors.onSurfaceVariant),
                  WorkspaceMetric(
                      label: 'Profit after expenses',
                      value: 'Unavailable',
                      detail: 'Stock and costs must be reconciled',
                      color: colors.onSurfaceVariant),
                ]),
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: AppRadii.cardRadius),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline,
                            size: 18, color: colors.onSurfaceVariant),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(
                                'Profit is unavailable until delivery costs and remaining stock are reconciled. Date filters apply to loaded records; these totals are not a complete company accounting statement.',
                                style: TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: colors.onSurfaceVariant))),
                      ]),
                ),
                const SizedBox(height: AppSpacing.lg),

                // Flagged Issues Alert Center Banner
                _buildFlaggedIssuesBanner(
                  context,
                  pendingExpenses: pending,
                  unbalancedShifts: unbalancedShifts,
                  lowTanks: lowTanks,
                  pendingAdjustments: pendingAdjustments,
                ),
                const SizedBox(height: AppSpacing.xl),

                // All Stations Matrix / Cards
                WorkspaceSection(
                  title: 'Attached Stations (${state.stations.length})',
                  subtitle:
                      'Live branch status, on-duty managers, and forecourt context',
                  action: widget.onOpenStationSetup != null
                      ? TextButton.icon(
                          onPressed: widget.onOpenStationSetup,
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add Station'),
                        )
                      : null,
                  child: state.stations.isEmpty
                      ? _buildEmptyStationsView(context)
                      : LayoutBuilder(builder: (ctx, constraints) {
                          final cols = constraints.maxWidth >= 720 ? 2 : 1;
                          final cardWidth =
                              (constraints.maxWidth - 12 * (cols - 1)) / cols;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: state.stations
                                .map((s) => SizedBox(
                                      width: cardWidth,
                                      child: _buildStationCard(s, context),
                                    ))
                                .toList(),
                          );
                        }),
                ),
                const SizedBox(height: AppSpacing.xl),

                // Shift Records
                WorkspaceSection(
                  title: 'Shift records',
                  subtitle:
                      '${submissions.length} records · ${state.currentStationName}',
                  child: submissions.isEmpty
                      ? _empty('No shift records in this view',
                          'Submitted shifts appear here with their verification status.')
                      : SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('ATTENDANT')),
                              DataColumn(label: Text('SHIFT / DATE')),
                              DataColumn(
                                  label: Text('SALES VALUE'), numeric: true),
                              DataColumn(
                                  label: Text('DIFFERENCE'), numeric: true),
                              DataColumn(label: Text('STATUS')),
                            ],
                            rows: submissions
                                .map((s) => DataRow(cells: [
                                      DataCell(Text(s.attendantName)),
                                      DataCell(Text(
                                          '${s.shiftType} · ${_dateLabel(s.submittedAt)}')),
                                      DataCell(Text(
                                          CurrencyFormatter.formatNaira(
                                              s.expectedSalesValue))),
                                      DataCell(Text(
                                          CurrencyFormatter.formatVariance(
                                              s.variance),
                                          style: TextStyle(
                                              color: s.isBalanced
                                                  ? colors.onSurface
                                                  : semanticBad(context)))),
                                      DataCell(StatusChip(
                                          label: s.status,
                                          type: s.status == 'Verified'
                                              ? ChipType.ok
                                              : s.status == 'Flagged Unresolved'
                                                  ? ChipType.bad
                                                  : ChipType.warn)),
                                    ]))
                                .toList(),
                          ),
                        ),
                ),
                const SizedBox(height: AppSpacing.xl),

                // Expenses Review
                WorkspaceSection(
                  title: 'Expense review',
                  subtitle:
                      '${pending.length} awaiting your decision · ${expenses.length} recorded',
                  child: expenses.isEmpty
                      ? _empty('No expenses in this view',
                          'Record a branch expense to start the approval trail.',
                          action: widget.onOpenExpenseEntry == null
                              ? null
                              : OutlinedButton.icon(
                                  onPressed: widget.onOpenExpenseEntry,
                                  icon: const Icon(Icons.add, size: 16),
                                  label: const Text('Record expense')))
                      : Column(children: [
                          for (var index = 0;
                              index < expenses.length;
                              index++) ...[
                            if (index > 0)
                              Divider(height: 1, color: colors.outlineVariant),
                            _expenseRow(expenses[index]),
                          ],
                        ]),
                ),
              ] else if (_selectedView == 1) ...[
                // DEDICATED FLAGGED ISSUES VIEW
                WorkspaceSection(
                  title: 'Flagged Issues & Audit Exceptions',
                  subtitle:
                      '$totalFlagged total items requiring operational attention',
                  child: totalFlagged == 0
                      ? _buildFlaggedIssuesBanner(
                          context,
                          pendingExpenses: pending,
                          unbalancedShifts: unbalancedShifts,
                          lowTanks: lowTanks,
                          pendingAdjustments: pendingAdjustments,
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (pending.isNotEmpty) ...[
                              Text(
                                  'Pending Expense Approvals (${pending.length})',
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              for (final exp in pending) ...[
                                _expenseRow(exp),
                                Divider(
                                    height: 1, color: colors.outlineVariant),
                              ],
                              const SizedBox(height: AppSpacing.xl),
                            ],
                            if (unbalancedShifts.isNotEmpty) ...[
                              Text(
                                  'Shift Variances & Discrepancies (${unbalancedShifts.length})',
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              for (final s in unbalancedShifts) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 8, horizontal: 12),
                                  child: Row(
                                    children: [
                                      Icon(Icons.warning_amber_rounded,
                                          color: colors.error, size: 20),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                            '${s.attendantName} · ${s.shiftType} (${_dateLabel(s.submittedAt)}) - Difference: ${CurrencyFormatter.formatVariance(s.variance)}'),
                                      ),
                                      StatusChip(
                                        label: s.status,
                                        type: ChipType.bad,
                                      ),
                                    ],
                                  ),
                                ),
                                Divider(
                                    height: 1, color: colors.outlineVariant),
                              ],
                              const SizedBox(height: AppSpacing.xl),
                            ],
                            if (lowTanks.isNotEmpty) ...[
                              Text(
                                  'Low Tank Stock & Deficits (${lowTanks.length})',
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              for (final t in lowTanks) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 8, horizontal: 12),
                                  child: Row(
                                    children: [
                                      Icon(Icons.storage_outlined,
                                          color: colors.error, size: 20),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                            'Tank ${t.code} (${t.product}): ${CurrencyFormatter.formatLitres(t.physicalDip)} of ${CurrencyFormatter.formatLitres(t.capacity)} remaining'),
                                      ),
                                      StatusChip(
                                        label: t.isLowStock
                                            ? 'Low Stock'
                                            : 'Recorded Deficit',
                                        type: ChipType.bad,
                                      ),
                                    ],
                                  ),
                                ),
                                Divider(
                                    height: 1, color: colors.outlineVariant),
                              ],
                            ],
                          ],
                        ),
                ),
              ] else if (_selectedView == 2) ...[
                // FINANCIALS DETAIL
                _metricGrid([
                  WorkspaceMetric(
                      label: 'Verified sales',
                      value: CurrencyFormatter.formatNaira(revenue),
                      detail: '${verified.length} verified submissions'),
                  WorkspaceMetric(
                      label: 'Recorded expenses',
                      value: CurrencyFormatter.formatNaira(expenseTotal),
                      detail: '${pending.length} awaiting approval'),
                  WorkspaceMetric(
                      label: 'Gross profit',
                      value: 'Unavailable',
                      detail: 'Fuel cost accounting required',
                      color: colors.onSurfaceVariant),
                  WorkspaceMetric(
                      label: 'Profit after expenses',
                      value: 'Unavailable',
                      detail: 'Stock and costs must be reconciled',
                      color: colors.onSurfaceVariant),
                ]),
                const SizedBox(height: AppSpacing.xl),
                WorkspaceSection(
                  title: 'Shift records',
                  subtitle:
                      '${submissions.length} records · ${state.currentStationName}',
                  child: submissions.isEmpty
                      ? _empty('No shift records in this view',
                          'Submitted shifts appear here with their verification status.')
                      : SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('ATTENDANT')),
                              DataColumn(label: Text('SHIFT / DATE')),
                              DataColumn(
                                  label: Text('SALES VALUE'), numeric: true),
                              DataColumn(
                                  label: Text('DIFFERENCE'), numeric: true),
                              DataColumn(label: Text('STATUS')),
                            ],
                            rows: submissions
                                .map((s) => DataRow(cells: [
                                      DataCell(Text(s.attendantName)),
                                      DataCell(Text(
                                          '${s.shiftType} · ${_dateLabel(s.submittedAt)}')),
                                      DataCell(Text(
                                          CurrencyFormatter.formatNaira(
                                              s.expectedSalesValue))),
                                      DataCell(Text(
                                          CurrencyFormatter.formatVariance(
                                              s.variance),
                                          style: TextStyle(
                                              color: s.isBalanced
                                                  ? colors.onSurface
                                                  : semanticBad(context)))),
                                      DataCell(StatusChip(
                                          label: s.status,
                                          type: s.status == 'Verified'
                                              ? ChipType.ok
                                              : s.status == 'Flagged Unresolved'
                                                  ? ChipType.bad
                                                  : ChipType.warn)),
                                    ]))
                                .toList(),
                          ),
                        ),
                ),
              ] else ...[
                // FUEL STOCK DETAIL
                Text('Latest loaded tank readings',
                    style: TextStyle(
                        fontSize: 12, color: colors.onSurfaceVariant)),
                const SizedBox(height: AppSpacing.sm),
                _metricGrid([
                  WorkspaceMetric(
                      label: 'Measured PMS stock',
                      value: CurrencyFormatter.formatLitres(pmsStock)),
                  WorkspaceMetric(
                      label: 'Measured AGO stock',
                      value: CurrencyFormatter.formatLitres(agoStock)),
                  WorkspaceMetric(
                      label: 'Available tank capacity',
                      value: CurrencyFormatter.formatLitres(tanks.fold(
                          0.0, (sum, t) => sum + t.capacity - t.physicalDip))),
                  WorkspaceMetric(
                      label: 'Tanks needing attention',
                      value: '$attention',
                      detail: 'Low stock or recorded deficit',
                      color: attention > 0
                          ? semanticWarn(context)
                          : colors.primary),
                ]),
                const SizedBox(height: AppSpacing.xl),
                WorkspaceSection(
                  title: 'Tank reconciliation',
                  subtitle:
                      'Calculated stock compared with the last loaded measurement',
                  action: state.hasInterlockedTanks && tanks.isNotEmpty
                      ? TextButton.icon(
                          onPressed: () =>
                              TankChangeoverDialog.show(context, state),
                          icon: const Icon(Icons.alt_route, size: 16),
                          label: const Text('Changeover'))
                      : null,
                  child: tanks.isEmpty
                      ? _empty('No tanks configured',
                          'Set up tanks and pumps in station configuration to monitor inventory.')
                      : Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(children: [
                            for (var i = 0; i < tanks.length; i++) ...[
                              if (i > 0)
                                Divider(
                                    height: AppSpacing.xl,
                                    color: colors.outlineVariant),
                              ForecourtTankGauge(
                                tankCode: tanks[i].code,
                                productName: tanks[i].product,
                                capacityLitres: tanks[i].capacity,
                                currentLitres: tanks[i].physicalDip,
                                calculatedStockLitres: tanks[i].bookStock,
                                lastDipTime: tanks[i].lastDipTime,
                              ),
                            ],
                          ]),
                        ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
