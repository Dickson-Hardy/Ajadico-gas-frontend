import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operations_workspace.dart';
import '../../core/widgets/cash_submission_card.dart';
import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import 'package:intl/intl.dart';

import '../../core/constants/app_colors.dart';

import '../../core/utils/currency_formatter.dart';

import '../../core/widgets/forecourt_sync_bar.dart';

import '../../core/widgets/priority_action_card.dart';
import '../../core/widgets/tactile_bounce.dart';

import '../../core/widgets/shift_adjustment_ledger.dart';

import '../../models/shift_adjustment.dart';

import '../../models/user_profile.dart';

import '../../state/station_app_state.dart';

import '../../core/theme/app_spacing.dart';

import '../../core/widgets/operational_layout.dart';

import '../../models/nozzle.dart';

class AttendantHomeScreen extends StatefulWidget {
  final UserProfile user;

  final VoidCallback onLogout;

  final VoidCallback onOpenClosingReadings;

  final VoidCallback onOpenRemittance;

  final VoidCallback? onOpenCreditSale;

  final VoidCallback? onOpenFuelReturn;

  final VoidCallback? onOpenPumpExpense;

  const AttendantHomeScreen({
    super.key,
    required this.user,
    required this.onLogout,
    required this.onOpenClosingReadings,
    required this.onOpenRemittance,
    this.onOpenCreditSale,
    this.onOpenFuelReturn,
    this.onOpenPumpExpense,
  });

  @override
  State<AttendantHomeScreen> createState() => _AttendantHomeScreenState();
}

class _AttendantHomeScreenState extends State<AttendantHomeScreen> {
  final state = StationAppState.instance;

