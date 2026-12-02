import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operations_workspace.dart';
import 'tank_connections_dialog.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/executive_hero_card.dart';
import '../../core/widgets/forecourt_charts.dart';
import '../../core/widgets/forecourt_tank_gauge.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/evidence_preview_dialog.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/shift_adjustment_ledger.dart';
import '../cashier/bank_deposit_dialog.dart';
import '../reports/shift_summary_export_dialog.dart';
import 'tank_changeover_dialog.dart';
import '../../core/utils/date_time_formatter.dart';
import '../../core/widgets/kpi_card.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/offline/offline_sync_service.dart';

class ManagerDashboardScreen extends StatefulWidget {
  final VoidCallback onOpenVerificationQueue;
  final VoidCallback onOpenCashCount;
  final VoidCallback onOpenCreditCustomers;
  final VoidCallback? onOpenTankDip;
  final VoidCallback? onOpenFuelDelivery;
  final VoidCallback? onOpenStaffManagement;
  final VoidCallback? onOpenExpenseEntry;
  final VoidCallback onLogout;

  const ManagerDashboardScreen({
    super.key,
    required this.onOpenVerificationQueue,
    required this.onOpenCashCount,
    required this.onOpenCreditCustomers,
    this.onOpenTankDip,
    this.onOpenFuelDelivery,
    this.onOpenStaffManagement,
    this.onOpenExpenseEntry,
    required this.onLogout,
  });

  @override
  State<ManagerDashboardScreen> createState() => _ManagerDashboardScreenState();
}

