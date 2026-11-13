import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/restricted_access_view.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/kpi_card.dart';
import '../../core/theme/app_spacing.dart';

class AttendantSalaryLedgerScreen extends StatefulWidget {
  final VoidCallback onBack;

  const AttendantSalaryLedgerScreen({super.key, required this.onBack});

  @override
  State<AttendantSalaryLedgerScreen> createState() =>
      _AttendantSalaryLedgerScreenState();
}

class _AttendantSalaryLedgerScreenState
    extends State<AttendantSalaryLedgerScreen> {
  final state = StationAppState.instance;
  final _waiverReason = TextEditingController();
  int _selectedTab = 0; // 0 = Discrepancy Queue, 1 = Monthly Payroll Settlement
  String _selectedMonth = DateFormat('MMMM yyyy').format(DateTime.now());
  String _stationFilter = 'All';
  String _statusFilter = 'All';

  static const List<String> _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  List<String> get _recentMonths {
    final now = DateTime.now();
    final months = List.generate(7, (i) {
      final d = DateTime(now.year, now.month - i, 1);
      return '${_monthNames[d.month - 1]} ${d.year}';
    });
    if (!months.contains(_selectedMonth)) {
      months.insert(0, _selectedMonth);
    }
    return months;
  }

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _waiverReason.dispose();
    state.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _approveDeduction(SalaryAdjustment adj) async {
    final dialogDark = Theme.of(context).brightness == Brightness.dark;
    final dialogScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approve salary deduction?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${adj.attendantName} · ${adj.station}',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: dialogScheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Deduction: ${CurrencyFormatter.formatNaira(adj.amount.abs())}',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: dialogScheme.onSurface),
            ),
            Text(
              'Shift Reference: ${adj.shiftRef}',
              style:
                  TextStyle(fontSize: 13, color: dialogScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This amount will be deducted from the attendant\'s payroll once the monthly settlement is executed.',
              style:
                  TextStyle(fontSize: 12, color: dialogScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: dialogDark
                    ? AppColors.darkInput
                    : AppColors.tableHeaderSurface,
                borderRadius: AppRadii.controlRadius,
                border: Border.all(color: dialogScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(Icons.shield_outlined,
                      size: 15,
                      color: dialogDark
                          ? AppColors.darkBankInk
                          : AppColors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Dual-custody audit trail: Approved under Director authority and tied to the cashier verified shift ledger.',
                      style: TextStyle(
                          fontSize: 11, color: dialogScheme.onSurfaceVariant),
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
              backgroundColor: AppColors.ink,
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
            ),
            child:
                const Text('Approve Deduction', style: TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      state.approveSalaryDeduction(adj.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Could not approve deduction: $e'),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        content: Text(
          'Salary deduction of ${CurrencyFormatter.formatNaira(adj.amount.abs())} approved by Director for ${adj.attendantName}.',
        ),
      ),
    );
  }

  Future<void> _waiveShortage(SalaryAdjustment adj) async {
    _waiverReason.clear();
    final dialogDark = Theme.of(context).brightness == Brightness.dark;
    final dialogScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Waive discrepancy?'),
        content: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${adj.attendantName} · ${adj.station}',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: dialogScheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Variance: ${CurrencyFormatter.formatVariance(adj.amount)}',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: dialogScheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Waiving records the operational review decision permanently and removes this variance from payroll deductions.',
              style:
                  TextStyle(fontSize: 12, color: dialogScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            TextField(
                controller: _waiverReason,
                maxLength: 2000,
                decoration: const InputDecoration(
                    labelText: 'Reason for waiving this difference',
                    helperText:
                        'Required. Kept with the original decision in the audit trail.')),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: dialogDark
                    ? AppColors.darkInput
                    : AppColors.tableHeaderSurface,
                borderRadius: AppRadii.controlRadius,
                border: Border.all(color: dialogScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(Icons.shield_outlined,
                      size: 15,
                      color: dialogDark
                          ? AppColors.darkBankInk
                          : AppColors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Dual-custody audit trail: Operational waiver authorized by Director; recorded permanently in audit logs.',
                      style: TextStyle(
                          fontSize: 11, color: dialogScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ],
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ValueListenableBuilder<TextEditingValue>(
              valueListenable: _waiverReason,
              builder: (_, value, __) => ElevatedButton(
                    onPressed: value.text.trim().length < 3
                        ? null
                        : () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.ok,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(48, 48),
                    ),
                    child: const Text('Waive Shortfall',
                        style: TextStyle(fontSize: 13)),
                  )),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      state.waiveShortage(adj.id, reason: _waiverReason.text.trim());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Could not waive discrepancy: $e'),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.ok,
        behavior: SnackBarBehavior.floating,
        content: Text(
            'Discrepancy for ${adj.attendantName} waived upon operational review.'),
      ),
    );
  }

  void _confirmExecuteMonthlySettlement() {
    final dialogDark = Theme.of(context).brightness == Brightness.dark;
    final dialogScheme = Theme.of(context).colorScheme;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Execute $_selectedMonth Payroll Settlement?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This will finalize attendant payroll calculations for $_selectedMonth, automatically deducting all Director-approved forecourt shortages.',
              style: TextStyle(fontSize: 14),
            ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: dialogDark
                    ? AppColors.darkBadSurface
                    : AppColors.badSurface,
                borderRadius: AppRadii.cardRadius,
                border: Border.all(
                    color: dialogDark
                        ? AppColors.darkBadInk
                        : AppColors.lightCherry),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      color: dialogDark ? AppColors.darkBadInk : AppColors.bad,
                      size: 20),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Approved shortages will be marked as "Settled in Payroll" and net wages locked.',
                      style: TextStyle(
                          fontSize: 12,
                          color:
                              dialogDark ? AppColors.darkBadInk : AppColors.bad,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: dialogDark
                    ? AppColors.darkInput
                    : AppColors.tableHeaderSurface,
                borderRadius: AppRadii.controlRadius,
                border: Border.all(color: dialogScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(Icons.shield_outlined,
                      size: 16,
                      color: dialogDark
                          ? AppColors.darkBankInk
                          : AppColors.primary),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Dual-custody audit trail: Executing settlement finalizes payroll under Director authority (${state.currentUser.fullName}) and irreversibly commits net balances to accounting records.',
                      style: TextStyle(
                          fontSize: 11, color: dialogScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              final darkSettle = Theme.of(ctx).brightness == Brightness.dark;
              try {
                final results = state.processAllAttendantsPayroll(
                  monthYear: _selectedMonth,
                  settledBy: state.currentUser.displayName,
                );
                if (!mounted) return;
                if (results.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: darkSettle
                          ? AppColors.darkWarnSurface
                          : AppColors.warnSurface,
                      behavior: SnackBarBehavior.floating,
                      content: Text(
                        'No attendants with a configured base salary were settled — nothing was committed for $_selectedMonth.',
                        style: TextStyle(
                            color: darkSettle
                                ? AppColors.darkWarnInk
                                : AppColors.warnInk),
                      ),
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: AppColors.ok,
                      behavior: SnackBarBehavior.floating,
                      content: Text(
                          '$_selectedMonth payroll queued: ${results.length} attendant(s). Confirm synchronization before paying.'),
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: AppColors.bad,
                      behavior: SnackBarBehavior.floating,
                      content: Text('Settlement failed: $e'),
                    ),
                  );
                }
              }
            },
            child: const Text('Confirm & Execute Settlement',
                style: TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  void _copyPayrollCsv(List<_AttendantPayrollSummary> summaries) {
    final buffer = StringBuffer();
    buffer.writeln(
        'AJADICO ENERGY LIMITED - MONTHLY ATTENDANT PAYROLL & SHORTAGE DEDUCTIONS');
    buffer.writeln('Payroll Period,"$_selectedMonth"');
    buffer.writeln('Audited By,"${state.currentUser.displayName}"');
    buffer.writeln('');
    buffer.writeln(
        'Attendant Name,Station,Base Salary (NGN),Approved Shortages Deducted (NGN),Excesses Credited (NGN),Net Payable Wage (NGN),Carried Forward Deficit (NGN),Shortage Shifts Count,Status');

    for (var s in summaries) {
      buffer.writeln(
          '"${s.attendantName}","${s.station}",${s.baseSalary ?? 0},${s.approvedShortages},${s.approvedExcesses},${s.netPayable},${s.carriedDeficit},${s.shortfallShiftsCount},"${s.isSettled ? "Settled & Processed" : "Ready for Settlement"}"');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
            'Payroll Sheet CSV copied to clipboard! Paste directly into Microsoft Excel or Google Sheets.'),
        backgroundColor: AppColors.ok,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _copyPayrollSlips(List<_AttendantPayrollSummary> summaries) {
    final buffer = StringBuffer();
    buffer.writeln('====================================================');
    buffer.writeln(
        '   AJADICO ENERGY - ATTENDANT PAYROLL SLIPS ($_selectedMonth)   ');
    buffer.writeln('====================================================\n');

    for (var s in summaries) {
      buffer.writeln('ATTENDANT: ${s.attendantName} (${s.station})');
      buffer.writeln(
        '  Monthly Base Wage:           ${s.baseSalary == null ? 'Not set (awaiting Director)' : CurrencyFormatter.formatNaira(s.baseSalary!)}',
      );
      buffer.writeln(
          '  - Shortages Deducted:        ${CurrencyFormatter.formatNaira(s.approvedShortages)} (${s.shortfallShiftsCount} shifts)');
      if (s.approvedExcesses > 0) {
        buffer.writeln(
            '  + Excesses Credited:         ${CurrencyFormatter.formatNaira(s.approvedExcesses)}');
      }
      buffer.writeln('  --------------------------------------------------');
      buffer.writeln(
          '  NET SALARY PAYABLE:          ${CurrencyFormatter.formatNaira(s.netPayable)}');
      if (s.carriedDeficit > 0) {
        buffer.writeln(
            '  ! DEFICIT CARRIED FORWARD:   ${CurrencyFormatter.formatNaira(s.carriedDeficit)}');
      }
      buffer.writeln(
          '  Status:                      ${s.isSettled ? "Settled & Processed" : "Ready for Settlement"}\n');
    }
    buffer.writeln('====================================================');

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
            'Itemized attendant payslips copied to clipboard! Ready to print or dispatch.'),
        backgroundColor: AppColors.ink,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  List<_AttendantPayrollSummary> _computePayrollSummaries() {
    final Map<String, _AttendantPayrollSummary> summaryMap = {};

    // 1. Enrolled attendants in staff database
    final enrolledAttendants =
        state.staff.where((s) => s.role == UserRole.attendant);
    for (var att in enrolledAttendants) {
      final base = att.baseSalary > 0 ? att.baseSalary : null;
      summaryMap[att.id] = _AttendantPayrollSummary(
        attendantId: att.id,
        attendantName: att.displayName,
        station: att.stationName.isNotEmpty
            ? att.stationName
            : state.currentStationName,
        baseSalary: base,
      );
    }

    // 2. Scan salary adjustments
    for (var adj in state.salaryAdjustments) {
      if (DateFormat('MMMM yyyy').format(adj.recordedAt) != _selectedMonth ||
          adj.attendantId == null) continue;
      final key = adj.attendantId!;
      if (!summaryMap.containsKey(key)) {
        summaryMap[key] = _AttendantPayrollSummary(
          attendantId: key,
          attendantName: adj.attendantName,
          station:
              adj.station.isNotEmpty ? adj.station : state.currentStationName,
          baseSalary: null,
        );
      }

      final summary = summaryMap[key]!;
      final isApprovedDeduction = adj.status == 'Salary Deduction Approved' ||
          adj.status.contains('Settled in Payroll');

      if (isApprovedDeduction) {
        if (adj.amount < 0) {
          summary.approvedShortages += adj.amount.abs();
          summary.shortfallShiftsCount += 1;
        } else {
          summary.approvedExcesses += adj.amount;
        }
      }
    }

    // 3. Check if already settled in payroll settlements history
    for (var settlement in state.payrollSettlements) {
      if (settlement.monthYear == _selectedMonth) {
        final key = settlement.attendantId;
        if (summaryMap.containsKey(key)) {
          summaryMap[key]!.isSettled = true;
        }
      }
    }

    return summaryMap.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    if (state.currentUser.role != UserRole.director) {
      return _buildRestrictedAccess();
    }

    final adjustments = state.salaryAdjustments.where((adj) {
      if (_stationFilter != 'All' && adj.station != _stationFilter)
        return false;
      if (_statusFilter == 'Pending' && adj.status != 'Pending Review') {
        return false;
      }
      if (_statusFilter == 'Approved' &&
          adj.status != 'Salary Deduction Approved') {
        return false;
      }
      if (_statusFilter == 'Settled' &&
          !adj.status.contains('Settled in Payroll')) {
        return false;
      }
      return true;
    }).toList();
    final summaries = _computePayrollSummaries();

    final totalBasePayroll =
        summaries.fold(0.0, (sum, s) => sum + (s.baseSalary ?? 0.0));
    final totalShortagesDeducted =
        summaries.fold(0.0, (sum, s) => sum + s.approvedShortages);
    final totalNetPayable = summaries.fold(0.0, (sum, s) => sum + s.netPayable);
    final totalShortfallShifts =
        summaries.fold(0, (sum, s) => sum + s.shortfallShiftsCount);
    final allSettled =
        summaries.isNotEmpty && summaries.every((s) => s.isSettled);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final okTone = dark ? AppColors.darkOkInk : AppColors.ok;
    final badTone = dark ? AppColors.darkBadInk : AppColors.bad;

    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Pay and shift differences',
      guidance: const [
        'Review the shift and supporting records before deciding on a difference.',
        'Approve a deduction or waive it using the existing review controls.',
        'Check approved deductions against monthly pay before preparing payroll.'
      ],
      appBar: WorkspaceAppBar(
        context: context,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: widget.onBack,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pay and shift differences',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('Review differences and prepare monthly payroll',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Header with Tab Switcher
                LayoutBuilder(
                  builder: (context, constraints) {
                    final titleBlock = OperationalPageHeader(
                      eyebrow: 'PAY AND SHIFT DIFFERENCES',
                      title: _selectedTab == 0
                          ? 'Review shift differences'
                          : 'Prepare monthly pay',
                      description: _selectedTab == 0
                          ? 'Check each shift difference before approving a deduction or waiving it.'
                          : 'Compare monthly pay with approved deductions for shift shortages.',
                    );
                    final tabSwitch = SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(
                          value: 0,
                          icon: Icon(Icons.playlist_remove),
                          label: Text('Differences'),
                        ),
                        ButtonSegment(
                          value: 1,
                          icon: Icon(Icons.account_balance_wallet_outlined),
                          label: Text('Payroll'),
                        ),
                      ],
                      selected: {_selectedTab},
                      onSelectionChanged: (set) =>
                          setState(() => _selectedTab = set.first),
                    );

                    if (constraints.maxWidth < 700) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          titleBlock,
                          const SizedBox(height: AppSpacing.sm),
                          Align(
                              alignment: Alignment.centerLeft,
                              child: tabSwitch),
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: titleBlock),
                        const SizedBox(width: AppSpacing.md),
                        tabSwitch,
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),

                // Scope and Dual-Custody Audit Bar
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant),
                    borderRadius: AppRadii.cardRadius,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.shield_outlined,
                              size: 16, color: AppColors.primary),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              'Salary changes need review',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: scheme.onSurface),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Period: $_selectedMonth',
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Forecourt shift shortages are captured from pump readings, verified by station cashiers, and authorized or waived by the Director before monthly wage settlement.',
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // Station Filter
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              borderRadius: AppRadii.controlRadius,
                              border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                isExpanded: true,
                                value: _stationFilter,
                                isDense: true,
                                style: TextStyle(
                                    fontSize: 12, color: scheme.onSurface),
                                items: [
                                  const DropdownMenuItem(
                                      value: 'All',
                                      child: Text('All Stations')),
                                  if (state.currentStationName.isNotEmpty)
                                    DropdownMenuItem(
                                        value: state.currentStationName,
                                        child: Text(state.currentStationName)),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _stationFilter = val);
                                  }
                                },
                              ),
                            ),
                          ),
                          if (_selectedTab == 0) ...[
                            for (final status in [
                              'All',
                              'Pending',
                              'Approved',
                              'Settled'
                            ])
                              ChoiceChip(
                                label: Text(status,
                                    style: const TextStyle(fontSize: 11)),
                                selected: _statusFilter == status,
                                onSelected: (_) =>
                                    setState(() => _statusFilter = status),
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // =============================================================
                // TAB 0: SHIFT DISCREPANCY QUEUE (DIRECTOR INDIVIDUAL GOVERNANCE)
                // =============================================================
                if (_selectedTab == 0) ...[
                  if (adjustments.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(40),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(Icons.verified_outlined,
                                  size: 48, color: okTone),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                  'No Attendant Discrepancies Currently Recorded',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: scheme.onSurface)),
                              const SizedBox(height: 4),
                              Text(
                                  'No unresolved differences are recorded in the loaded scope.',
                                  style: TextStyle(
                                      color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ),
                    )
                  else ...[
                    ...adjustments.map((adj) {
                      final isShortage = adj.amount < 0;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Row(
                                      children: [
                                        Icon(Icons.person_outline,
                                            size: 20,
                                            color: scheme.onSurfaceVariant),
                                        const SizedBox(width: AppSpacing.xs),
                                        Expanded(
                                          child: Text(
                                            '${adj.attendantName} · ${adj.station}',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                                color: scheme.onSurface),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  StatusChip(
                                    label: isShortage
                                        ? 'Shortage ${CurrencyFormatter.formatNaira(adj.amount.abs())}'
                                        : 'Excess +${CurrencyFormatter.formatNaira(adj.amount)}',
                                    type:
                                        isShortage ? ChipType.bad : ChipType.ok,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text('Shift Reference: ${adj.shiftRef}',
                                  style: TextStyle(
                                      fontSize: 13,
                                      color: scheme.onSurfaceVariant)),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Text('Review status: ',
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: scheme.onSurfaceVariant)),
                                  Text(
                                    adj.status,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: adj.status ==
                                              'Salary Deduction Approved'
                                          ? badTone
                                          : (adj.status.contains('Settled')
                                              ? scheme.onSurface
                                              : (adj.status ==
                                                      'Waived by Director'
                                                  ? okTone
                                                  : (dark
                                                      ? AppColors.darkWarnInk
                                                      : AppColors.warn))),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (adj.status == 'Pending Review') ...[
                                    OutlinedButton(
                                      onPressed: () => _waiveShortage(adj),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(48, 48),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14),
                                      ),
                                      child: const Text('Waive Shortfall',
                                          style: TextStyle(fontSize: 13)),
                                    ),
                                    const SizedBox(width: 10),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.bad,
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size(48, 48),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14),
                                      ),
                                      onPressed: () => _approveDeduction(adj),
                                      child: const Text(
                                          'Approve Salary Deduction',
                                          style: TextStyle(fontSize: 13)),
                                    ),
                                  ] else ...[
                                    Text(
                                      '✓ Decision Recorded: ${adj.status}',
                                      style: TextStyle(
                                          color: scheme.onSurface,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ],

                // =============================================================
                // TAB 1: MONTHLY PAYROLL SETTLEMENT ENGINE (§4.7)
                // =============================================================
                if (_selectedTab == 1) ...[
                  // Control Bar & Month Selector
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 4),
                        decoration: BoxDecoration(
                          color: dark ? AppColors.darkCard : scheme.surface,
                          borderRadius: AppRadii.cardRadius,
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.calendar_month,
                                color: AppColors.primary, size: 18),
                            const SizedBox(width: AppSpacing.xs),
                            DropdownButton<String>(
                              value: _selectedMonth,
                              dropdownColor:
                                  dark ? AppColors.darkCard : scheme.surface,
                              items: _recentMonths
                                  .map(
                                    (m) => DropdownMenuItem(
                                      value: m,
                                      child: Text(
                                        'Payroll Cycle: $m',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: scheme.onSurface),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (m) {
                                if (m == null) return;
                                setState(() => _selectedMonth = m);
                              },
                              underline: const SizedBox.shrink(),
                              isDense: true,
                              icon: Icon(Icons.arrow_drop_down,
                                  color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.copy_all, size: 16),
                            label: const Text('Copy Payslips',
                                style: TextStyle(fontSize: 13)),
                            style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48)),
                            onPressed: () => _copyPayrollSlips(summaries),
                          ),
                          ElevatedButton.icon(
                            icon: const Icon(Icons.table_chart, size: 16),
                            label: const Text('Copy payroll CSV',
                                style: TextStyle(fontSize: 13)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.ok,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: () => _copyPayrollCsv(summaries),
                          ),
                          ElevatedButton.icon(
                            icon: Icon(
                                allSettled
                                    ? Icons.check_circle
                                    : Icons.payments,
                                size: 16),
                            label: Text(
                                allSettled
                                    ? 'Settled & Processed'
                                    : (summaries.isEmpty
                                        ? 'Nothing to Settle'
                                        : 'Execute Monthly Settlement'),
                                style: const TextStyle(fontSize: 13)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  allSettled ? AppColors.ok : AppColors.primary,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: (allSettled || summaries.isEmpty)
                                ? null
                                : _confirmExecuteMonthlySettlement,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // KPI Summary Cards
                  LayoutBuilder(
                    builder: (context, constraints) {
                      // Responsive columns: 4 on wide deskmats, 2 on tablets, 1 on phones.
                      final columns = constraints.maxWidth >= 650
                          ? 4
                          : (constraints.maxWidth >= 420 ? 2 : 1);
                      final itemWidth =
                          (constraints.maxWidth - 12 * (columns - 1)) / columns;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          KpiCard(
                              label: 'Total Base Wages',
                              value: CurrencyFormatter.formatNaira(
                                  totalBasePayroll),
                              width: itemWidth),
                          KpiCard(
                              label: 'Shortages Deducted',
                              value: CurrencyFormatter.formatVariance(
                                  -totalShortagesDeducted),
                              width: itemWidth,
                              tone: KpiTone.bad),
                          KpiCard(
                              label: 'Net Disbursable Payroll',
                              value: CurrencyFormatter.formatNaira(
                                  totalNetPayable),
                              width: itemWidth,
                              tone: KpiTone.ok),
                          KpiCard(
                              label: 'Shortfall Shifts Resolved',
                              value: '$totalShortfallShifts Shifts',
                              width: itemWidth,
                              tone: KpiTone.bank),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Payroll Calculation Breakdown Card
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
                                  'Attendant Wage & Deduction Calculation Ledger',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: scheme.onSurface),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              StatusChip(
                                label: allSettled
                                    ? 'Payroll Finalized'
                                    : 'Draft Settlement',
                                type: allSettled ? ChipType.ok : ChipType.draft,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Net Payable = Base Monthly Salary - Approved Shift Shortages. If shortages exceed base salary, remaining balance is carried forward.',
                            style: TextStyle(
                                fontSize: 13, color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (summaries.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 30),
                              child: Center(
                                child: Text(
                                    'No pump attendants enrolled in system.',
                                    style: TextStyle(
                                        color: scheme.onSurfaceVariant)),
                              ),
                            )
                          else
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingTextStyle: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: scheme.onSurface),
                                columns: [
                                  const DataColumn(label: Text('Attendant')),
                                  const DataColumn(label: Text('Station')),
                                  const DataColumn(
                                      label: Align(
                                          alignment: Alignment.centerRight,
                                          child: Text('Base Salary (₦)')),
                                      numeric: true),
                                  const DataColumn(
                                      label: Align(
                                          alignment: Alignment.centerRight,
                                          child:
                                              Text('Shortages Deducted (₦)')),
                                      numeric: true),
                                  const DataColumn(
                                      label: Align(
                                          alignment: Alignment.centerRight,
                                          child: Text('Net Payable Wage (₦)')),
                                      numeric: true),
                                  const DataColumn(
                                      label: Align(
                                          alignment: Alignment.centerRight,
                                          child: Text('Carried Deficit (₦)')),
                                      numeric: true),
                                  const DataColumn(
                                      label: Align(
                                          alignment: Alignment.centerRight,
                                          child: Text('Shortage Shifts')),
                                      numeric: true),
                                  const DataColumn(
                                      label: Text('Settlement Status')),
                                ],
                                rows: summaries.map((s) {
                                  return DataRow(
                                    cells: [
                                      DataCell(Text(s.attendantName,
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: scheme.onSurface))),
                                      DataCell(Text(s.station,
                                          style: TextStyle(
                                              color: scheme.onSurface))),
                                      DataCell(
                                        _numericCell(
                                          s.baseSalary == null
                                              ? Text(
                                                  'Not set — awaiting Director',
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      color: dark
                                                          ? AppColors
                                                              .darkWarnInk
                                                          : AppColors.warn),
                                                )
                                              : Text(
                                                  CurrencyFormatter.formatNaira(
                                                      s.baseSalary!),
                                                  style: TextStyle(
                                                      color: scheme.onSurface),
                                                ),
                                        ),
                                      ),
                                      DataCell(
                                        _numericCell(
                                          Text(
                                            s.approvedShortages > 0
                                                ? CurrencyFormatter
                                                    .formatVariance(
                                                        -s.approvedShortages)
                                                : CurrencyFormatter.formatNaira(
                                                    0),
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: s.approvedShortages > 0
                                                  ? badTone
                                                  : scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        _numericCell(
                                          s.baseSalary == null
                                              ? Text(
                                                  'Pending base salary',
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      color: scheme
                                                          .onSurfaceVariant),
                                                )
                                              : Text(
                                                  CurrencyFormatter.formatNaira(
                                                      s.netPayable),
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: okTone),
                                                ),
                                        ),
                                      ),
                                      DataCell(
                                        _numericCell(
                                          s.carriedDeficit > 0
                                              ? Text(
                                                  CurrencyFormatter.formatNaira(
                                                      s.carriedDeficit),
                                                  style:
                                                      TextStyle(color: badTone),
                                                )
                                              : Text('None',
                                                  style: TextStyle(
                                                      color: scheme
                                                          .onSurfaceVariant)),
                                        ),
                                      ),
                                      DataCell(
                                        _numericCell(
                                          Text(
                                              '${s.shortfallShiftsCount} shift(s)',
                                              style: TextStyle(
                                                  color:
                                                      scheme.onSurfaceVariant)),
                                        ),
                                      ),
                                      DataCell(StatusChip(
                                        label: !s.hasBaseSalary
                                            ? 'Awaiting Director'
                                            : (s.isSettled
                                                ? 'Settled'
                                                : 'Ready'),
                                        type: !s.hasBaseSalary
                                            ? ChipType.draft
                                            : (s.isSettled
                                                ? ChipType.ok
                                                : ChipType.warn),
                                      )),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),
                        ],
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

  Widget _numericCell(Widget child) {
    return Align(alignment: Alignment.centerRight, child: child);
  }

  Widget _buildRestrictedAccess() {
    return RestrictedAccessView(
      title: 'Pay and shift differences',
      onBack: widget.onBack,
    );
  }
}

class _AttendantPayrollSummary {
  final String attendantId;
  final String attendantName;
  final String station;

  /// null = monthly base salary has not been configured by the Director yet.
  final double? baseSalary;
  double approvedShortages = 0.0;
  double approvedExcesses = 0.0;
  int shortfallShiftsCount = 0;
  bool isSettled = false;

  _AttendantPayrollSummary({
    required this.attendantId,
    required this.attendantName,
    required this.station,
    required this.baseSalary,
  });

  bool get hasBaseSalary => baseSalary != null;

  double get netPayable {
    final diff = (baseSalary ?? 0.0) - approvedShortages + approvedExcesses;
    return diff > 0 ? diff : 0.0;
  }

  double get carriedDeficit {
    final diff = (baseSalary ?? 0.0) - approvedShortages + approvedExcesses;
    return diff < 0 ? diff.abs() : 0.0;
  }
}