  bool _checkingAssignment = false;
  Future<void> _checkAssignment() async {
    setState(() => _checkingAssignment = true);
    try {
      final found = await state.checkAssignedShift();
      if (mounted && !found)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'No pump assignment is ready for this shift yet. Ask your manager, then check again.')));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Could not check your assignment. Connect and retry.')));
    } finally {
      if (mounted) setState(() => _checkingAssignment = false);
    }
  }

  bool _submittingSubmission = false;

  bool _submittingPayment = false;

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

  void _confirmNozzle(int nozzleNumber) {
    try {
      state.confirmOpeningReading(nozzleNumber);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: Text('Could not confirm the opening reading: $e'),
        ),
      );

      return;
    }

    final confirmed = state.nozzles
        .any((n) => n.nozzleNumber == nozzleNumber && n.isOpeningConfirmed);

    final scheme = Theme.of(context).colorScheme;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: confirmed ? AppColors.ok : AppColors.bad,
        behavior: SnackBarBehavior.floating,
        content: Text(
            confirmed
                ? '${state.pumpLabel(nozzleNumber)} opening meter confirmed.'
                : '${state.pumpLabel(nozzleNumber)} could not be confirmed. Please try again.',
            style: TextStyle(color: scheme.onPrimary)),
      ),
    );
  }

  Future<void> _openCashDropDialog() async {
    if (_submittingSubmission) return;

    final amountCtrl = TextEditingController();

    final notesCtrl = TextEditingController();

    final acknowledgedDrops =
        state.totalAttendantAcknowledgedDrops(widget.user.id);

    final pendingDrops = state.totalAttendantPendingDrops(widget.user.id);

    final totalDropped = acknowledgedDrops + pendingDrops;

    final route = DialogRoute<void>(
      context: context,
      builder: (ctx) {
        String? dropError;

        return StatefulBuilder(
          builder: (context, setDlgState) {
            return AlertDialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              title: const Text('Add cash submission'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.ok.withValues(alpha: 0.08),
                          borderRadius: AppRadii.cardRadius,
                          border: Border.all(
                              color: AppColors.ok.withValues(alpha: 0.2)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Total Drops Handed Over This Shift',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant)),
                                  Text(
                                    pendingDrops > 0
                                        ? '${CurrencyFormatter.formatNaira(acknowledgedDrops)} acknowledged · ${CurrencyFormatter.formatNaira(pendingDrops)} pending'
                                        : 'All previously handed drops acknowledged',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              CurrencyFormatter.formatNaira(totalDropped),
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.ok),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                        ],
                        decoration: InputDecoration(
                          labelText: 'Drop Amount (₦) *',
                          hintText: 'e.g. 100,000',
                          prefixText: CurrencyFormatter.nairaSymbol,
                          border: const OutlineInputBorder(),
                          isDense: true,
                          errorText: dropError,
                        ),
                        onChanged: (_) => setDlgState(() => dropError = null),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _buildQuickAddButton(
                              '+₦20,000', 20000, amountCtrl, setDlgState),
                          _buildQuickAddButton(
                              '+₦50,000', 50000, amountCtrl, setDlgState),
                          _buildQuickAddButton(
                              '+₦100,000', 100000, amountCtrl, setDlgState),
                          _buildQuickAddButton(
                              '+₦200,000', 200000, amountCtrl, setDlgState),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: notesCtrl,
                        decoration: const InputDecoration(
                          labelText:
                              'Notes / Denomination Breakdown (Optional)',
                          hintText: 'e.g. Drop #2, 100x ₦1,000 notes',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () async {
                    final amt = double.tryParse(
                            amountCtrl.text.replaceAll(',', '').trim()) ??
                        0.0;

                    if (amt <= 0) {
                      setDlgState(() =>
                          dropError = 'Enter a valid drop amount in naira.');

                      return;
                    }

                    Navigator.pop(ctx);

                    _submittingSubmission = true;

                    try {
                      final saved = await state.recordInterimCashDrop(
                        amount: amt,
                        notes: notesCtrl.text.trim().isEmpty
                            ? null
                            : notesCtrl.text.trim(),
                      );

                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor:
                                saved == null ? AppColors.bad : AppColors.ok,
                            content: Text(saved == null
                                ? 'Could not record submission. Please try again.'
                                : 'Cash submission recorded locally; awaiting cashier confirmation.'),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppColors.bad,
                            content: Text('Could not record submission: $e'),
                          ),
                        );
                      }
                    } finally {
                      if (mounted)
                        setState(() => _submittingSubmission = false);
                    }
                  },
                  icon: const Icon(Icons.send, size: 16),
                  label: const Text('Submit Drop to Cashier'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.ok,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    await Navigator.of(context).push(route);

    await route.completed;

    amountCtrl.dispose();

    notesCtrl.dispose();
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End shift session?'),
        content: const Text(
          'Log out of this shared forecourt tablet? Any unsaved entries on other screens will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);

              widget.onLogout();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.bad,
              foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
            ),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickAddButton(
    String label,
    double amount,
    TextEditingController controller,
    StateSetter setDlgState,
  ) {
    void handleTap() {
      setDlgState(() {
        final current =
            double.tryParse(controller.text.replaceAll(',', '').trim()) ??
                0.0;

        controller.text = (current + amount).toStringAsFixed(0);
      });
    }

    return TactileBounce(
      onTap: handleTap,
      child: OutlinedButton(
        onPressed: handleTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
        ),
        child: Text(label),
      ),
    );
  }

  Future<void> _openLogPosDialog() async {
    if (_submittingPayment) return;

    String channel = 'pos_card';

    final amountCtrl = TextEditingController();

    final terminalCtrl = TextEditingController();

    final refCtrl = TextEditingController();

    final vehicleCtrl = TextEditingController();

    final route = DialogRoute<void>(
      context: context,
      builder: (ctx) {
        String? posError;

        return StatefulBuilder(
          builder: (context, setDlgState) {
            return AlertDialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              title: const Text('Add POS / transfer'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Record card swipe or customer bank transfer directly at pump.',
                        style: TextStyle(
                            fontSize: 12,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: channel,
                        decoration: const InputDecoration(
                          labelText: 'Payment Channel *',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 'pos_card',
                              child: Text(
                                'POS Card Payment (Debit Card)',
                                overflow: TextOverflow.ellipsis,
                              )),
                          DropdownMenuItem(
                              value: 'pos_transfer',
                              child: Text(
                                'POS Transfer (Terminal Dynamic Account)',
                                overflow: TextOverflow.ellipsis,
                              )),
                          DropdownMenuItem(
                              value: 'bank_transfer',
                              child: Text(
                                'Direct Station Bank Transfer',
                                overflow: TextOverflow.ellipsis,
                              )),
                        ],
                        onChanged: (val) {
                          if (val != null) setDlgState(() => channel = val);
                        },
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                        ],
                        decoration: InputDecoration(
                          labelText: 'Amount Paid (₦) *',
                          hintText: 'e.g. 25,000',
                          prefixText: CurrencyFormatter.nairaSymbol,
                          border: const OutlineInputBorder(),
                          isDense: true,
                          errorText: posError,
                        ),
                        onChanged: (_) => setDlgState(() => posError = null),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (MediaQuery.sizeOf(context).width < 420) ...[
                        TextField(
                          controller: terminalCtrl,
                          decoration: InputDecoration(
                            labelText: channel == 'bank_transfer'
                                ? 'Bank Account / Name'
                                : 'POS Terminal Name *',
                            hintText: channel == 'bank_transfer'
                                ? 'Receiving bank and account'
                                : 'Actual terminal identifier',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: refCtrl,
                          decoration: const InputDecoration(
                            labelText: 'RRN / Approval Ref',
                            hintText: 'e.g. 001928374',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ] else
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: terminalCtrl,
                                decoration: InputDecoration(
                                  labelText: channel == 'bank_transfer'
                                      ? 'Bank Account / Name'
                                      : 'POS Terminal Name *',
                                  hintText: channel == 'bank_transfer'
                                      ? 'Receiving bank and account'
                                      : 'Actual terminal identifier',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: TextField(
                                controller: refCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'RRN / Approval Ref',
                                  hintText: 'e.g. 001928374',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: vehicleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Customer Vehicle Plate (Optional)',
                          hintText: 'e.g. AAA-123-XY',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () async {
                    final amt = double.tryParse(
                            amountCtrl.text.replaceAll(',', '').trim()) ??
                        0.0;

                    if (amt <= 0) {
                      setDlgState(
                          () => posError = 'Enter a valid transaction amount.');

                      return;
                    }

                    Navigator.pop(ctx);

                    _submittingPayment = true;

                    try {
                      final saved = await state.recordPosTransaction(
                        paymentChannel: channel,
                        amount: amt,
                        terminalName: terminalCtrl.text.trim().isEmpty
                            ? null
                            : terminalCtrl.text.trim(),
                        referenceNumber: refCtrl.text.trim().isEmpty
                            ? null
                            : refCtrl.text.trim(),
                        customerVehicle: vehicleCtrl.text.trim().isEmpty
                            ? null
                            : vehicleCtrl.text.trim(),
                      );

                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor:
                                saved == null ? AppColors.bad : AppColors.ok,
                            content: Text(saved == null
                                ? 'Could not record payment. Please try again.'
                                : 'Payment recorded locally.'),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppColors.bad,
                            content: Text('Could not record payment: $e'),
                          ),
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _submittingPayment = false);
                    }
                  },
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text('Save Transaction'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.pos,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    await Navigator.of(context).push(route);

    await route.completed;

    amountCtrl.dispose();

    terminalCtrl.dispose();

    refCtrl.dispose();

    vehicleCtrl.dispose();
  }

  Widget _section(String title, List<Widget> children) => OperationalSection(
      title: title,
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: children));

  Widget _line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 16),
        Flexible(
            child: Text(value,
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w600))),
      ]));

  Widget _nozzleTile(NozzleItem nozzle) {
    final colors = Theme.of(context).colorScheme;

    Widget reading(String label, String value) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
          const SizedBox(height: 6),
          Text(value,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        ]);

    return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(8)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.local_gas_station_outlined,
                color: colors.primary, size: 28),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(nozzle.label,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700)),
                  Text(nozzle.productName,
                      style: TextStyle(color: colors.onSurfaceVariant)),
                ]))
          ]),
          const SizedBox(height: 18),
          LayoutBuilder(builder: (context, size) {
            final opening = reading('Opening reading',
                '${nozzle.openingReading.toStringAsFixed(3)} L');

            final closing = reading(
                'Closing reading',
                nozzle.closingReading == null
                    ? 'Not recorded yet'
                    : '${nozzle.closingReading!.toStringAsFixed(3)} L');

            if (size.maxWidth < 540)
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [opening, const SizedBox(height: 16), closing]);

            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: opening),
              const SizedBox(width: 24),
              Expanded(child: closing)
            ]);
          }),
          const SizedBox(height: 8),
          Text('Supplied by tank ${nozzle.tankCode}',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.primary)),
          const SizedBox(height: 8),
          Text('Opening readings carry over from the previous shift.',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
          if (!nozzle.isOpeningConfirmed) ...[
            const SizedBox(height: 14),
            OutlinedButton(
                onPressed: () => _confirmNozzle(nozzle.nozzleNumber),
                child: const Text('Confirm opening reading'))
          ],
          if (nozzle.closingReading != null) ...[
            const SizedBox(height: 12),
            Text(
                '${nozzle.litresSold.toStringAsFixed(2)} L × ${CurrencyFormatter.formatNaira(nozzle.pricePerLitre, includeDecimals: true)}/L = ${CurrencyFormatter.formatNaira(nozzle.salesValue, includeDecimals: true)}')
          ],
        ]));
  }

  @override
  Widget build(BuildContext context) {
    if (!state.hasAssignedShift && !state.remittanceSubmitted) {
      return Scaffold(
          appBar: OperationsWorkspace.isMainPage(context)
              ? null
              : WorkspaceAppBar(
                  context: context,
                  title: const Text('My shift'),
                  actions: [
                    IconButton(
                        tooltip: 'Sign out',
                        onPressed: _confirmLogout,
                        icon: const Icon(Icons.logout))
                  ]),
          body: ListView(padding: const EdgeInsets.all(24), children: [
            Text('Welcome, ${widget.user.displayName}',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 24),
            const Icon(Icons.assignment_ind_outlined, size: 52),
            const SizedBox(height: 16),
            Text('Waiting for your pump assignment',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(state.shiftStartMessage ??
                'Your manager must assign one or more pumps for this shift before you can record sales. You can view your previous sales, salary and shortages in My records.'),
            const SizedBox(height: 20),
            FilledButton.icon(
                onPressed: _checkingAssignment ? null : _checkAssignment,
                icon: const Icon(Icons.refresh),
                label: Text(_checkingAssignment
                    ? 'Checking…'
                    : 'Check assignment and start shift')),
          ]));
    }
    final shiftId = state.currentShiftId;

    final drops = state.cashDrops
        .where((d) => d.attendantId == widget.user.id && d.shiftId == shiftId)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final payments = state.posTransactions
        .where((p) => p.attendantId == widget.user.id && p.shiftId == shiftId)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final credits = state.creditSalesRecords
        .where((c) => c.attendantId == widget.user.id && c.shiftId == shiftId)
        .toList();

    final submitted = state.submissions
        .where((s) => s.attendantId == widget.user.id && s.shiftId == shiftId);

    final handover = submitted.isEmpty ? null : submitted.first;

    final totalDrops = drops.fold(0.0, (sum, d) => sum + d.amount);

    final confirmed = drops
        .where((d) => d.isAcknowledged)
        .fold(0.0, (sum, d) => sum + d.amount);

    final pending = totalDrops - confirmed;

    final nonCash = payments.fold(0.0, (sum, p) => sum + p.amount);

    final credit = credits.fold(0.0, (sum, c) => sum + c.amount);

    final readingsComplete = state.nozzles.isNotEmpty &&
        state.nozzles
            .every((n) => n.closingReading != null && n.isOpeningConfirmed);

    final unconfirmedOpenings =
        state.nozzles.where((n) => !n.isOpeningConfirmed).toList();

    final sales = state.currentForecourtSalesValue;

    final adjustments = ShiftAdjustmentTotals(
        state.adjustmentsForShift(shiftId, widget.user.id));

    final expected =
        handover?.expectedSalesValue ?? sales - adjustments.approvedFuelValue;

    final amount = handover == null
        ? totalDrops + nonCash + credit + adjustments.approvedExpenses
        : handover.totalMoneyDeclared +
            handover.creditSalesDeclared +
            handover.approvedPumpExpenses;

    // Calculate Next Action & Priority

    Widget priorityCard;

    if (handover != null) {
      priorityCard = PriorityActionCard(
        title: 'Handover sent',
        description:
            'Final cash handover of ${CurrencyFormatter.formatNaira(handover.finalCashHandover)} recorded. Awaiting cashier/manager verification.',
        status: handover.status == 'Verified'
            ? PriorityCardStatus.completed
            : PriorityCardStatus.inProgress,
        statusLabel: handover.status,
        actionLabel: 'Handover sent',
        actionIcon: Icons.verified_outlined,
        onAction: null,
      );
    } else if (state.closingReadingsSubmitted) {
      if (pending > 0) {
        priorityCard = PriorityActionCard(
          title: 'Waiting for the cashier',
          description:
              'There is ${CurrencyFormatter.formatNaira(pending)} in cash handed over that the cashier has not confirmed yet.',
          blockerReason:
              'The cashier must confirm earlier cash submissions before you finalize.',
          status: PriorityCardStatus.blocked,
          statusLabel: 'Blocked',
          actionLabel: 'Review handover',
          actionIcon: Icons.fact_check_outlined,
          onAction: widget.onOpenRemittance,
        );
      } else if (adjustments.hasPending) {
        priorityCard = PriorityActionCard(
          title: 'Expenses or fuel entries need approval',
          description:
              'You have ${adjustments.pendingCount} expense or fuel entries waiting for approval.',
          blockerReason:
              'Resolve pending expenses and non-sale fuel entries before final handover.',
          status: PriorityCardStatus.blocked,
          statusLabel: 'Blocked',
          actionLabel: 'Review handover',
          actionIcon: Icons.fact_check_outlined,
          onAction: widget.onOpenRemittance,
        );
      } else {
        priorityCard = PriorityActionCard(
          title: 'Ready to hand over',
          description:
              'Your closing readings are saved. Review the payments and hand the remaining cash to the cashier.',
          status: PriorityCardStatus.actionRequired,
          statusLabel: 'Action Required',
          actionLabel: 'Review handover',
          actionIcon: Icons.fact_check_outlined,
          onAction: widget.onOpenRemittance,
        );
      }
    } else if (unconfirmedOpenings.isNotEmpty) {
      priorityCard = PriorityActionCard(
        title: 'Check your opening readings',
        description:
            '${unconfirmedOpenings.length} nozzle(s) need their opening reading checked before you start selling.',
        status: PriorityCardStatus.actionRequired,
        statusLabel: 'Opening Readings',
        actionLabel: 'Check opening readings',
        actionIcon: Icons.speed,
        onAction: widget.onOpenClosingReadings,
      );
    } else {
      priorityCard = PriorityActionCard(
        title: 'Record your closing readings',
        description:
            'When you finish selling, enter each nozzle’s closing reading. Then review your handover.',
        status: PriorityCardStatus.actionRequired,
        statusLabel: 'Shift Active',
        actionLabel: 'Record closing readings',
        actionIcon: Icons.speed,
        onAction: widget.onOpenClosingReadings,
      );
    }

    return Scaffold(
      appBar: OperationsWorkspace.isMainPage(context)
          ? null
          : WorkspaceAppBar(
              context: context,
              title: const Text('Station shift'),
              actions: [
                IconButton(
                    tooltip: state.isDarkMode ? 'Light mode' : 'Dark mode',
                    onPressed: state.toggleTheme,
                    icon: Icon(state.isDarkMode
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined)),
                IconButton(
                    tooltip: 'Sign out',
                    onPressed: _confirmLogout,
                    icon: const Icon(Icons.logout)),
              ],
            ),
      body: Column(children: [
        ForecourtSyncBar(stationName: state.currentStationName),
        if (state.remittanceSubmitted)
          TextButton(
              onPressed: _checkingAssignment ? null : _checkAssignment,
              child: const Text('Check assignment for my next shift')),
        Expanded(
            child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
              child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OperationalPageHeader(
                      eyebrow:
                          '${state.currentStationName} · ${widget.user.displayName}',
                      title: 'Your shift',
                      description:
                          '${DateFormat('EEE, d MMM yyyy').format(DateTime.now())} · Check your readings, record payments and hand over at the end of your shift.'),

                  ShiftStageStrip(
                      stage: unconfirmedOpenings.isNotEmpty
                          ? 0
                          : (state.closingReadingsSubmitted || handover != null
                              ? 2
                              : 1)),

                  // Priority Next-Action Card

                  if (handover != null ||
                      state.closingReadingsSubmitted ||
                      unconfirmedOpenings.isNotEmpty)
                    priorityCard,

                  const SizedBox(height: AppSpacing.md),

                  _section('Your assigned nozzles', [
                    if (state.nozzles.isEmpty)
                      const Text(
                          'No nozzles have been assigned to you. Ask your manager to check your shift.'),
                    for (final nozzle in state.nozzles) _nozzleTile(nozzle),
                    _line(
                        'Metered sales',
                        readingsComplete
                            ? CurrencyFormatter.formatNaira(sales)
                            : 'Waiting for closing readings'),
                    if (handover == null &&
                        !state.closingReadingsSubmitted &&
                        unconfirmedOpenings.isEmpty)
                      FilledButton.icon(
                          onPressed: widget.onOpenClosingReadings,
                          icon: const Icon(Icons.speed_outlined),
                          label: const Text('Record closing readings'))
                    else
                      OutlinedButton.icon(
                          onPressed: handover != null
                              ? null
                              : widget.onOpenClosingReadings,
                          icon: const Icon(Icons.speed),
                          label: const Text('Open meter readings')),
                  ]),

                  _section('Cash handed to the cashier', [
                    if (drops.isEmpty)
                      const Text('No cash submitted during this shift yet.'),
                    for (var i = 0; i < drops.length; i++) ...[
                      Text('Submission ${i + 1}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      CashSubmissionCard(drop: drops[i], allowCorrection: true),
                    ],
                    _line('Total cash submitted',
                        CurrencyFormatter.formatNaira(totalDrops)),
                    if (pending > 0)
                      _line('Awaiting confirmation',
                          CurrencyFormatter.formatNaira(pending)),
                    OutlinedButton.icon(
                        onPressed: handover != null || _submittingSubmission
                            ? null
                            : _openCashDropDialog,
                        icon: const Icon(Icons.add),
                        label: const Text('Add cash submission')),
                  ]),

                  _section('Other payments & credit', [
                    if (payments.isEmpty && credits.isEmpty)
                      const Text('No other payments recorded.'),
                    for (final payment in payments)
                      _line(
                          '${payment.channelDisplayName} · ${DateFormat('h:mm a').format(payment.createdAt.toLocal())}',
                          CurrencyFormatter.formatNaira(payment.amount)),
                    for (final sale in credits)
                      _line('Credit · ${sale.customerName}',
                          CurrencyFormatter.formatNaira(sale.amount)),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton(
                          onPressed: handover != null || _submittingPayment
                              ? null
                              : _openLogPosDialog,
                          child: const Text('Add POS / transfer')),
                      OutlinedButton(
                          onPressed:
                              handover != null ? null : widget.onOpenCreditSale,
                          child: const Text('Add credit sale')),
                    ]),
                  ]),

                  _section('Expenses & other fuel use', [
                    const Text(
                        'Approved expenses and fuel use are included in your shift totals. Keep fuel use separate from cash spending.'),
                    const SizedBox(height: AppSpacing.sm),
                    ShiftAdjustmentLedger(entries: adjustments.entries),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton(
                          onPressed: handover != null
                              ? null
                              : widget.onOpenPumpExpense,
                          child: const Text('Add pump expense')),
                      OutlinedButton(
                          onPressed:
                              handover != null ? null : widget.onOpenFuelReturn,
                          child: const Text('Fuel returns & company use')),
                    ]),
                  ]),

                  _section('End-of-shift handover', [
                    const Text(
                        'The remaining sales cash handed to the cashier at the end of this shift. Do not include earlier submissions again.'),
                    const SizedBox(height: AppSpacing.xs),
                    _line(
                        'Final cash handed over',
                        handover == null
                            ? 'Not submitted'
                            : CurrencyFormatter.formatNaira(
                                handover.finalCashHandover)),
                    if (handover != null) Text(handover.status),
                    FilledButton.icon(
                        onPressed: handover != null ||
                                !state.closingReadingsSubmitted ||
                                pending > 0 ||
                                adjustments.hasPending
                            ? null
                            : widget.onOpenRemittance,
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Review & submit final handover')),
                    if (handover == null && !state.closingReadingsSubmitted)
                      const Text(
                          'Save closing readings before the final handover.'),
                    if (pending > 0)
                      const Text(
                          'The cashier must confirm earlier cash submissions before you finalize.'),
                    if (adjustments.hasPending)
                      const Text(
                          'Resolve pending expenses and non-sale fuel entries before final handover.'),
                  ]),

                  _section('Check your shift totals', [
                    _line(
                        'Sales from meter readings',
                        readingsComplete
                            ? CurrencyFormatter.formatNaira(sales)
                            : 'Not ready'),
                    _line(
                        'Approved non-sale fuel',
                        CurrencyFormatter.formatNaira(
                            handover?.approvedNonSaleFuel ??
                                adjustments.approvedFuelValue)),
                    _line(
                        'Expected sales after approved fuel use',
                        readingsComplete
                            ? CurrencyFormatter.formatNaira(expected)
                            : 'Not ready'),
                    _line(
                        'Approved cash expenses',
                        CurrencyFormatter.formatNaira(
                            handover?.approvedPumpExpenses ??
                                adjustments.approvedExpenses)),
                    _line(
                        handover == null
                            ? 'Recorded so far'
                            : 'Total accounted for',
                        CurrencyFormatter.formatNaira(amount)),
                    if (readingsComplete)
                      _line(
                          handover == null
                              ? 'Still to account for'
                              : 'Difference',
                          CurrencyFormatter.formatNaira(
                              handover == null
                                  ? expected - amount
                                  : handover.variance,
                              includeDecimals: true)),
                    const Text(
                        'The total includes earlier cash, final cash, POS and transfers, credit, and approved expenses. Approved fuel use is removed from expected sales.'),
                  ]),

                  Builder(builder: (_) {
                    final previousShifts = state.submissions
                        .where((s) =>
                            s.attendantId == widget.user.id &&
                            s.shiftId != shiftId)
                        .toList()
                      ..sort(
                          (a, b) => b.submittedAt.compareTo(a.submittedAt));
                    return _section(
                      'Previous shifts (${previousShifts.length})',
                      [
                        if (previousShifts.isEmpty)
                          const Text(
                              'No earlier submitted shifts loaded on this summary yet. Open the My records tab below to inspect your complete sales, cash drop, and pay history across all dates.')
                        else ...[
                          for (final prev in previousShifts.take(10)) ...[
                            _line(
                              '${prev.shiftType} · ${DateFormat('d MMM, h:mm a').format(prev.submittedAt.toLocal())}',
                              '${CurrencyFormatter.formatNaira(prev.totalMoneyDeclared + prev.creditSalesDeclared + prev.approvedPumpExpenses)} (${prev.status})',
                            ),
                          ],
                          const SizedBox(height: 6),
                          const Text(
                              'Open the My records tab below to view earlier shifts, pay slips, and recorded differences.'),
                        ],
                      ],
                    );
                  }),
                ]),
          )),
        )),
      ]),
    );
  }
}
