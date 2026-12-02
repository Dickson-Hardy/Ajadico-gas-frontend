import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/restricted_access_view.dart';
import '../../core/widgets/evidence_preview_dialog.dart';
import '../../core/widgets/operations_workspace.dart';
import '../../models/bank_deposit.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../../core/theme/semantic_tones.dart';
import '../../core/utils/date_time_formatter.dart';
import '../../core/theme/app_spacing.dart';

class BankDepositVerificationScreen extends StatefulWidget {
  final VoidCallback onBack;

  const BankDepositVerificationScreen({super.key, required this.onBack});

  @override
  State<BankDepositVerificationScreen> createState() =>
      _BankDepositVerificationScreenState();
}

class _BankDepositVerificationScreenState
    extends State<BankDepositVerificationScreen> {
  final state = StationAppState.instance;
  final Set<String> _processingIds = {};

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

  Future<void> _confirmDeposit(BankDepositRecord dep) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dlgScheme = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: const Text('Confirm bank credit alert?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${CurrencyFormatter.formatNaira(dep.amount)}',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                    color: dlgScheme.onSurface),
              ),
              const SizedBox(height: 6),
              Text(
                'Depositor: ${dep.cashierName}',
                style: TextStyle(fontSize: 14, color: dlgScheme.onSurface),
              ),
              Text(
                '${dep.stationName} · ${dep.bankName}',
                style:
                    TextStyle(fontSize: 13, color: dlgScheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Dual-custody action: Confirming locks this deposit into the company financial ledger under Director authority (${state.currentUser.fullName}) as matched against the official bank credit statement.',
                style:
                    TextStyle(fontSize: 12, color: dlgScheme.onSurfaceVariant),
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
                backgroundColor: AppColors.bank,
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 48),
              ),
              child:
                  const Text('Confirm Deposit', style: TextStyle(fontSize: 13)),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await _runDepositAction(dep);
  }

  Future<void> _runDepositAction(BankDepositRecord dep) async {
    setState(() => _processingIds.add(dep.id));
    try {
      final ok = await state.confirmBankDeposit(dep.id);
      if (mounted) {
        if (ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.ok,
              behavior: SnackBarBehavior.floating,
              content: Text(
                'Deposit ${dep.id} of ${CurrencyFormatter.formatNaira(dep.amount)} confirmed against bank credit alert by Director.',
              ),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: AppColors.bad,
              behavior: SnackBarBehavior.floating,
              content: Text('Failed to confirm deposit. Please retry.'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Failed to confirm deposit: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _processingIds.remove(dep.id));
    }
  }

  void _showTellerSlip(BankDepositRecord deposit) {
    EvidencePreviewDialog.show(context,
        title: 'Teller slip', reference: deposit.slipUrl);
  }

  Widget _buildRestrictedAccess() {
    return RestrictedAccessView(
      title: 'Lodgement approvals',
      message:
          'Dual-custody bank credit verification is limited to the Director role.',
      onBack: widget.onBack,
    );
  }

  Future<void> _flagDiscrepancyDialog(BankDepositRecord dep) async {
    final textController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final dlgScheme = Theme.of(ctx).colorScheme;
        final dlgDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final notes = textController.text.trim();
            final canSubmit = notes.isNotEmpty;
            return AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      color: semanticBad(context)),
                  const SizedBox(width: AppSpacing.xs),
                  const Text('Flag Deposit Discrepancy'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'You are flagging ${CurrencyFormatter.formatNaira(dep.amount)} remitted by ${dep.cashierName} for ${dep.stationName}.',
                    style: TextStyle(
                        fontSize: 13, color: dlgScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text('Discrepancy Reason / Audit Note *',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: dlgScheme.onSurface)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: textController,
                    maxLines: 3,
                    autofocus: true,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      hintText:
                          'e.g. Credit alert not received on corporate statement; or amount credited is short by ₦50,000.',
                    ),
                  ),
                  if (!canSubmit)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'A discrepancy reason is required before flagging.',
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
                            'Dual-custody audit trail: Discrepancy flagged under Director review (${state.currentUser.fullName}) and returned to the cashier queue.',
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
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.bad,
                    foregroundColor: dlgScheme.onPrimary,
                  ),
                  onPressed: () async {
                    if (notes.isEmpty) return;
                    Navigator.pop(ctx, notes);
                  },
                  child: const Text('Flag Discrepancy'),
                ),
              ],
            );
          },
        );
      },
    );
    textController.dispose();
    if (reason == null || reason.isEmpty || !mounted) return;
    setState(() => _processingIds.add(dep.id));
    try {
      final ok = await state.flagBankDepositDiscrepancy(dep.id, reason);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text(ok
                ? 'Lodgement flagged for review.'
                : 'Could not flag the deposit. Reconnect and retry.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Failed to flag deposit: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _processingIds.remove(dep.id));
    }
  }

  String _statusFilter = 'Awaiting';
  String _search = '';

  bool _matchesStatus(BankDepositRecord deposit) => switch (_statusFilter) {
        'Awaiting' => !deposit.isConfirmed && deposit.status != 'discrepancy',
        'Confirmed' => deposit.isConfirmed,
        'Flagged' => deposit.status == 'discrepancy',
        _ => true,
      };

  Widget _depositActions(BankDepositRecord deposit) {
    final processing = _processingIds.contains(deposit.id);
    return Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
              tooltip: 'View teller slip',
              onPressed: () => _showTellerSlip(deposit),
              icon: const Icon(Icons.attach_file, size: 18)),
          if (deposit.status == 'discrepancy')
            Tooltip(
              message:
                  'Flagged for a discrepancy. Resolve it before confirming.',
              child: const StatusChip(label: 'Flagged', type: ChipType.bad),
            )
          else if (!deposit.isConfirmed) ...[
            OutlinedButton(
                onPressed:
                    processing ? null : () => _flagDiscrepancyDialog(deposit),
                child: const Text('Flag')),
            ElevatedButton(
                onPressed: processing ? null : () => _confirmDeposit(deposit),
                child: Text(processing ? 'Saving…' : 'Confirm')),
          ] else
            Tooltip(
                message: 'Confirmed by ${deposit.confirmedBy ?? 'Director'}',
                child: Icon(Icons.check_circle_outline,
                    size: 19, color: semanticOk(context))),
        ]);
  }

  @override
  Widget build(BuildContext context) {
    if (state.currentUser.role != UserRole.director)
      return _buildRestrictedAccess();
    final colors = Theme.of(context).colorScheme;
    final deposits = state.deposits;
    final pending = deposits
        .where((d) => !d.isConfirmed && d.status != 'discrepancy')
        .toList();
    final confirmed = deposits.where((d) => d.isConfirmed).toList();
    final flagged = deposits.where((d) => d.status == 'discrepancy').toList();
    final filtered = deposits
        .where((d) =>
            _matchesStatus(d) &&
            '${d.bankName} ${d.tellerNumber ?? ''} ${d.cashierName} ${d.stationName}'
                .toLowerCase()
                .contains(_search.toLowerCase()))
        .toList();
    final metrics = [
      WorkspaceMetric(
          label: 'Awaiting confirmation',
          value: CurrencyFormatter.formatNaira(
              pending.fold(0.0, (sum, d) => sum + d.amount)),
          detail: '${pending.length} deposits'),
      WorkspaceMetric(
          label: 'Confirmed deposits',
          value: CurrencyFormatter.formatNaira(
              confirmed.fold(0.0, (sum, d) => sum + d.amount)),
          detail: '${confirmed.length} deposits'),
      WorkspaceMetric(
          label: 'Flagged for review',
          value: CurrencyFormatter.formatNaira(
              flagged.fold(0.0, (sum, d) => sum + d.amount)),
          detail: '${flagged.length} deposits',
          color: flagged.isEmpty
              ? null
              : Theme.of(context).brightness == Brightness.dark
                  ? AppColors.darkBadInk
                  : AppColors.bad),
    ];
    return OperationalFormScaffold(
      stationName: 'Company workspace',
      taskTitle: 'Confirm bank deposits',
      guidance: const [
        'Find the cash handover and its supporting evidence.',
        'Match the amount and reference with the bank credit alert.',
        'Confirm only money received by the bank, or flag a difference for review.'
      ],
      appBar: WorkspaceAppBar(
        context: context,
        automaticallyImplyLeading: false,
        leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onBack),
        title: const Text('Lodgement approvals'),
        actions: [
          IconButton(
              tooltip: 'Refresh records',
              onPressed: state.isSyncingWithRemote
                  ? null
                  : () => state.syncWithSupabase(),
              icon: const Icon(Icons.refresh)),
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
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const OperationalPageHeader(
                        eyebrow: 'BANK DEPOSITS',
                        title: 'Confirm money received by the bank',
                        description:
                            'Match each cash handover with a bank credit alert. Handover evidence alone does not confirm receipt.'),
                    LayoutBuilder(builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 760
                          ? 3
                          : constraints.maxWidth >= 500
                              ? 2
                              : 1;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 12) / columns;
                      return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: metrics
                              .map((m) => SizedBox(width: width, child: m))
                              .toList());
                    }),
                    const SizedBox(height: AppSpacing.md),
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
                          Row(
                            children: [
                              Icon(Icons.shield_outlined,
                                  size: 16, color: colors.primary),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Text(
                                  'Check deposits against bank alerts',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: colors.onSurface),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Station: ${state.currentStationName}',
                            style: TextStyle(
                                fontSize: 11, color: colors.onSurfaceVariant),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'The cashier records the handover. The Director checks the bank credit alert before confirming that the money arrived.',
                            style: TextStyle(
                                fontSize: 11, color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                        spacing: 8,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final filter in [
                            'Awaiting',
                            'Confirmed',
                            'Flagged',
                            'All'
                          ])
                            ChoiceChip(
                                label: Text(filter),
                                selected: _statusFilter == filter,
                                onSelected: (_) =>
                                    setState(() => _statusFilter = filter)),
                          SizedBox(
                              width: 260,
                              child: TextField(
                                decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.search, size: 18),
                                    hintText: 'Search bank, teller or bearer'),
                                onChanged: (value) =>
                                    setState(() => _search = value.trim()),
                              )),
                        ]),
                    const SizedBox(height: AppSpacing.lg),
                    WorkspaceSection(
                      title: 'Lodgement records',
                      subtitle:
                          '${filtered.length} matching records · ${state.currentStationName}',
                      child: filtered.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(36),
                              child: Column(children: [
                                Icon(Icons.account_balance_outlined,
                                    size: 30, color: colors.onSurfaceVariant),
                                const SizedBox(height: AppSpacing.sm),
                                const Text('No matching deposits',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600)),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                    deposits.isEmpty
                                        ? 'Cash handovers recorded at the station appear here for review.'
                                        : 'Choose another status or adjust your search.',
                                    textAlign: TextAlign.center,
                                    style:
                                        Theme.of(context).textTheme.bodySmall),
                              ]))
                          : LayoutBuilder(builder: (context, constraints) {
                              if (constraints.maxWidth < 720) {
                                return Column(children: [
                                  for (var i = 0; i < filtered.length; i++) ...[
                                    if (i > 0)
                                      Divider(
                                          height: 1,
                                          color: colors.outlineVariant),
                                    Padding(
                                        padding: const EdgeInsets.all(18),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                  CurrencyFormatter.formatNaira(
                                                      filtered[i].amount),
                                                  style: const TextStyle(
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.w700)),
                                              const SizedBox(height: 6),
                                              Text(
                                                  '${filtered[i].bankName} · ${filtered[i].tellerNumber ?? 'No teller reference'}'),
                                              const SizedBox(height: 4),
                                              Text(
                                                  '${filtered[i].cashierName} · ${formatDateAndTime(filtered[i].handedOverAt)}',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall),
                                              if (filtered[i]
                                                      .directorNotes
                                                      ?.isNotEmpty ==
                                                  true) ...[
                                                const SizedBox(height: 6),
                                                Text(filtered[i].directorNotes!,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall),
                                              ],
                                              const SizedBox(
                                                  height: AppSpacing.sm),
                                              _depositActions(filtered[i]),
                                            ])),
                                  ],
                                ]);
                              }
                              return SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: DataTable(
                                    dataRowMinHeight: 68,
                                    dataRowMaxHeight: 92,
                                    columns: const [
                                      DataColumn(
                                          label: Text('BANK / REFERENCE')),
                                      DataColumn(label: Text('BEARER')),
                                      DataColumn(label: Text('HANDOVER')),
                                      DataColumn(
                                          label: Text('AMOUNT'), numeric: true),
                                      DataColumn(label: Text('STATUS')),
                                      DataColumn(label: Text('REVIEW')),
                                    ],
                                    rows: filtered
                                        .map((d) => DataRow(cells: [
                                              DataCell(Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(d.bankName,
                                                        style: const TextStyle(
                                                            fontWeight:
                                                                FontWeight
                                                                    .w600)),
                                                    Text(
                                                        d.tellerNumber ??
                                                            'No teller reference',
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .bodySmall),
                                                  ])),
                                              DataCell(Text(d.cashierName)),
                                              DataCell(Text(formatDateAndTime(
                                                  d.handedOverAt))),
                                              DataCell(Text(
                                                  CurrencyFormatter.formatNaira(
                                                      d.amount),
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600))),
                                              DataCell(StatusChip(
                                                  label: d.isConfirmed
                                                      ? 'Confirmed'
                                                      : d.status ==
                                                              'discrepancy'
                                                          ? 'Flagged'
                                                          : 'Awaiting',
                                                  type: d.isConfirmed
                                                      ? ChipType.ok
                                                      : d.status ==
                                                              'discrepancy'
                                                          ? ChipType.bad
                                                          : ChipType.warn)),
                                              DataCell(_depositActions(d)),
                                            ]))
                                        .toList(),
                                  ));
                            }),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ]),
            )),
      ),
    );
  }
}