class _ManagerDashboardScreenState extends State<ManagerDashboardScreen> {
  final state = StationAppState.instance;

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

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'You will be returned to the PIN sign-in screen. Any unsubmitted entries will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Stay Signed In'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              widget.onLogout();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.bad,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
  }

  void _openBankDepositDialog(double availableCash) {
    if (!state.currentUser.canActAsCashier) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Ask the director to enable cashier access for your manager account.')));
      return;
    }
    showDialog(
      context: context,
      builder: (context) => BankDepositDialog(
        availableCash: availableCash,
        onDepositRecorded: () => setState(() {}),
      ),
    );
  }

  void _showReceiptPreview(BranchExpense expense) {
    EvidencePreviewDialog.show(context,
        title: 'Expense receipt', reference: expense.receiptUrl);
  }

  void _confirmApproveExpense(BranchExpense expense) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approve Expense Disbursal?'),
        content: Text(
          'Confirm approval of ${CurrencyFormatter.formatNaira(expense.amount)} for "${expense.description}". This will formalize the deduction from the safe cash drawer.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              final approved = state.approveExpense(
                  expenseId: expense.id,
                  approverNotes: state.currentUser.displayName);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(approved
                      ? 'Approval recorded locally. Check synchronization status.'
                      : 'Approval not permitted. Refresh the record and policy.'),
                  backgroundColor: approved ? AppColors.ok : AppColors.bad,
                ),
              );
            },
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.ok,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48)),
            child: const Text('Confirm Approval'),
          ),
        ],
      ),
    );
  }

  void _confirmRejectExpense(BranchExpense expense) {
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final dialog = showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Expense Disbursal?'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rejecting ${CurrencyFormatter.formatNaira(expense.amount)} for "${expense.description}". The physical safe balance will not deduct this amount and the disbursing cashier must reconcile the difference.',
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: reasonController,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'A rejection reason is required.'
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Rejection Reason',
                  hintText: 'e.g. Unapproved petty purchase, invalid receipt',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Cancel')),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: reasonController,
            builder: (context, value, _) {
              final canReject = value.text.trim().isNotEmpty;
              return ElevatedButton(
                onPressed: !canReject
                    ? null
                    : () {
                        if (formKey.currentState?.validate() != true) return;
                        final reason = value.text.trim();
                        Navigator.pop(ctx);
                        final rejected = state.rejectExpense(
                            expenseId: expense.id, reason: reason);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(rejected
                                ? 'Rejection recorded locally. Check synchronization status.'
                                : 'Rejection not permitted. Refresh the record and policy.'),
                            backgroundColor: AppColors.bad,
                          ),
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.bad,
                  foregroundColor: Colors.white,
                  disabledForegroundColor: Colors.white.withValues(alpha: 0.7),
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('Reject Expense'),
              );
            },
          ),
        ],
      ),
    );
    dialog.whenComplete(reasonController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    // Dynamic KPI Aggregation strictly from live state
    double pmsSold = 0.0;
    double agoSold = 0.0;
    for (var n in state.nozzles) {
      if (n.productName == 'PMS') pmsSold += n.litresSold;
      if (n.productName == 'AGO') agoSold += n.litresSold;
    }

    final totalSalesValue =
        state.submissions.fold(0.0, (s, sub) => s + sub.expectedSalesValue);
    final totalCreditGiven =
        state.creditCustomers.fold(0.0, (s, c) => s + c.outstanding);
    final totalExpenses = state.expenses.fold(0.0, (s, e) => s + e.amount) +
        state.shiftAdjustments
            .where((e) => !e.isFuel && e.status != 'rejected')
            .fold(0.0, (s, e) => s + e.amount);
    final totalDepositsPending = state.deposits
        .where((d) => !d.isConfirmed)
        .fold(0.0, (s, d) => s + d.amount);

    final pendingVerifications = state.submissions
        .where((s) => s.status == 'Pending Verification')
        .length;
    final unresolvedDifferences = state.submissions
            .where((s) => s.status == 'Flagged Unresolved')
            .length +
        state.salaryAdjustments
            .where((a) => a.status == 'Pending Review')
            .length;

    final darkMode = Theme.of(context).brightness == Brightness.dark;
    final compactHeader = MediaQuery.sizeOf(context).width < 600;
    final insideShell = OperationsWorkspace.isMainPage(context);

    return Scaffold(
      appBar: insideShell
          ? null
          : WorkspaceAppBar(
        context: context,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Station workspace',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
                '${state.currentUser.displayName} · ${state.currentStationName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
        actions: compactHeader
            ? [
                if (!insideShell)
                  IconButton(
                    icon: Icon(state.isDarkMode
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined),
                    tooltip: state.isDarkMode ? 'Light mode' : 'Dark mode',
                    onPressed: () => state.toggleTheme(),
                  ),
                PopupMenuButton<String>(
                  tooltip: 'More workspace actions',
                  onSelected: (value) {
                    switch (value) {
                      case 'staff':
                        widget.onOpenStaffManagement?.call();
                      case 'expenses':
                        widget.onOpenExpenseEntry?.call();
                      case 'summary':
                        ShiftSummaryExportDialog.show(context);
                      case 'credit':
                        widget.onOpenCreditCustomers();
                      case 'logout':
                        _confirmLogout();
                    }
                  },
                  itemBuilder: (context) => [
                    if (widget.onOpenStaffManagement != null)
                      const PopupMenuItem(
                        value: 'staff',
                        child: ListTile(
                          leading: Icon(Icons.badge_outlined),
                          title: Text('Staff'),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                        ),
                      ),
                    if (widget.onOpenExpenseEntry != null)
                      const PopupMenuItem(
                        value: 'expenses',
                        child: ListTile(
                          leading: Icon(Icons.receipt_long),
                          title: Text('Station expenses'),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                        ),
                      ),
                    const PopupMenuItem(
                      value: 'summary',
                      child: ListTile(
                        leading: Icon(Icons.print_outlined),
                        title: Text('Copy Shift Summary'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'credit',
                      child: ListTile(
                        leading: Icon(Icons.people_outline),
                        title: Text('Credit Customers'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                    if (!insideShell)
                      const PopupMenuItem(
                        value: 'logout',
                        child: ListTile(
                          leading: Icon(Icons.logout),
                          title: Text('Log out'),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                        ),
                      ),
                  ],
                ),
              ]
            : [
                if (!insideShell)
                  IconButton(
                    icon: Icon(state.isDarkMode
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined),
                    tooltip: state.isDarkMode ? 'Light mode' : 'Dark mode',
                    onPressed: () => state.toggleTheme(),
                  ),
                if (widget.onOpenStaffManagement != null)
                  IconButton(
                    icon: const Icon(Icons.badge_outlined),
                    tooltip: 'Staff',
                    onPressed: widget.onOpenStaffManagement,
                  ),
                if (widget.onOpenExpenseEntry != null)
                  IconButton(
                    icon: const Icon(Icons.receipt_long),
                    tooltip: 'Station expenses',
                    onPressed: widget.onOpenExpenseEntry,
                  ),
                IconButton(
                  icon: const Icon(Icons.print_outlined),
                  tooltip: 'Copy Shift Summary',
                  onPressed: () => ShiftSummaryExportDialog.show(context),
                ),
                IconButton(
                  icon: const Icon(Icons.people_outline),
                  tooltip: 'Credit Customers',
                  onPressed: widget.onOpenCreditCustomers,
                ),
                if (!insideShell)
                  IconButton(
                    icon: const Icon(Icons.logout),
                    tooltip: 'Log out',
                    onPressed: _confirmLogout,
                  ),
              ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OperationalPageHeader(
                    eyebrow: state.currentStationName,
                    title: 'Station overview',
                    description:
                        'Review handovers, check stock and follow up on items that need attention.'),
                if (insideShell) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (widget.onOpenStaffManagement != null)
                          OutlinedButton.icon(
                            onPressed: widget.onOpenStaffManagement,
                            icon: const Icon(Icons.badge_outlined, size: 18),
                            label: const Text('Staff'),
                          ),
                        if (widget.onOpenExpenseEntry != null)
                          OutlinedButton.icon(
                            onPressed: widget.onOpenExpenseEntry,
                            icon: const Icon(Icons.receipt_long, size: 18),
                            label: const Text('Station expenses'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ShiftSummaryExportDialog.show(context),
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('Copy Shift Summary'),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onOpenCreditCustomers,
                          icon: const Icon(Icons.people_outline, size: 18),
                          label: const Text('Credit Customers'),
                        ),
                      ],
                    ),
                  ),
                ],
                _buildScopeAndFreshnessBar(),
                const SizedBox(height: 20),
                // 1. Exception-First: Needs attention Card
                _buildNeedsAttentionSection(
                  pendingVerifications: pendingVerifications,
                  unresolvedDifferences: unresolvedDifferences,
                  totalDepositsPending: totalDepositsPending,
                ),

                const SizedBox(height: AppSpacing.md),

                _buildStockSnapshot(),
                const SizedBox(height: 8),
                // 2. Station tasks
                _buildActionQueuesSection(
                  pendingVerifications: pendingVerifications,
                ),

                const SizedBox(height: AppSpacing.md),

                // 4. Pending Expense Approvals (Immediate action queue)
                if (state.pendingExpenses.isNotEmpty) ...[
                  _buildPendingExpensesCard(),
                  const SizedBox(height: AppSpacing.md),
                ],

                // 5. Shift Adjustments Ledger (if any)
                if (state.shiftAdjustments.isNotEmpty) ...[
                  Text('Shift expenses, pump test & company use',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: AppSpacing.sm),
                  ShiftAdjustmentLedger(
                      entries: state.shiftAdjustments, review: true),
                  const SizedBox(height: AppSpacing.md),
                ],

                // 6. Executive Hero Card: Key Metrics Overview
                ExecutiveHeroCard(
                  totalRevenue: totalSalesValue,
                  pmsLitres: pmsSold,
                  agoLitres: agoSold,
                  safeCashBalance: state.totalCountedCash > 0
                      ? state.totalCountedCash
                      : state.expectedClosingCash,
                  netVariance:
                      state.submissions.fold(0.0, (s, sub) => s + sub.variance),
                  pendingAuditCount: pendingVerifications,
                  stationName: state.currentStationName,
                  onDepositPressed: () => _openBankDepositDialog(
                    state.totalCountedCash > 0
                        ? state.totalCountedCash
                        : state.expectedClosingCash,
                  ),
                  onAuditPressed: state.currentUser.canActAsCashier
                      ? widget.onOpenVerificationQueue
                      : null,
                  onExportPressed: () => ShiftSummaryExportDialog.show(context),
                ),

                const SizedBox(height: AppSpacing.lg),

                // 7. 7-Day Forecourt Throughput & Sales Trend Sparkline Chart
                const Forecourt7DaySalesChart(),

                const SizedBox(height: AppSpacing.lg),

                // 3. Operational Dials Title & Submissions Status
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'Sales, cash & balances',
                      style: AppTypography.title(
                        fontSize: 18,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppColors.darkInk
                            : AppColors.ink,
                      ),
                    ),
                    StatusChip(
                      label: pendingVerifications > 0
                          ? '$pendingVerifications Submissions Need Audit'
                          : 'Up to date',
                      type: pendingVerifications > 0
                          ? ChipType.warn
                          : ChipType.ok,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),

                // KPI Metric Tiles
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final columns = width >= 800 ? 3 : (width >= 460 ? 2 : 1);
                    final itemWidth = (width - 12 * (columns - 1)) / columns;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        KpiCard(
                            label: 'PMS Sold',
                            value: CurrencyFormatter.formatLitres(pmsSold),
                            width: itemWidth),
                        KpiCard(
                            label: 'AGO Sold',
                            value: CurrencyFormatter.formatLitres(agoSold),
                            width: itemWidth),
                        KpiCard(
                            label: 'Sales Value',
                            value:
                                CurrencyFormatter.formatNaira(totalSalesValue),
                            width: itemWidth,
                            tone: KpiTone.ok),
                        KpiCard(
                            label: 'Customer debt',
                            value:
                                CurrencyFormatter.formatNaira(totalCreditGiven),
                            width: itemWidth),
                        KpiCard(
                            label: 'Expenses',
                            value: CurrencyFormatter.formatNaira(totalExpenses),
                            width: itemWidth),
                        KpiCard(
                            label: 'Deposits to confirm',
                            value: CurrencyFormatter.formatNaira(
                                totalDepositsPending),
                            width: itemWidth,
                            tone: KpiTone.bank),
                      ],
                    );
                  },
                ),

                const SizedBox(height: AppSpacing.lg),

                // Graphical Tanks and fuel Real-Time Levels
                LayoutBuilder(
                  builder: (context, constraints) {
                    final darkUst =
                        Theme.of(context).brightness == Brightness.dark;
                    final title = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tank details',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: darkUst ? AppColors.darkInk : AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'View each tank’s last measurement, calculated stock and remaining space.',
                          style: TextStyle(
                              fontSize: 13,
                              color: darkUst
                                  ? AppColors.darkMuted
                                  : AppColors.muted),
                        ),
                      ],
                    );
                    final actions = <Widget>[
                      if (state.hasInterlockedTanks)
                        ElevatedButton.icon(
                          onPressed: () =>
                              TankChangeoverDialog.show(context, state),
                          icon: const Icon(Icons.alt_route, size: 16),
                          label: const Text('Switch supplying tank'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.warn,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                                borderRadius: AppRadii.cardRadius),
                          ),
                        ),
                      if (widget.onOpenTankDip != null)
                        OutlinedButton.icon(
                          onPressed: widget.onOpenTankDip,
                          icon: const Icon(Icons.straighten, size: 16),
                          label: const Text('Record tank dip'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor:
                                darkUst ? AppColors.darkInk : AppColors.ink,
                            side: BorderSide(
                                color: darkUst
                                    ? AppColors.darkLine
                                    : AppColors.line),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                                borderRadius: AppRadii.cardRadius),
                          ),
                        ),
                      if (widget.onOpenFuelDelivery != null)
                        OutlinedButton.icon(
                          onPressed: widget.onOpenFuelDelivery,
                          icon: const Icon(Icons.local_shipping_outlined,
                              size: 16),
                          label: const Text('Record a delivery'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor:
                                darkUst ? AppColors.darkInk : AppColors.ink,
                            side: BorderSide(
                                color: darkUst
                                    ? AppColors.darkLine
                                    : AppColors.line),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                                borderRadius: AppRadii.cardRadius),
                          ),
                        ),
                    ];
                    if (constraints.maxWidth < 700) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(spacing: 8, runSpacing: 8, children: actions),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: AppSpacing.sm),
                        Wrap(spacing: 8, runSpacing: 8, children: actions),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.sm),

                // Visual Tank Gauge Grid
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobile = constraints.maxWidth < 750;
                    return isMobile
                        ? Column(
                            children: state.tanks.map((t) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: ForecourtTankGauge(
                                  tankCode: t.code,
                                  productName: t.product,
                                  capacityLitres: t.capacity,
                                  currentLitres: t.physicalDip,
                                  calculatedStockLitres: t.bookStock,
                                  lastDipTime: t.lastDipTime,
                                  onTap: widget.onOpenTankDip,
                                ),
                              );
                            }).toList(),
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: state.tanks.map((t) {
                              return Expanded(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  child: ForecourtTankGauge(
                                    tankCode: t.code,
                                    productName: t.product,
                                    capacityLitres: t.capacity,
                                    currentLitres: t.physicalDip,
                                    calculatedStockLitres: t.bookStock,
                                    lastDipTime: t.lastDipTime,
                                    onTap: widget.onOpenTankDip,
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                  },
                ),
                const SizedBox(height: AppSpacing.lg),

                // Shift Operations Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Shift operations',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _buildActionRow(
                          'Morning Shift',
                          StatusChip(
                            label: pendingVerifications > 0
                                ? 'Pending verification (queue)'
                                : 'No items pending verification',
                            type: pendingVerifications > 0
                                ? ChipType.warn
                                : ChipType.ok,
                          ),
                        ),
                        _buildActionRow(
                          'Afternoon / Evening Shift',
                          StatusChip(
                            label: DateTime.now().hour >= 14
                                ? 'Shift window open (from 2:00 PM)'
                                : 'Scheduled (Starts 2:00 PM)',
                            type: DateTime.now().hour >= 14
                                ? ChipType.warn
                                : ChipType.draft,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Divider(
                            color:
                                Theme.of(context).colorScheme.outlineVariant),
                        Text(
                          'Current pump prices:',
                          style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'PMS: ${CurrencyFormatter.formatNaira(state.pmsPrice)}/L | AGO: ${CurrencyFormatter.formatNaira(state.agoPrice)}/L',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: darkMode ? AppColors.darkCard : AppColors.background,
          border: Border(
              top: BorderSide(
                  color: darkMode ? AppColors.darkLine : AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(builder: (context, constraints) {
            final deposit = () => _openBankDepositDialog(
                state.totalCountedCash > 0
                    ? state.totalCountedCash
                    : state.expectedClosingCash);
            if (constraints.maxWidth < 600) {
              return Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                        icon: const Icon(Icons.playlist_add_check),
                        onPressed: state.currentUser.canActAsCashier
                            ? widget.onOpenVerificationQueue
                            : null,
                        label: const Text('Verify queue'))),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      OutlinedButton(
                          onPressed: state.currentUser.canActAsCashier
                              ? widget.onOpenCashCount
                              : null,
                          child: const Text('Cash count')),
                      OutlinedButton(
                          onPressed: deposit,
                          child: const Text('Bank lodgement')),
                      TextButton(
                          onPressed: () =>
                              ShiftSummaryExportDialog.show(context),
                          child: const Text('Copy summary')),
                    ]),
              ]);
            }
            return Row(children: [
              Expanded(
                  child: ElevatedButton.icon(
                      icon: const Icon(Icons.playlist_add_check),
                      onPressed: state.currentUser.canActAsCashier
                          ? widget.onOpenVerificationQueue
                          : null,
                      label: const Text('Verify queue'))),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                  child: OutlinedButton.icon(
                      icon: const Icon(Icons.point_of_sale),
                      onPressed: state.currentUser.canActAsCashier
                          ? widget.onOpenCashCount
                          : null,
                      label: const Text('Cash count'))),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                  child: OutlinedButton.icon(
                      icon: const Icon(Icons.account_balance),
                      onPressed: deposit,
                      label: const Text('Bank lodgement'))),
              const SizedBox(width: AppSpacing.xs),
              IconButton(
                  icon: const Icon(Icons.copy_outlined),
                  tooltip: 'Copy summary',
                  onPressed: () => ShiftSummaryExportDialog.show(context)),
            ]);
          }),
        ),
      ),
    );
  }

  Widget _buildActionRow(String label, Widget chip) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(label,
                style: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurface)),
          ),
          const SizedBox(width: 12),
          Flexible(
            flex: 2,
            child: Align(alignment: Alignment.centerRight, child: chip),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingExpenseTile(BranchExpense expense) {
    final requiresDirector = state.operationsPolicy == null ||
        expense.amount > state.operationsPolicy!.managerApprovalLimit;
    final tileDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: tileDark ? AppColors.darkCard : AppColors.card,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: AppColors.warn),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, tileConstraints) {
              final infoColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Text(
                        expense.category,
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color:
                                tileDark ? AppColors.darkInk : AppColors.ink),
                      ),
                      StatusChip(
                        label: expense.recordedByRole.toUpperCase(),
                        type: ChipType.draft,
                      ),
                      if (expense.paymentSource == 'sales_cash' ||
                          expense.paymentSource == 'Cash Drawer') ...[
                        const StatusChip(
                          label: 'CASH SAFE',
                          type: ChipType.warn,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    expense.description,
                    style: TextStyle(
                        fontSize: 13,
                        color:
                            tileDark ? AppColors.darkMuted : AppColors.slate),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Recorded: ${formatClockTime(expense.recordedAt)} · Source: ${expense.paymentSource}',
                    style: TextStyle(
                        fontSize: 12,
                        color:
                            tileDark ? AppColors.darkMuted : AppColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              );
              final amountText = Text(
                CurrencyFormatter.formatNaira(expense.amount),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: tileDark ? AppColors.darkInk : AppColors.ink),
              );
              if (tileConstraints.maxWidth < 300) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    infoColumn,
                    const SizedBox(height: AppSpacing.xs),
                    Align(
                      alignment: Alignment.centerRight,
                      child: amountText,
                    ),
                  ],
                );
              }
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: infoColumn),
                  const SizedBox(width: AppSpacing.sm),
                  amountText,
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final left = expense.receiptUrl != null &&
                      expense.receiptUrl!.isNotEmpty
                  ? TextButton.icon(
                      onPressed: () => _showReceiptPreview(expense),
                      icon: const Icon(Icons.receipt,
                          size: 16, color: AppColors.primary),
                      label: const Text('View Receipt Proof',
                          style: TextStyle(fontSize: 13)),
                      style:
                          TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No receipt attached',
                        style: TextStyle(
                            fontSize: 12,
                            color: tileDark
                                ? AppColors.darkMuted
                                : AppColors.muted,
                            fontStyle: FontStyle.italic),
                      ),
                    );
              final right = requiresDirector
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: tileDark
                            ? AppColors.darkBadSurface
                            : AppColors.badSurface,
                        borderRadius: AppRadii.controlRadius,
                        border: Border.all(
                            color: tileDark
                                ? AppColors.darkBadInk
                                : AppColors.bad),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.shield_outlined,
                              size: 16,
                              color: tileDark
                                  ? AppColors.darkBadInk
                                  : AppColors.bad),
                          const SizedBox(width: 4),
                          Text(
                            'Requires director approval',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: tileDark
                                    ? AppColors.darkBadInk
                                    : AppColors.bad),
                          ),
                        ],
                      ),
                    )
                  : Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _confirmRejectExpense(expense),
                          icon: const Icon(Icons.close,
                              size: 16, color: AppColors.bad),
                          label: const Text('Reject',
                              style: TextStyle(
                                  fontSize: 13, color: AppColors.bad)),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.bad),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                                borderRadius: AppRadii.controlRadius),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _confirmApproveExpense(expense),
                          icon: const Icon(Icons.check, size: 16),
                          label: const Text('Approve',
                              style: TextStyle(fontSize: 13)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.ok,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                                borderRadius: AppRadii.controlRadius),
                          ),
                        ),
                      ],
                    );
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    left,
                    const SizedBox(height: AppSpacing.xs),
                    right
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: left),
                  const SizedBox(width: AppSpacing.xs),
                  right,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStockSnapshot() {
    final colors = Theme.of(context).colorScheme;
    return OperationalSection(
        title: 'Stock snapshot',
        description:
            'Calculated stock comes from recorded entries. Measured stock is the last saved tank dip.',
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (state.tanks.isEmpty)
            const Text('No tank figures have been loaded yet.'),
          if (state.tanks.isNotEmpty) ...[
            Row(children: [
              Expanded(
                  child: Text('TANK',
                      style: TextStyle(
                          fontSize: 11, color: colors.onSurfaceVariant))),
              Expanded(
                  child: Text('CALCULATED',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 11, color: colors.onSurfaceVariant))),
              Expanded(
                  child: Text('MEASURED',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 11, color: colors.onSurfaceVariant))),
            ]),
            const SizedBox(height: 8),
            for (final tank in state.tanks)
              Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
                  decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(color: colors.outlineVariant))),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                  child: Text('${tank.product} · ${tank.code}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600))),
                              Expanded(
                                  child: Text(
                                      CurrencyFormatter.formatLitres(
                                          tank.bookStock),
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600))),
                              Expanded(
                                  child: Text(
                                      CurrencyFormatter.formatLitres(
                                          tank.physicalDip),
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600))),
                            ]),
                        if (tank.variance.abs() >= 1) ...[
                          const SizedBox(height: 6),
                          Text(
                              'Difference: ${tank.variance < 0 ? '−' : '+'}${CurrencyFormatter.formatLitres(tank.variance.abs())}',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? AppColors.darkWarnInk
                                      : AppColors.warn))
                        ],
                      ])),
          ],
          const SizedBox(height: 16),
          Text('Bank deposits are confirmed separately by a director.',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13)),
        ]));
  }

  Widget _buildNeedsAttentionSection({
    required int pendingVerifications,
    required int unresolvedDifferences,
    required double totalDepositsPending,
  }) {
    final hasExceptions = state.pendingExpenses.isNotEmpty ||
        pendingVerifications > 0 ||
        unresolvedDifferences > 0 ||
        totalDepositsPending > 0 ||
        state.tanks.any((t) => state.dipCheckFlagged(t) || t.isLowStock);

    final attentionDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: scheme.outlineVariant,
          width: 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  hasExceptions
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline,
                  color: hasExceptions
                      ? (attentionDark ? AppColors.darkWarnInk : AppColors.warn)
                      : (attentionDark ? AppColors.darkOkInk : AppColors.ok),
                  size: 22,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Needs attention',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                Flexible(
                  child: StatusChip(
                    label: hasExceptions ? 'To review' : 'Up to date',
                    type: hasExceptions ? ChipType.warn : ChipType.ok,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!hasExceptions) ...[
              Text(
                'No handovers, expenses or stock differences are waiting for review in the loaded records.',
                style: TextStyle(
                    fontSize: 13,
                    color:
                        attentionDark ? AppColors.darkMuted : AppColors.slate),
              ),
            ] else ...[
              if (state.pendingExpenses.isNotEmpty)
                _buildActionRow(
                  'Expenses awaiting approval',
                  StatusChip(
                    label: '${state.pendingExpenses.length}',
                    type: ChipType.warn,
                  ),
                ),
              _buildActionRow(
                'Handovers to review',
                StatusChip(
                  label: '$pendingVerifications',
                  type: pendingVerifications > 0 ? ChipType.warn : ChipType.ok,
                ),
              ),
              _buildActionRow(
                'Unresolved differences',
                StatusChip(
                  label: '$unresolvedDifferences',
                  type: unresolvedDifferences > 0 ? ChipType.bad : ChipType.ok,
                ),
              ),
              _buildActionRow(
                'Deposits awaiting bank confirmation',
                StatusChip(
                  label: totalDepositsPending > 0
                      ? CurrencyFormatter.formatNaira(totalDepositsPending)
                      : 'None',
                  type: totalDepositsPending > 0 ? ChipType.bank : ChipType.ok,
                ),
              ),
              ...state.tanks.where(state.dipCheckFlagged).map((t) {
                final diff = state.latestDipCheckDifference(t.code)!;
                return _buildActionRow(
                  'Dip check: ${t.product} · ${t.code}',
                  StatusChip(
                    label: diff < 0
                        ? 'Short −${CurrencyFormatter.formatLitres(diff.abs())}'
                        : 'Excess +${CurrencyFormatter.formatLitres(diff)}',
                    type: diff < 0 ? ChipType.bad : ChipType.warn,
                  ),
                );
              }),
              ...state.tanks.where((t) => t.isLowStock).map((t) {
                return _buildActionRow(
                  'Low stock: ${t.product} ${t.code}',
                  const StatusChip(label: 'Low', type: ChipType.warn),
                );
              }),
            ],
            const SizedBox(height: 20),
            SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                    onPressed: state.currentUser.canActAsCashier
                        ? widget.onOpenVerificationQueue
                        : null,
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: Text(pendingVerifications > 0
                        ? 'Review handovers'
                        : 'Open shift accounts'))),
          ],
        ),
      ),
    );
  }

  Widget _buildActionQueuesSection({required int pendingVerifications}) {
    final queueDark = Theme.of(context).brightness == Brightness.dark;
    final chipNeutralBg =
        queueDark ? AppColors.darkInput : AppColors.background;
    final chipNeutralBorder = queueDark ? AppColors.darkLine : AppColors.line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Station tasks',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ActionChip(
                avatar: const Icon(Icons.account_tree_outlined, size: 18),
                label: const Text('Tank connections'),
                onPressed: () => TankConnectionsDialog.show(context, state)),
            ActionChip(
              avatar: const Icon(Icons.playlist_add_check, size: 18),
              label: Text('Shift accounts ($pendingVerifications)'),
              backgroundColor: pendingVerifications > 0
                  ? (queueDark
                      ? AppColors.darkWarnSurface
                      : AppColors.warnSurface)
                  : chipNeutralBg,
              side: BorderSide(
                color: pendingVerifications > 0
                    ? AppColors.warn
                    : chipNeutralBorder,
              ),
              onPressed: state.currentUser.canActAsCashier
                  ? widget.onOpenVerificationQueue
                  : null,
            ),
            ActionChip(
              avatar: const Icon(Icons.point_of_sale, size: 18),
              label: const Text('Count cash'),
              backgroundColor: chipNeutralBg,
              side: BorderSide(color: chipNeutralBorder),
              onPressed: state.currentUser.canActAsCashier
                  ? widget.onOpenCashCount
                  : null,
            ),
            if (widget.onOpenTankDip != null)
              ActionChip(
                avatar: const Icon(Icons.straighten, size: 18),
                label: const Text('Record a tank dip'),
                backgroundColor: chipNeutralBg,
                side: BorderSide(color: chipNeutralBorder),
                onPressed: widget.onOpenTankDip,
              ),
            if (widget.onOpenFuelDelivery != null)
              ActionChip(
                avatar: const Icon(Icons.local_shipping_outlined, size: 18),
                label: const Text('Record a delivery'),
                backgroundColor: chipNeutralBg,
                side: BorderSide(color: chipNeutralBorder),
                onPressed: widget.onOpenFuelDelivery,
              ),
            if (state.hasInterlockedTanks)
              ActionChip(
                avatar: const Icon(Icons.alt_route, size: 18),
                label: const Text('Switch supplying tank'),
                backgroundColor: queueDark
                    ? AppColors.darkWarnSurface
                    : AppColors.warnSurface,
                side: const BorderSide(color: AppColors.warn),
                onPressed: () => TankChangeoverDialog.show(context, state),
              ),
            ActionChip(
              avatar: const Icon(Icons.account_balance, size: 18),
              label: const Text('Record bank lodgement'),
              backgroundColor: AppColors.bank.withValues(alpha: 0.12),
              side: const BorderSide(color: AppColors.bank),
              onPressed: () => _openBankDepositDialog(
                state.totalCountedCash > 0
                    ? state.totalCountedCash
                    : state.expectedClosingCash,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildScopeAndFreshnessBar() {
    final scopeDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scopeDark ? AppColors.darkInput : AppColors.lightBackground,
        borderRadius: AppRadii.cardRadius,
        border:
            Border.all(color: scopeDark ? AppColors.darkLine : AppColors.line),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 600;
          final scopeText = Row(
            children: [
              Icon(Icons.storefront,
                  size: 16,
                  color: scopeDark ? AppColors.darkInk : AppColors.ink),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${state.currentStationName} · Active Station Scope',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: scopeDark ? AppColors.darkInk : AppColors.ink,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
          final sync = OfflineSyncService.instance;
          final freshnessText = ListenableBuilder(
            listenable: sync,
            builder: (context, _) {
              final pending = sync.pendingCount;
              final syncing = state.isSyncingWithRemote || sync.isSyncing;
              final String label;
              final Color dotColor;
              if (!sync.isOnline) {
                label = pending > 0
                    ? 'Offline · showing last saved data · $pending queued'
                    : 'Offline · showing last saved data';
                dotColor = AppColors.warn;
              } else if (syncing) {
                label = 'Syncing offline records...';
                dotColor = AppColors.warn;
              } else if (pending > 0) {
                label = 'Online · $pending records waiting to sync';
                dotColor = AppColors.warn;
              } else {
                label = 'Online · all records synced';
                dotColor = scopeDark ? AppColors.darkOkInk : AppColors.ok;
              }
              final offline = !sync.isOnline;
              return Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    Icon(offline ? Icons.wifi_off_rounded : Icons.circle,
                        size: offline ? 14 : 8, color: dotColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          color: offline
                              ? (scopeDark
                                  ? AppColors.darkWarnInk
                                  : AppColors.warnInk)
                              : (scopeDark
                                  ? AppColors.darkMuted
                                  : AppColors.muted),
                          fontWeight:
                              offline ? FontWeight.w700 : FontWeight.w500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                scopeText,
                const SizedBox(height: 6),
                freshnessText,
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: scopeText),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: freshnessText),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPendingExpensesCard() {
    final cardDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: cardDark ? AppColors.darkWarnSurface : AppColors.warnSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.warn),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final heading = Row(
                  children: [
                    Icon(Icons.pending_actions,
                        color:
                            cardDark ? AppColors.darkWarnInk : AppColors.amber,
                        size: 22),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Pending Expense Approvals (${state.pendingExpenses.length})',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: cardDark
                                ? AppColors.darkWarnInk
                                : AppColors.warnInk),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                );
                final recordButton = widget.onOpenExpenseEntry == null
                    ? null
                    : TextButton.icon(
                        onPressed: widget.onOpenExpenseEntry,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Record Safe Expense'),
                        style: TextButton.styleFrom(
                          foregroundColor: cardDark
                              ? AppColors.darkWarnInk
                              : AppColors.warnInk,
                          minimumSize: const Size(0, 48),
                        ),
                      );
                if (constraints.maxWidth < 700 || recordButton == null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      if (recordButton != null) ...[
                        const SizedBox(height: 4),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: recordButton),
                      ],
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: heading),
                    recordButton,
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            ...state.pendingExpenses
                .map((expense) => _buildPendingExpenseTile(expense)),
          ],
        ),
      ),
    );
  }
}
