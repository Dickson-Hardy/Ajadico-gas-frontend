import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import 'package:flutter/material.dart';
import '../../models/user_profile.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/operations_workspace.dart';
import '../../models/credit_customer.dart';
import '../../state/station_app_state.dart';
import '../../core/theme/app_spacing.dart';

class CreditCustomersScreen extends StatefulWidget {
  final VoidCallback onBack;

  const CreditCustomersScreen({super.key, required this.onBack});

  @override
  State<CreditCustomersScreen> createState() => _CreditCustomersScreenState();
}

class _CreditCustomersScreenState extends State<CreditCustomersScreen> {
  final state = StationAppState.instance;
  final TextEditingController _searchController = TextEditingController();
  String _statusFilter = 'All';

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    state.removeListener(_onStateChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  List<CreditCustomer> get _filteredCustomers {
    final query = _searchController.text.trim().toLowerCase();
    var list = state.creditCustomers;
    if (_statusFilter != 'All') {
      list = list
          .where((c) => switch (_statusFilter) {
                'Current' => c.status == CustomerCreditStatus.current,
                'Overdue' => c.status == CustomerCreditStatus.overdue,
                'Settled' => c.status == CustomerCreditStatus.settled,
                _ => true,
              })
          .toList();
    }
    if (query.isEmpty) return list;
    return list.where((c) => c.name.toLowerCase().contains(query)).toList();
  }

  void _showCreateResultSnackBar(String result) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: switch (result) {
          'created' => AppColors.ok,
          'queued' => AppColors.warn,
          _ => AppColors.bad,
        },
        behavior: SnackBarBehavior.floating,
        content: switch (result) {
          'created' => const Text('Customer added'),
          'queued' => const Text('Saved — will sync when online'),
          _ => const Text('Could not add customer'),
        },
      ),
    );
  }

  Future<void> _showAddCustomerDialog() async {
    final companyController = TextEditingController();
    final contactController = TextEditingController();
    final termsController = TextEditingController();
    final limitController = TextEditingController();
    String error = '';
    bool isSubmitting = false;
    bool requiresSlip = true;

    final route = DialogRoute<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Add credit customer'),
            content: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Company name *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: companyController,
                      decoration: const InputDecoration(
                          hintText: 'Registered company name'),
                      onChanged: (_) => setDialogState(() => error = ''),
                    ),
                    const SizedBox(height: 14),
                    const Text('Contact person *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: contactController,
                      decoration: const InputDecoration(
                          hintText: 'Contact person full name'),
                      onChanged: (_) => setDialogState(() => error = ''),
                    ),
                    const SizedBox(height: 14),
                    const Text('Days to pay *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: termsController,
                      keyboardType: const TextInputType.numberWithOptions(),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(hintText: '30'),
                      onChanged: (_) => setDialogState(() => error = ''),
                    ),
                    const SizedBox(height: 14),
                    const Text('Credit limit (₦) *'),
                    TextField(
                        controller: limitController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            hintText: 'Maximum amount this customer can owe')),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const ValueKey('new-customer-requires-slip'),
                      contentPadding: EdgeInsets.zero,
                      value: requiresSlip,
                      onChanged: (v) => setDialogState(() => requiresSlip = v),
                      title: const Text('Requisition slip for every sale'),
                      subtitle: Text(requiresSlip
                          ? 'Attendants must add a photo of the signed slip.'
                          : 'Attendants can sell without a slip photo.'),
                    ),
                    if (error.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        error,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.bad),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final company = companyController.text.trim();
                        final contact = contactController.text.trim();
                        final terms = int.tryParse(termsController.text.trim());
                        final creditLimit = double.tryParse(
                            limitController.text.trim().replaceAll(',', ''));
                        if (creditLimit == null ||
                            !creditLimit.isFinite ||
                            creditLimit <= 0) {
                          setDialogState(() => error =
                              'Enter a positive approved credit limit.');
                          return;
                        }
                        if (company.isEmpty || contact.isEmpty) {
                          setDialogState(() => error =
                              'Company name and contact person are required.');
                          return;
                        }
                        if (terms == null || terms <= 0) {
                          setDialogState(() => error =
                              'Enter payment terms in days greater than 0.');
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          error = '';
                        });
                        final result = await state.createCreditCustomer(
                          companyName: company,
                          contactPerson: contact,
                          paymentTermsDays: terms,
                          creditLimit: creditLimit,
                          requiresRequisitionSlip: requiresSlip,
                        );
                        if (!mounted) return;
                        if (ctx.mounted) Navigator.pop(ctx);
                        _showCreateResultSnackBar(result);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('Add customer'),
              ),
            ],
          );
        },
      ),
    );

    await Navigator.of(context).push(route);
    await route.completed;
    companyController.dispose();
    contactController.dispose();
    termsController.dispose();
    limitController.dispose();
  }

  Future<void> _showRepaymentDialog(CreditCustomer customer) async {
    final amountController = TextEditingController();
    String error = '';
    bool isSubmitting = false;

    final route = DialogRoute<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Record Repayment'),
            content: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer.name,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Current outstanding: ${CurrencyFormatter.formatNaira(customer.outstanding)}',
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const Text('Amount *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: amountController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                      ],
                      decoration: const InputDecoration(
                          prefixText: CurrencyFormatter.nairaSymbol,
                          hintText: 'e.g. 50,000'),
                      onChanged: (_) => setDialogState(() => error = ''),
                    ),
                    if (error.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        error,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.bad),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final amount = double.tryParse(amountController.text
                                .trim()
                                .replaceAll(',', '')) ??
                            0.0;
                        if (amount <= 0) {
                          setDialogState(
                              () => error = 'Enter an amount greater than ₦0.');
                          return;
                        }
                        if (amount > customer.outstanding) {
                          setDialogState(() => error =
                              'Amount exceeds the outstanding balance of ${CurrencyFormatter.formatNaira(customer.outstanding)}.');
                          return;
                        }

                        setDialogState(() {
                          isSubmitting = true;
                          error = '';
                        });
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (cctx) => AlertDialog(
                            title: const Text('Confirm credit repayment?'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${customer.name} · ${CurrencyFormatter.formatNaira(amount)}',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color:
                                          Theme.of(cctx).colorScheme.onSurface),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Outstanding after repayment: ${CurrencyFormatter.formatNaira(customer.outstanding - amount)}',
                                  style: TextStyle(
                                      fontSize: 13,
                                      color:
                                          Theme.of(cctx).colorScheme.onSurface),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  'Recording a repayment reduces what the customer owes and keeps a payment record for review.',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(cctx)
                                          .colorScheme
                                          .onSurfaceVariant),
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(cctx, false),
                                  child: const Text('Cancel')),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(cctx, true),
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor:
                                        Theme.of(cctx).colorScheme.onPrimary),
                                child: const Text('Confirm & Record'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true) {
                          if (ctx.mounted) {
                            setDialogState(() => isSubmitting = false);
                          }
                          return;
                        }
                        try {
                          state.recordCreditRepayment(
                              customerId: customer.id, amount: amount);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.ok,
                              behavior: SnackBarBehavior.floating,
                              content: Text(
                                  'Repayment of ${CurrencyFormatter.formatNaira(amount)} recorded for ${customer.name}'),
                            ),
                          );
                        } catch (e) {
                          if (ctx.mounted) {
                            setDialogState(() {
                              isSubmitting = false;
                              error = 'Could not record repayment: $e';
                            });
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  minimumSize: const Size(48, 48),
                ),
                child: isSubmitting
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.onPrimary))
                    : const Text('Record repayment'),
              ),
            ],
          );
        },
      ),
    );

    await Navigator.of(context).push(route);
    await route.completed;
    amountController.dispose();
  }

  Future<void> _setSlipRequirement(CreditCustomer customer, bool v) async {
    final ok = await state.setRequisitionSlipRequirement(customer.id, v);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ok ? AppColors.ok : AppColors.bad,
      content: Text(ok
          ? (v
              ? '${customer.name}: a requisition slip is now required for every sale.'
              : '${customer.name}: credit sales no longer need a slip photo.')
          : 'Could not change the slip setting. Connect to the internet and try again.'),
    ));
  }

  /// A director can switch the requisition slip rule; everyone else sees it.
  Widget _slipControl(CreditCustomer customer, {bool compact = false}) {
    final label = customer.requiresRequisitionSlip
        ? 'Slip required'
        : 'No slip needed';
    if (state.currentUser.role != UserRole.director) {
      return StatusChip(
          label: label,
          type: customer.requiresRequisitionSlip
              ? ChipType.draft
              : ChipType.warn);
    }
    final toggle = Switch(
      key: ValueKey('slip-${customer.id}'),
      value: customer.requiresRequisitionSlip,
      onChanged: (v) => _setSlipRequirement(customer, v),
    );
    if (compact) {
      return Tooltip(message: 'Requisition slip for every sale', child: toggle);
    }
    return Row(children: [
      Expanded(
        child: Text('Requisition slip for every sale',
            style: Theme.of(context).textTheme.bodyMedium),
      ),
      toggle,
    ]);
  }

  Widget _mobileCustomerCard(CreditCustomer customer) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(customer.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            StatusChip(
              label: switch (customer.status) {
                CustomerCreditStatus.current => 'Current',
                CustomerCreditStatus.overdue => 'Overdue',
                CustomerCreditStatus.settled => 'Settled',
              },
              type: customer.status == CustomerCreditStatus.overdue
                  ? ChipType.bad
                  : ChipType.ok,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Outstanding balance',
                style: TextStyle(color: colors.onSurfaceVariant)),
            Text(CurrencyFormatter.formatNaira(customer.outstanding),
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: AppSpacing.sm),
            Text('Last repayment: ${customer.lastRepayment}'),
            const SizedBox(height: 4),
            Text('Days to pay: ${customer.dueDate}'),
            const SizedBox(height: AppSpacing.sm),
            _slipControl(customer),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: state.currentUser.canActAsCashier
                    ? () => _showRepaymentDialog(customer)
                    : null,
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Repayment'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final customers = _filteredCustomers;
    final totalOutstanding =
        state.creditCustomers.fold(0.0, (s, c) => s + c.outstanding);

    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Customer credit',
      guidance: const [
        'Find the customer and check their outstanding balance.',
        'Review their credit limit and account history.',
        'Record repayments separately from new credit sales.'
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
            const Text('Customer credit',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('Customer credit and repayments',
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
                LayoutBuilder(builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 760;
                  return Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                            width: narrow
                                ? constraints.maxWidth
                                : constraints.maxWidth - 420,
                            child: const OperationalPageHeader(
                              eyebrow: 'CUSTOMER ACCOUNTS',
                              title: 'Manage customer credit',
                              description:
                                  'Review balances, credit limits and customer repayments.',
                            )),
                        SizedBox(
                            width: narrow ? constraints.maxWidth : 240,
                            child: WorkspaceMetric(
                              label: 'Outstanding credit',
                              value: CurrencyFormatter.formatNaira(
                                  totalOutstanding),
                            )),
                        ElevatedButton.icon(
                            onPressed: state.currentUser.isActive &&
                                    state.currentUser.role == UserRole.director
                                ? _showAddCustomerDialog
                                : null,
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('Add customer')),
                      ]);
                }),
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
                              'Credit entries need approval',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      Theme.of(context).colorScheme.onSurface),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Station: ${state.currentStationName}',
                        style: TextStyle(
                            fontSize: 11,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Record credit sales against the approved customer. Record repayments separately so the balance stays clear.',
                        style: TextStyle(
                            fontSize: 11,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final status in [
                            'All',
                            'Current',
                            'Overdue',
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
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Search Bar
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search by customer name...',
                        prefixIcon: Icon(Icons.search,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacing.sm),

                // Customer Data Table or Empty State
                if (customers.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 40, horizontal: 20),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.people_outline,
                                size: 48,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'No credit customers yet',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      Theme.of(context).colorScheme.onSurface),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Approved customer accounts appear here after the Director adds them.',
                              style: TextStyle(
                                  fontSize: 13,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (MediaQuery.sizeOf(context).width < 700)
                  ...customers.map(_mobileCustomerCard)
                else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingTextStyle: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface),
                          columns: const [
                            DataColumn(label: const Text('Customer')),
                            DataColumn(
                                label: const Align(
                                    alignment: Alignment.centerRight,
                                    child: const Text('Amount owed')),
                                numeric: true),
                            DataColumn(label: const Text('Last repayment')),
                            DataColumn(label: const Text('Days to pay')),
                            DataColumn(label: const Text('Requisition slip')),
                            DataColumn(label: const Text('Status')),
                            DataColumn(label: const Text('Actions')),
                          ],
                          rows: customers.map((cust) {
                            return DataRow(
                              cells: [
                                DataCell(Text(cust.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
                                DataCell(
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: Text(
                                      CurrencyFormatter.formatNaira(
                                          cust.outstanding),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                                DataCell(Text(cust.lastRepayment)),
                                DataCell(Text(cust.dueDate)),
                                DataCell(_slipControl(cust, compact: true)),
                                DataCell(
                                  StatusChip(
                                    label: cust.status ==
                                            CustomerCreditStatus.current
                                        ? 'Current'
                                        : cust.status ==
                                                CustomerCreditStatus.overdue
                                            ? 'Overdue'
                                            : 'Settled',
                                    type: cust.status ==
                                            CustomerCreditStatus.current
                                        ? ChipType.ok
                                        : cust.status ==
                                                CustomerCreditStatus.overdue
                                            ? ChipType.bad
                                            : ChipType.ok,
                                  ),
                                ),
                                DataCell(
                                  TextButton.icon(
                                    label: const Text('Repayment'),
                                    icon: const Icon(Icons.payments, size: 18),
                                    style: TextButton.styleFrom(
                                        minimumSize: const Size(48, 48)),
                                    onPressed: state.currentUser.canActAsCashier
                                        ? () => _showRepaymentDialog(cust)
                                        : null,
                                  ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),

                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Only a director can add credit customers, set credit limits and decide which customers need a requisition slip.',
                  style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
