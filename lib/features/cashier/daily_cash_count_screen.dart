import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/widgets/operational_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/status_chip.dart';
import '../../state/station_app_state.dart';
import '../reports/shift_summary_export_dialog.dart';
import 'bank_deposit_dialog.dart';
import '../../core/theme/app_spacing.dart';

class DailyCashCountScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback? onOpenExpenseEntry;

  const DailyCashCountScreen({
    super.key,
    required this.onBack,
    this.onOpenExpenseEntry,
  });

  @override
  State<DailyCashCountScreen> createState() => _DailyCashCountScreenState();
}

class _DailyCashCountScreenState extends State<DailyCashCountScreen> {
  final state = StationAppState.instance;

  final Map<int, TextEditingController> _controllers = {};
  final Map<int, String> _countErrors = {};
  bool _savingCount = false;

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
    state.cashCounts.forEach((denom, count) {
      _controllers[denom] =
          TextEditingController(text: count > 0 ? count.toString() : '');
    });
  }

  @override
  void dispose() {
    state.removeListener(_onStateChanged);
    for (var c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _onCountChanged(int denom, String val) {
    final text = val.trim();

    if (text.isEmpty) {
      _countErrors.remove(denom);
      state.updateCashCount(denom, 0);
      if (mounted) setState(() {});
      return;
    }

    final count = int.tryParse(text);
    if (count == null || count < 0) {
      setState(() => _countErrors[denom] = 'Enter a whole number of notes.');
      return;
    }

    _countErrors.remove(denom);
    state.updateCashCount(denom, count);
    if (mounted) setState(() {});
  }

  void _saveCount() {
    if (_countErrors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: const Text(
              'Correct the highlighted denomination counts before saving.'),
        ),
      );
      return;
    }

    // An untouched form must never be saved as a verified ₦0 count. A real
    // empty safe is recorded by entering 0 in at least one note row.
    final anyRowEntered =
        _controllers.values.any((c) => c.text.trim().isNotEmpty);
    if (!anyRowEntered) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: Text(
              'Enter how many of each note you counted. If the safe is empty, enter 0 for at least one note.'),
        ),
      );
      return;
    }

    final counted = state.totalCountedCash;
    final expected = state.expectedClosingCash;
    final diff = state.cashDrawerVariance;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        final darkDialog = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          title: const Text('Confirm physical cash count'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Counted in safe: ${CurrencyFormatter.formatNaira(counted)}'),
              const SizedBox(height: 6),
              Text(
                  'Target expected closing cash: ${CurrencyFormatter.formatNaira(expected)}'),
              const SizedBox(height: 6),
              Text(
                'Variance: ${CurrencyFormatter.formatVariance(diff)}'
                '${diff < 0 ? ' (shortage)' : (diff > 0 ? ' (overage)' : ' (balanced)')}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: diff < 0
                      ? (darkDialog ? AppColors.darkBadInk : AppColors.bad)
                      : (diff > 0
                          ? (darkDialog
                              ? AppColors.darkWarnInk
                              : AppColors.warn)
                          : (darkDialog ? AppColors.darkOkInk : AppColors.ok)),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Your station-wide count summary will show this count as verified. Denomination rows stay editable until you leave this screen.',
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Keep counting'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (_savingCount) return;
                setState(() => _savingCount = true);
                Navigator.pop(ctx);
                try {
                  final result = await state.saveDailyCashAudit();
                  if (!mounted) return;
                  final countedNow = state.totalCountedCash;
                  final varianceNow = state.cashDrawerVariance;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: switch (result) {
                        'saved' => AppColors.ok,
                        'queued' => AppColors.warn,
                        _ => AppColors.bad,
                      },
                      behavior: SnackBarBehavior.floating,
                      content: switch (result) {
                        'saved' => Text(
                            'Cash count saved to the audit log: ${CurrencyFormatter.formatNaira(countedNow)}. Variance: ${CurrencyFormatter.formatVariance(varianceNow)}',
                          ),
                        'queued' => Text(
                            'Cash count saved on this device and queued to sync when the station reconnects: ${CurrencyFormatter.formatNaira(countedNow)}.',
                          ),
                        _ => const Text(
                            'Could not save the cash count to the audit log. Please retry.',
                          ),
                      },
                    ),
                  );
                } finally {
                  if (mounted) {
                    setState(() => _savingCount = false);
                  }
                }
              },
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Save cash count'),
            ),
          ],
        );
      },
    );
  }

  void _openBankDepositDialog(double availableCash) {
    showDialog(
      context: context,
      builder: (context) => BankDepositDialog(
        availableCash: availableCash,
        onDepositRecorded: () {
          setState(() {});
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final denoms = [1000, 500, 200, 100, 50, 20, 10];
    final expected = state.expectedClosingCash;
    final counted = state.totalCountedCash;
    final diff = state.cashDrawerVariance;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final okTone = dark ? AppColors.darkOkInk : AppColors.ok;
    final warnTone = dark ? AppColors.darkWarnInk : AppColors.warn;
    final badTone = dark ? AppColors.darkBadInk : AppColors.bad;
    final varianceBg = dark
        ? (diff < 0
            ? AppColors.darkBadSurface
            : (diff > 0 ? AppColors.darkWarnSurface : AppColors.darkOkSurface))
        : (diff < 0
            ? AppColors.badSurface
            : (diff > 0 ? AppColors.warnSurface : AppColors.okSurface));

    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Cash count',
      guidance: const [
        'Confirm the opening cash carried from the last count.',
        'Count each denomination and enter the number of notes.',
        'Review the difference and explain any shortage or extra cash before saving.'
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
            const Text('Cash count',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('${state.currentUser.displayName} · Cash in the safe',
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Copy shift summary',
            onPressed: () => ShiftSummaryExportDialog.show(context),
          ),
          if (widget.onOpenExpenseEntry != null)
            IconButton(
              icon: const Icon(Icons.receipt_long),
              tooltip: 'Record a safe expense',
              onPressed: widget.onOpenExpenseEntry,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 950),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OperationalPageHeader(
                    eyebrow: 'STATION OPERATIONS',
                    title: 'Count the cash in your safe',
                    description:
                        'Count the notes you have, then compare the total with the cash the station should hold.'),
                TextFormField(
                  initialValue: state.openingCash.toStringAsFixed(2),
                  decoration: const InputDecoration(
                      labelText: 'Opening physical cash (NGN)',
                      helperText:
                          'Carried from the previous count; confirm the actual opening float.'),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (value) {
                    final amount = double.tryParse(value.replaceAll(',', ''));
                    if (amount != null && amount.isFinite && amount >= 0)
                      state.setOpeningCash(amount);
                  },
                ),
                const SizedBox(height: 16),

                // Safe Drawer Inclusion & Exclusion Rules (TASK-013)
                Card(
                  elevation: 0,
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadii.dialogRadius,
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.rule_folder_outlined,
                                size: 18,
                                color: Theme.of(context).colorScheme.primary),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                'What goes in the cash count',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.check_circle_outline,
                                size: 16, color: okTone),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Count only the notes in the safe: opening cash, verified handovers and cash drops you have acknowledged.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.cancel_outlined,
                                size: 16, color: badTone),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Leave out cash still with attendants, unacknowledged drops, POS payments, transfers and cash already handed over for deposit.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 650;
                    return Flex(
                      direction: isNarrow ? Axis.vertical : Axis.horizontal,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Denominations Input
                        Expanded(
                          flex: isNarrow ? 0 : 6,
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '1. Count each type of note',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  ...denoms.map((d) {
                                    final count = state.cashCounts[d] ?? 0;
                                    final subtotal = d * count;
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 4),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 69,
                                            child: Text(
                                              CurrencyFormatter.formatNaira(d),
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 16),
                                            ),
                                          ),
                                          const SizedBox(width: AppSpacing.xs),
                                          Expanded(
                                            flex: 3,
                                            child: TextField(
                                              controller: _controllers[d],
                                              keyboardType:
                                                  TextInputType.number,
                                              inputFormatters: [
                                                FilteringTextInputFormatter
                                                    .digitsOnly
                                              ],
                                              decoration: InputDecoration(
                                                hintText: '0',
                                                errorText: _countErrors[d],
                                                errorMaxLines: 2,
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 8),
                                              ),
                                              onChanged: (val) =>
                                                  _onCountChanged(d, val),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            flex: 2,
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerRight,
                                              child: Text(
                                                CurrencyFormatter.formatNaira(
                                                    subtotal),
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 15,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurface,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                  Divider(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outlineVariant),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.spaceBetween,
                                    children: [
                                      const Text('Total cash counted',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold)),
                                      Text(
                                        CurrencyFormatter.formatNaira(counted),
                                        style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        if (!isNarrow) const SizedBox(width: AppSpacing.md),

                        // Right: Live Expected Cash Equation Card
                        Expanded(
                          flex: isNarrow ? 0 : 5,
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '2. Compare with expected cash',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Opening Balance',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                                  ),
                                  _buildEqRow(
                                      'Opening cash in the safe',
                                      CurrencyFormatter.formatNaira(
                                          state.openingCash)),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Expected Inflows',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                                  ),
                                  _buildEqRow(
                                      '+ Interim drops (shift not yet verified)',
                                      CurrencyFormatter.formatNaira(state
                                          .totalInterimDropsForSafeReconciliation),
                                      isGreen: true),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                        left: 8, bottom: 4),
                                    child: Text(
                                      'Drops belonging to a verified shift are already included in the verified handover line above.',
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant),
                                    ),
                                  ),
                                  _buildEqRow(
                                      '+ Verified shift closing cash handovers',
                                      CurrencyFormatter.formatNaira(state
                                          .totalCashReceiptsForSafeReconciliation),
                                      isGreen: true),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Eligible Deductions',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                                  ),
                                  _buildEqRow(
                                      '− Disbursed safe expenses',
                                      CurrencyFormatter.formatNaira(
                                          state.totalPhysicalCashExpenses)),
                                  if (state.totalPendingCashExpenses > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                          left: 8, bottom: 4),
                                      child: Row(
                                        children: [
                                          Icon(Icons.info_outline,
                                              size: 14, color: warnTone),
                                          const SizedBox(width: 4),
                                          Expanded(
                                              child: Text(
                                            '(${CurrencyFormatter.formatNaira(state.totalPendingCashExpenses)} pending manager approval)',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: warnTone,
                                                fontWeight: FontWeight.w600),
                                          )),
                                        ],
                                      ),
                                    ),
                                  _buildEqRow(
                                      '− Handed over for bank deposit',
                                      CurrencyFormatter.formatNaira(
                                          state.totalHandedOverDeposits)),
                                  Divider(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outlineVariant),
                                  _buildEqRow(
                                      '− Admin handovers and cash salaries',
                                      CurrencyFormatter.formatNaira(
                                          state.otherCashOutflows)),
                                  _buildEqRow('Expected cash balance',
                                      CurrencyFormatter.formatNaira(expected),
                                      isBold: true),
                                  const SizedBox(height: AppSpacing.md),

                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    spacing: 16,
                                    runSpacing: 6,
                                    children: [
                                      Text('Counted in safe',
                                          style: TextStyle(
                                              fontSize: 15,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant)),
                                      Text(
                                        CurrencyFormatter.formatNaira(counted),
                                        style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  // Variance banner with icon + word (not colour alone)
                                  Container(
                                    width: double.infinity,
                                    padding:
                                        const EdgeInsets.all(AppSpacing.sm),
                                    decoration: BoxDecoration(
                                      color: varianceBg,
                                      borderRadius: AppRadii.cardRadius,
                                      border: Border.all(
                                        color: diff < 0
                                            ? badTone
                                            : (diff > 0 ? warnTone : okTone),
                                      ),
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        final varianceIcon = Icon(
                                          diff < 0
                                              ? Icons.remove_circle_outline
                                              : (diff > 0
                                                  ? Icons.add_circle_outline
                                                  : Icons.check_circle_outline),
                                          size: 24,
                                          color: diff < 0
                                              ? badTone
                                              : (diff > 0 ? warnTone : okTone),
                                        );
                                        final varianceText = Text(
                                          CurrencyFormatter.formatVariance(
                                              diff),
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w900,
                                            color: diff < 0
                                                ? badTone
                                                : (diff > 0 ? warnTone : okTone),
                                          ),
                                        );
                                        final varianceCopy = Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              diff < 0
                                                  ? 'Safe Drawer Variance — Shortage'
                                                  : (diff > 0
                                                      ? 'Safe Drawer Variance — Overage'
                                                      : 'Safe Drawer Variance — Balanced'),
                                              style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurface),
                                            ),
                                            Text(
                                              diff < 0
                                                  ? 'Counted cash is below the target closing cash.'
                                                  : (diff > 0
                                                      ? 'Counted cash is above the target closing cash.'
                                                      : 'Counted cash matches the target closing cash.'),
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant),
                                            ),
                                          ],
                                        );
                                        if (constraints.maxWidth < 340) {
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  varianceIcon,
                                                  const SizedBox(width: 10),
                                                  Expanded(child: varianceCopy),
                                                ],
                                              ),
                                              const SizedBox(height: 8),
                                              varianceText,
                                            ],
                                          );
                                        }
                                        return Row(
                                          children: [
                                            varianceIcon,
                                            const SizedBox(width: 10),
                                            Expanded(child: varianceCopy),
                                            const SizedBox(width: 10),
                                            varianceText,
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.lg),

                                  // Handed over deposits badge
                                  Container(
                                    width: double.infinity,
                                    padding:
                                        const EdgeInsets.all(AppSpacing.sm),
                                    decoration: BoxDecoration(
                                      color:
                                          Theme.of(context).colorScheme.surface,
                                      borderRadius: AppRadii.cardRadius,
                                      border: Border.all(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .outlineVariant),
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        const chip = StatusChip(
                                            label: 'Awaiting bank',
                                            type: ChipType.bank);
                                        final copy = Text(
                                          '${CurrencyFormatter.formatNaira(state.totalHandedOverDeposits)} handed over to bank, awaiting Director credit alert verification.',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant),
                                        );
                                        if (constraints.maxWidth < 320) {
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              chip,
                                              const SizedBox(height: 8),
                                              copy,
                                            ],
                                          );
                                        }
                                        return Row(
                                          children: [
                                            chip,
                                            const SizedBox(width: AppSpacing.xs),
                                            Expanded(child: copy),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      icon: const Icon(Icons.account_balance),
                                      label: const Text(
                                          'Hand Over Cash for Bank Deposit'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.bank,
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size(0, 48),
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 12),
                                      ),
                                      onPressed: counted > 0
                                          ? () =>
                                              _openBankDepositDialog(counted)
                                          : null,
                                    ),
                                  ),
                                  if (counted <= 0) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      'Count the physical notes in the safe before handing cash over to the bank.',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant),
                                    ),
                                  ],
                                  if (widget.onOpenExpenseEntry != null) ...[
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        icon: Icon(Icons.receipt_long,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface),
                                        label:
                                            const Text('Record a safe expense'),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 48),
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 12),
                                          side: BorderSide(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .outlineVariant),
                                        ),
                                        onPressed: widget.onOpenExpenseEntry,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    width: double.infinity,
                                    child: OutlinedButton.icon(
                                      icon: Icon(Icons.print_outlined,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary),
                                      label: const Text('Copy shift summary'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        minimumSize: const Size(0, 48),
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 12),
                                        side: BorderSide(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary),
                                      ),
                                      onPressed: () =>
                                          ShiftSummaryExportDialog.show(
                                              context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                _buildCashCountHistoryCard(),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
              top: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  icon: _savingCount
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.onPrimary))
                      : const Icon(Icons.lock_clock),
                  onPressed: _savingCount ? null : _saveCount,
                  style:
                      ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                  label: Text(_savingCount ? 'Saving…' : 'Save cash count'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEqRow(String title, String val,
      {bool isBold = false, bool isGreen = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                  fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
                  color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              val,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isGreen
                    ? (Theme.of(context).brightness == Brightness.dark
                        ? AppColors.darkOkInk
                        : AppColors.ok)
                    : Theme.of(context).colorScheme.onSurface,
                fontSize: isBold ? 16 : 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCashCountHistoryCard() {
    final history = state.cashCountHistory;
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Previous daily cash counts (${history.length})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Historical end-of-day physical counts compared against expected safe cash.',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (history.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No previous daily cash counts recorded yet.',
                  style:
                      TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                ),
              )
            else
              for (var i = 0; i < history.length && i < 15; i++) ...[
                if (i > 0) const Divider(height: 16),
                Builder(builder: (_) {
                  final row = history[i];
                  final date = row['business_date']?.toString() ?? 'Unknown day';
                  final counted =
                      (row['physical_total_counted'] as num?)?.toDouble() ?? 0;
                  final expected =
                      (row['expected_closing_cash'] as num?)?.toDouble() ?? 0;
                  final diff = counted - expected;
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showCashCountDetail(row),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(date,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 2),
                                Text(
                                  'Counted ${CurrencyFormatter.formatNaira(counted)} · Expected ${CurrencyFormatter.formatNaira(expected)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusChip(
                            label: diff.abs() < 1
                                ? 'Balanced'
                                : '${diff > 0 ? '+' : '−'}${CurrencyFormatter.formatNaira(diff.abs())}',
                            type: diff.abs() < 1
                                ? ChipType.ok
                                : (diff > 0 ? ChipType.warn : ChipType.bad),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right,
                              size: 18, color: colors.onSurfaceVariant),
                        ],
                      ),
                    ),
                  );
                }),
              ],
          ],
        ),
      ),
    );
  }

  void _showCashCountDetail(Map<String, dynamic> row) {
    final date = row['business_date']?.toString() ?? 'Unknown day';
    final counted = (row['physical_total_counted'] as num?)?.toDouble() ?? 0;
    final expected = (row['expected_closing_cash'] as num?)?.toDouble() ?? 0;
    final variance = (row['variance_amount'] as num?)?.toDouble() ??
        (counted - expected);
    final receipts = (row['shift_cash_receipts'] as num?)?.toDouble() ?? 0;
    final expenses = (row['cash_expenses_paid'] as num?)?.toDouble() ?? 0;
    final denomFields = <MapEntry<int, String>>[
      const MapEntry(1000, 'count_1000'),
      const MapEntry(500, 'count_500'),
      const MapEntry(200, 'count_200'),
      const MapEntry(100, 'count_100'),
      const MapEntry(50, 'count_50'),
      const MapEntry(20, 'count_20'),
      const MapEntry(10, 'count_10'),
    ];
    final nonZeroDenoms = denomFields
        .map((e) => MapEntry(e.key, (row[e.value] as num?)?.toInt() ?? 0))
        .where((e) => e.value > 0)
        .toList();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Daily cash count · $date'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _detailLine('Physical counted',
                  CurrencyFormatter.formatNaira(counted)),
              _detailLine(
                  'Expected safe cash', CurrencyFormatter.formatNaira(expected)),
              _detailLine('Cash receipts',
                  CurrencyFormatter.formatNaira(receipts)),
              _detailLine('Cash expenses paid',
                  CurrencyFormatter.formatNaira(expenses)),
              _detailLine(
                'Variance',
                variance.abs() < 1
                    ? 'Balanced'
                    : '${variance > 0 ? '+' : '−'}${CurrencyFormatter.formatNaira(variance.abs())}',
              ),
              if (nonZeroDenoms.isNotEmpty) ...[
                const Divider(height: 20),
                const Text('Denomination breakdown',
                    style:
                        TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                for (final entry in nonZeroDenoms)
                  _detailLine(
                    '₦${entry.key} × ${entry.value}',
                    CurrencyFormatter.formatNaira(
                        (entry.key * entry.value).toDouble()),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _detailLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(width: 16),
          Text(value,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
