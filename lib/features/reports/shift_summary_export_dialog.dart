import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/ajadico_logo.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/shift_adjustment_ledger.dart';
import '../../core/theme/app_spacing.dart';

/// Shift Summary Export & Print Modal Dialog (BRD v3 §5.3, §5.5, §6.1)
///
/// Provides a comprehensive, production-grade shift audit report for:
/// - Station Cashiers (closing cash count & bank deposit sign-off)
/// - Branch Managers (shift verification, meter sales, and tank dip reconciliation)
/// - Central Auditors (Excel/CSV copy-paste and print-ready summary)
class ShiftSummaryExportDialog extends StatelessWidget {
  const ShiftSummaryExportDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => const ShiftSummaryExportDialog(),
    );
  }

  String _generateCsv(StationAppState state) {
    String cell(String value) {
      final safe = RegExp(r'^[=+@\-\t\r]').hasMatch(value) ? "'$value" : value;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final buffer = StringBuffer();
    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    buffer.writeln('AJADICO ENERGY LIMITED - FORECOURT SHIFT SUMMARY AUDIT');
    buffer.writeln('Station Name,"${state.currentStationName}"');
    buffer.writeln('Station Code,"${state.currentStationCode}"');
    buffer.writeln('Audit Date,"$dateStr"');
    buffer.writeln(
        'Audited By,"${state.currentUser.displayName} (${state.currentUser.role.name.toUpperCase()})"');
    buffer.writeln('');

    // 1. Pump Meter Reconciliation
    buffer.writeln('SECTION 1: PUMP METER SALES RECONCILIATION');
    buffer.writeln(
        'Pump ID,Pump,Product,Opening Reading,Closing Reading,Litres Sold,Price (NGN),Expected Sales Value (NGN)');
    double totalLitres = 0.0;
    double totalExpectedValue = 0.0;
    for (var n in state.nozzles) {
      buffer.writeln(
          '${cell(n.id)},${cell(n.label)},"${n.productName}",${n.openingReading},${n.closingReading ?? ''},${n.litresSold},${n.pricePerLitre},${n.salesValue}');
      totalLitres += n.litresSold;
      totalExpectedValue += n.salesValue;
    }
    buffer.writeln('TOTAL,,,,,$totalLitres,,$totalExpectedValue');
    buffer.writeln('');

    // 2. Attendant Remittances
    buffer.writeln('SECTION 2: FORECOURT ATTENDANT REMITTANCES');
    buffer.writeln(
        'Attendant Name,Status,Expected Collectible Sales,Cash Declared,POS Card,POS Transfer,Bank Transfer,Credit Sales,Approved Pump Expenses,Approved Non-sale Fuel,Total Accounted For,Variance');
    for (var sub in state.submissions) {
      final totalDecl = sub.totalMoneyDeclared +
          sub.creditSalesDeclared +
          sub.approvedPumpExpenses;
      buffer.writeln(
          '${cell(sub.attendantName)},${cell(sub.status)},${sub.expectedSalesValue},${sub.cashDeclared},${sub.posCardDeclared},${sub.posTransferDeclared},${sub.bankTransferDeclared},${sub.creditSalesDeclared},${sub.approvedPumpExpenses},${sub.approvedNonSaleFuel},$totalDecl,${sub.variance}');
    }
    buffer.writeln('');

    // 3. Physical Safe Cash Flow
    buffer.writeln('SHIFT-LINKED EXPENSES AND NON-SALE FUEL');
    buffer.writeln(
        'Shift,Attendant,Type,Category,Reason,Amount,Litres,Status,Reviewer,Review Notes');
    for (final entry in state.shiftAdjustments) {
      buffer.writeln(
          '${cell(entry.shiftId)},${cell(entry.attendantName)},${cell(entry.label)},${cell(entry.category)},${cell(entry.reason)},${entry.amount},${entry.litres},${cell(entry.statusLabel)},${cell(entry.reviewedBy ?? '')},${cell(entry.reviewNotes ?? '')}');
    }
    buffer.writeln('');
    buffer.writeln('SECTION 3: PHYSICAL CASH SAFE RECONCILIATION');
    buffer.writeln('Item,Amount (NGN)');
    buffer.writeln('Opening Cash Safe,${state.openingCash}');
    buffer.writeln(
        'Interim Cash Drops (Shift Not Yet Verified),${state.totalInterimDropsForSafeReconciliation}');
    buffer.writeln(
        'Verified Cash Receipts,${state.totalCashReceiptsForSafeReconciliation}');
    buffer
        .writeln('Approved Cash Expenses,-${state.totalPhysicalCashExpenses}');
    buffer.writeln(
        'Handed Over for Bank Deposit,-${state.totalHandedOverDeposits}');
    buffer.writeln(
        'Admin Handovers and Cash Salaries,-${state.otherCashOutflows}');
    buffer.writeln('Expected Closing Safe Cash,${state.expectedClosingCash}');
    buffer.writeln('Actual Physical Counted Cash,${state.totalCountedCash}');
    buffer.writeln('Cash Drawer Variance,${state.cashDrawerVariance}');
    buffer.writeln('');

    // 4. Denomination Breakdown
    buffer.writeln('SECTION 4: PHYSICAL DENOMINATIONS');
    buffer.writeln('Denomination (NGN),Note Count,Subtotal (NGN)');
    final denoms = [1000, 500, 200, 100, 50, 20, 10];
    for (var d in denoms) {
      final count = state.cashCounts[d] ?? 0;
      buffer.writeln('$d,$count,${d * count}');
    }
    buffer.writeln('');

    // 5. Underground Tanks
    buffer.writeln('SECTION 5: UNDERGROUND FUEL TANKS');
    buffer.writeln(
        'Tank Code,Product,Capacity (L),Physical Dip (L),Book Stock (L),Variance (L),Ullage (L)');
    for (var t in state.tanks) {
      buffer.writeln(
          '"${t.code}","${t.product}",${t.capacity},${t.physicalDip},${t.bookStock},${t.variance},${t.capacity - t.physicalDip}');
    }

    return buffer.toString();
  }

  String _generateTextSummary(StationAppState state) {
    final buffer = StringBuffer();
    final now = DateTime.now();

    buffer.writeln('====================================================');
    buffer.writeln('        AJADICO ENERGY - SHIFT AUDIT REPORT        ');
    buffer.writeln('====================================================');
    buffer.writeln(
        'Station: ${state.currentStationName} (${state.currentStationCode})');
    buffer.writeln(
        'Date:    ${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}');
    buffer.writeln(
        'Auditor: ${state.currentUser.displayName} [${state.currentUser.role.name.toUpperCase()}]');
    buffer.writeln('----------------------------------------------------');

    buffer.writeln('\n[1. FUEL SALES & PUMP DISPENSING]');
    double totalLitres = 0.0;
    double totalExpected = 0.0;
    for (var n in state.nozzles) {
      buffer.writeln(
          ' ${n.label} (${n.productName}): ${n.litresSold.toStringAsFixed(1)}L @ ${CurrencyFormatter.formatNaira(n.pricePerLitre)} = ${CurrencyFormatter.formatNaira(n.salesValue)}');
      totalLitres += n.litresSold;
      totalExpected += n.salesValue;
    }
    buffer.writeln(
        ' TOTAL METER SALES: ${totalLitres.toStringAsFixed(1)} Litres | ${CurrencyFormatter.formatNaira(totalExpected)}');

    buffer.writeln('\n[2. ATTENDANT REMITTANCES]');
    if (state.submissions.isEmpty) {
      buffer.writeln(' No end-of-shift attendant submissions in queue.');
    } else {
      for (var sub in state.submissions) {
        buffer.writeln(' Attendant: ${sub.attendantName} [${sub.status}]');
        buffer.writeln(
            '   Expected: ${CurrencyFormatter.formatNaira(sub.expectedSalesValue)}');
        buffer.writeln(
            '   Approved pump expenses: ${CurrencyFormatter.formatNaira(sub.approvedPumpExpenses)}');
        buffer.writeln(
            '   Approved non-sale fuel: ${CurrencyFormatter.formatNaira(sub.approvedNonSaleFuel)}');
        buffer.writeln(
            '   Cash Declared: ${CurrencyFormatter.formatNaira(sub.cashDeclared)} | POS: ${CurrencyFormatter.formatNaira(sub.posCardDeclared + sub.posTransferDeclared)}');
        buffer.writeln(
            '   Variance: ${CurrencyFormatter.formatVariance(sub.variance)}');
      }
    }

    buffer.writeln('\n[3. CASH SAFE RECONCILIATION]');
    buffer.writeln('\n[SHIFT EXPENSES AND NON-SALE FUEL]');
    for (final entry in state.shiftAdjustments) {
      buffer.writeln(
          ' ${entry.attendantName} | ${entry.label} | ${CurrencyFormatter.formatNaira(entry.amount)} | ${entry.statusLabel} | ${entry.reason}');
    }
    buffer.writeln(
        ' Opening Safe:        ${CurrencyFormatter.formatNaira(state.openingCash)}');
    buffer.writeln(
        ' + Interim Drops:     ${CurrencyFormatter.formatNaira(state.totalInterimDropsForSafeReconciliation)}');
    buffer.writeln(
        ' + Cash Receipts:     ${CurrencyFormatter.formatNaira(state.totalCashReceiptsForSafeReconciliation)}');
    buffer.writeln(
        ' - Cash Expenses:     ${CurrencyFormatter.formatNaira(state.totalPhysicalCashExpenses)}');
    buffer.writeln(
        ' - Bank Handover:     ${CurrencyFormatter.formatNaira(state.totalHandedOverDeposits)}');
    buffer.writeln(
        ' - Admin/Cash Salary: ${CurrencyFormatter.formatNaira(state.otherCashOutflows)}');
    buffer.writeln(
        ' Expected Closing:    ${CurrencyFormatter.formatNaira(state.expectedClosingCash)}');
    buffer.writeln(
        ' Physical Counted:    ${CurrencyFormatter.formatNaira(state.totalCountedCash)}');
    buffer.writeln(
        ' Drawer Variance:     ${CurrencyFormatter.formatVariance(state.cashDrawerVariance)}');

    buffer.writeln('\n[4. UNDERGROUND STORAGE TANKS]');
    for (var t in state.tanks) {
      buffer.writeln(
          ' Tank ${t.code} (${t.product}): Dip ${t.physicalDip.toStringAsFixed(0)}L | Book ${t.bookStock.toStringAsFixed(0)}L | Var ${t.variance.toStringAsFixed(0)}L');
    }

    buffer.writeln('\n====================================================');
    buffer.writeln('SIGN-OFF SIGNATURES:');
    buffer.writeln('Cashier:   ____________________');
    buffer.writeln('Manager:   ____________________');
    buffer.writeln('Director:  ____________________');
    buffer.writeln('====================================================');

    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final state = StationAppState.instance;
    final now = DateTime.now();
    final denoms = [1000, 500, 200, 100, 50, 20, 10];
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final toneOk = dark ? AppColors.darkOkInk : AppColors.ok;
    final toneBad = dark ? AppColors.darkBadInk : AppColors.bad;
    final toneBlue = dark ? AppColors.darkBankInk : AppColors.bank;
    final panelColor = dark ? AppColors.darkInput : AppColors.lightBackground;
    final borderColor = scheme.outlineVariant;

    Widget buildSectionHeader(String title, IconData icon) {
      return Row(
        children: [
          Icon(icon, size: 18, color: scheme.primary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: scheme.onSurface),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }

    Widget buildTableHeader(String text) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text(text,
            style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: scheme.onSurface)),
      );
    }

    Widget buildTableCell(String text,
        {bool isBold = false, Color? textColor}) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: textColor ?? scheme.onSurface,
          ),
        ),
      );
    }

    Widget buildSummaryRow(String label, String value,
        {bool isBold = false,
        bool isGreen = false,
        bool isRed = false,
        bool isBlue = false,
        Color? textColor}) {
      Color valColor = textColor ?? scheme.onSurface;
      if (isGreen) valColor = toneOk;
      if (isRed) valColor = toneBad;
      if (isBlue) valColor = toneBlue;

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
                    color: scheme.onSurface),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(value,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: valColor)),
          ],
        ),
      );
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850, maxHeight: 850),
        child: Column(
          children: [
            // Header Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: const BoxDecoration(
                color: AppColors.ink,
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.print_outlined,
                      color: Colors.white, size: 24),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Shift Summary & Audit Report',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${state.currentStationName} · ${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    tooltip: 'Close shift summary',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Scrollable Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Meta Card
                    if (state.shiftAdjustments.isNotEmpty) ...[
                      const Text('Shift expenses & non-sale fuel',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: AppSpacing.xs),
                      ShiftAdjustmentLedger(entries: state.shiftAdjustments),
                    ],
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: AppRadii.dialogRadius,
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const AjadicoLogo.horizontal(
                                    size: 28, showSubtitle: true),
                                const SizedBox(height: 6),
                                Text(
                                  'Station Code: ${state.currentStationCode} · Forecourt Multi-Tank Branch',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Auditor: ${state.currentUser.displayName}',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: scheme.onSurface),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                  'Role: ${state.currentUser.role.name.toUpperCase()} · Certified',
                                  style:
                                      TextStyle(fontSize: 12, color: toneOk)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Section 1: Pump Meter Reconciliation
                    buildSectionHeader(
                        '1. Meter readings, litres & sales', Icons.speed),
                    const SizedBox(height: AppSpacing.xs),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 640),
                        child: Table(
                          border:
                              TableBorder.all(color: borderColor, width: 0.8),
                          columnWidths: const {
                            0: FlexColumnWidth(1.2),
                            1: FlexColumnWidth(1.2),
                            2: FlexColumnWidth(1.5),
                            3: FlexColumnWidth(1.5),
                            4: FlexColumnWidth(1.5),
                            5: FlexColumnWidth(2.0),
                          },
                          children: [
                            TableRow(
                              decoration: BoxDecoration(color: panelColor),
                              children: [
                                buildTableHeader('Pump'),
                                buildTableHeader('Product'),
                                buildTableHeader('Opening (L)'),
                                buildTableHeader('Closing (L)'),
                                buildTableHeader('Sold (L)'),
                                buildTableHeader('Expected Sales (₦)'),
                              ],
                            ),
                            ...state.nozzles.map((n) => TableRow(
                                  children: [
                                    buildTableCell('${n.label}'),
                                    buildTableCell(n.productName, isBold: true),
                                    buildTableCell(
                                        n.openingReading.toStringAsFixed(1)),
                                    buildTableCell(
                                        n.closingReading?.toStringAsFixed(1) ??
                                            '—'),
                                    buildTableCell(
                                        n.litresSold.toStringAsFixed(1),
                                        isBold: true),
                                    buildTableCell(
                                        CurrencyFormatter.formatNaira(
                                            n.salesValue),
                                        isBold: true),
                                  ],
                                )),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Section 2: Attendant Remittances
                    buildSectionHeader('2. Forecourt Attendant Remittances',
                        Icons.people_outline),
                    const SizedBox(height: AppSpacing.xs),
                    if (state.submissions.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: panelColor,
                          borderRadius: AppRadii.cardRadius,
                          border: Border.all(color: borderColor),
                        ),
                        child: Text(
                            'No attendant shift remittance closures submitted yet today.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.onSurfaceVariant)),
                      )
                    else
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 700),
                          child: Table(
                            border:
                                TableBorder.all(color: borderColor, width: 0.8),
                            columnWidths: const {
                              0: FlexColumnWidth(1.8),
                              1: FlexColumnWidth(1.3),
                              2: FlexColumnWidth(1.3),
                              3: FlexColumnWidth(1.5),
                              4: FlexColumnWidth(1.2),
                              5: FlexColumnWidth(1.3),
                              6: FlexColumnWidth(1.6),
                            },
                            children: [
                              TableRow(
                                decoration: BoxDecoration(color: panelColor),
                                children: [
                                  buildTableHeader('Attendant'),
                                  buildTableHeader('Expected (₦)'),
                                  buildTableHeader('Cash (₦)'),
                                  buildTableHeader('POS / Bank (₦)'),
                                  buildTableHeader('Credit (₦)'),
                                  buildTableHeader('Difference (₦)'),
                                  buildTableHeader('Status'),
                                ],
                              ),
                              ...state.submissions.map((sub) => TableRow(
                                    children: [
                                      buildTableCell(sub.attendantName,
                                          isBold: true),
                                      buildTableCell(
                                          CurrencyFormatter.formatNaira(
                                              sub.expectedSalesValue)),
                                      buildTableCell(
                                          CurrencyFormatter.formatNaira(
                                              sub.cashDeclared)),
                                      buildTableCell(
                                          CurrencyFormatter.formatNaira(
                                              sub.posCardDeclared +
                                                  sub.posTransferDeclared +
                                                  sub.bankTransferDeclared)),
                                      buildTableCell(
                                          CurrencyFormatter.formatNaira(
                                              sub.creditSalesDeclared)),
                                      buildTableCell(
                                        CurrencyFormatter.formatVariance(
                                            sub.variance),
                                        textColor: sub.variance < 0
                                            ? toneBad
                                            : (sub.variance > 0
                                                ? toneOk
                                                : scheme.onSurface),
                                        isBold: true,
                                      ),
                                      buildTableCell(sub.status),
                                    ],
                                  )),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),

                    // Section 3: Cash Safe Reconciliation & Denominations
                    buildSectionHeader(
                        '3. Cashier Safe & Physical Denomination Count',
                        Icons.point_of_sale),
                    const SizedBox(height: AppSpacing.xs),
                    LayoutBuilder(builder: (context, constraints) {
                      final safeCard = Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: AppRadii.cardRadius,
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          children: [
                            buildSummaryRow(
                                'Opening Safe Balance:',
                                CurrencyFormatter.formatNaira(
                                    state.openingCash)),
                            buildSummaryRow(
                                '+ Interim Drops (unverified shift):',
                                CurrencyFormatter.formatNaira(state
                                    .totalInterimDropsForSafeReconciliation),
                                isGreen: true),
                            buildSummaryRow(
                                '+ Verified Cash Receipts:',
                                CurrencyFormatter.formatNaira(state
                                    .totalCashReceiptsForSafeReconciliation),
                                isGreen: true),
                            buildSummaryRow(
                                '- Approved Cash Expenses:',
                                CurrencyFormatter.formatNaira(
                                    state.totalPhysicalCashExpenses),
                                isRed: true),
                            buildSummaryRow(
                                '- Bank Deposit Handover:',
                                CurrencyFormatter.formatNaira(
                                    state.totalHandedOverDeposits),
                                isBlue: true),
                            buildSummaryRow(
                                '- Admin Handovers / Cash Salaries:',
                                CurrencyFormatter.formatNaira(
                                    state.otherCashOutflows),
                                isRed: true),
                            Divider(color: borderColor),
                            buildSummaryRow(
                                'Target Expected Closing Safe:',
                                CurrencyFormatter.formatNaira(
                                    state.expectedClosingCash),
                                isBold: true),
                            buildSummaryRow(
                                'Actual Physical Count:',
                                CurrencyFormatter.formatNaira(
                                    state.totalCountedCash),
                                isBold: true),
                            buildSummaryRow(
                              'Safe difference:',
                              CurrencyFormatter.formatVariance(
                                  state.cashDrawerVariance),
                              isBold: true,
                              textColor: state.cashDrawerVariance < 0
                                  ? toneBad
                                  : (state.cashDrawerVariance > 0
                                      ? toneOk
                                      : scheme.onSurface),
                            ),
                          ],
                        ),
                      );
                      final denomCard = SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 260),
                          child: Table(
                            border:
                                TableBorder.all(color: borderColor, width: 0.8),
                            columnWidths: const {
                              0: FlexColumnWidth(1.2),
                              1: FlexColumnWidth(1.0),
                              2: FlexColumnWidth(1.6),
                            },
                            children: [
                              TableRow(
                                decoration: BoxDecoration(color: panelColor),
                                children: [
                                  buildTableHeader('Note'),
                                  buildTableHeader('Count'),
                                  buildTableHeader('Total (₦)'),
                                ],
                              ),
                              ...denoms.map((d) {
                                final count = state.cashCounts[d] ?? 0;
                                return TableRow(
                                  children: [
                                    buildTableCell(
                                        CurrencyFormatter.formatNaira(d)),
                                    buildTableCell('$count'),
                                    buildTableCell(
                                        CurrencyFormatter.formatNaira(
                                            d * count.toDouble())),
                                  ],
                                );
                              }),
                            ],
                          ),
                        ),
                      );
                      if (constraints.maxWidth < 560) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            safeCard,
                            const SizedBox(height: 14),
                            denomCard,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: safeCard),
                          const SizedBox(width: 14),
                          Expanded(flex: 2, child: denomCard),
                        ],
                      );
                    }),
                    const SizedBox(height: AppSpacing.md),

                    // Section 4: Underground Storage Tanks
                    buildSectionHeader(
                        '4. Underground Tanks (UST) Physical Dips & Ullage',
                        Icons.propane_tank_outlined),
                    const SizedBox(height: AppSpacing.xs),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 720),
                        child: Table(
                          border:
                              TableBorder.all(color: borderColor, width: 0.8),
                          columnWidths: const {
                            0: FlexColumnWidth(1.0),
                            1: FlexColumnWidth(1.0),
                            2: FlexColumnWidth(1.3),
                            3: FlexColumnWidth(1.4),
                            4: FlexColumnWidth(1.4),
                            5: FlexColumnWidth(1.3),
                            6: FlexColumnWidth(1.3),
                          },
                          children: [
                            TableRow(
                              decoration: BoxDecoration(color: panelColor),
                              children: [
                                buildTableHeader('Tank Code'),
                                buildTableHeader('Fuel'),
                                buildTableHeader('Capacity (L)'),
                                buildTableHeader('Physical Dip (L)'),
                                buildTableHeader('Calculated (L)'),
                                buildTableHeader('Difference (L)'),
                                buildTableHeader('Ullage (L)'),
                              ],
                            ),
                            ...state.tanks.map((t) => TableRow(
                                  children: [
                                    buildTableCell(t.code, isBold: true),
                                    buildTableCell(t.product),
                                    buildTableCell(
                                        CurrencyFormatter.formatLitres(
                                            t.capacity)),
                                    buildTableCell(
                                        CurrencyFormatter.formatLitres(
                                            t.physicalDip),
                                        isBold: true),
                                    buildTableCell(
                                        CurrencyFormatter.formatLitres(
                                            t.bookStock)),
                                    buildTableCell(
                                      '${t.variance >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres(t.variance.abs())}',
                                      textColor: t.hasDeficit
                                          ? toneBad
                                          : scheme.onSurface,
                                      isBold: true,
                                    ),
                                    buildTableCell(
                                        CurrencyFormatter.formatLitres(
                                            t.capacity - t.physicalDip)),
                                  ],
                                )),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // Signatures Block
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: panelColor,
                        borderRadius: AppRadii.cardRadius,
                        border: Border.all(color: borderColor),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          Widget signField(String role) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(role,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.onSurfaceVariant)),
                                  const SizedBox(height: AppSpacing.xl),
                                  Text('Sign: __________________________',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: scheme.onSurface)),
                                ],
                              );
                          const roles = [
                            'Cashier Booth Representative:',
                            'Branch Station Manager:',
                            'Central Director / Internal Audit:',
                          ];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('CERTIFICATION & AUDIT SIGN-OFF:',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: scheme.onSurface)),
                              const SizedBox(height: AppSpacing.md),
                              if (constraints.maxWidth < 700)
                                ...roles.map(
                                  (role) => Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: signField(role),
                                  ),
                                )
                              else
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: roles
                                      .map(
                                        (role) => Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                                right: 12),
                                            child: signField(role),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Bottom Actions Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(top: BorderSide(color: borderColor)),
                borderRadius:
                    const BorderRadius.vertical(bottom: Radius.circular(16)),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy_all, size: 18),
                    label: const Text('Copy Formatted Text'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48)),
                    onPressed: () {
                      final txt = _generateTextSummary(state);
                      Clipboard.setData(ClipboardData(text: txt));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Shift summary text copied to clipboard! Paste it wherever it is needed.'),
                          backgroundColor: AppColors.ink,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.table_chart, size: 18),
                    label: const Text('Copy Excel / CSV Data'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.ok,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () {
                      final csv = _generateCsv(state);
                      Clipboard.setData(ClipboardData(text: csv));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Shift Summary CSV copied to clipboard! Paste directly into Microsoft Excel or Google Sheets.'),
                          backgroundColor: AppColors.ok,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.ink,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
