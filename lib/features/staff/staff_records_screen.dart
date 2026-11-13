import '../../core/widgets/workspace_app_bar.dart';
import '../../models/interim_cash_drop.dart';
import '../../core/widgets/cash_submission_card.dart';
import 'package:flutter/material.dart';
import '../../core/network/supabase_repository.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/business_day.dart';
import '../../state/station_app_state.dart';

class StaffRecordsScreen extends StatefulWidget {
  const StaffRecordsScreen({super.key, required this.onBack, this.loader});
  final VoidCallback onBack;
  final Future<Map<String, dynamic>?> Function(String?, String?)? loader;
  @override
  State<StaffRecordsScreen> createState() => _StaffRecordsScreenState();
}

class _StaffRecordsScreenState extends State<StaffRecordsScreen> {
  Map<String, dynamic>? data;
  final List<Map> sales = [];
  bool loading = true, more = false, canLoadMore = false;
  String section = 'sales';
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool earlier = false}) async {
    final actor = StationAppState.instance.currentUser.id;
    setState(() => earlier ? more = true : loading = true);
    final cursor = earlier && sales.isNotEmpty ? sales.last : null;
    final result = await (widget.loader?.call(
            cursor?['created_at'] as String?, cursor?['id'] as String?) ??
        SupabaseRepository.instance.fetchStaffRecords(
            before: cursor?['created_at'] as String?,
            beforeId: cursor?['id'] as String?));
    if (!mounted || actor != StationAppState.instance.currentUser.id) return;
    setState(() {
      loading = false;
      more = false;
      if (result == null) {
        error =
            'Connect to load your records. Your saved records stay on your account.';
        return;
      }
      error = null;
      if (!earlier) {
        data = result;
        sales.clear();
      }
      final rows = (result['shifts'] as List? ?? []).cast<Map>();
      for (final row in rows) {
        if (!sales.any((r) => r['id'] == row['id'])) sales.add(row);
      }
      canLoadMore = rows.length == 50;
    });
  }

  String money(dynamic value) =>
      CurrencyFormatter.formatNaira((value as num?)?.toDouble() ?? 0);
  String date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null
        ? 'Date unavailable'
        : BusinessDay.lagos(parsed).toString().split('.').first;
  }

  String readableStatus(dynamic value) => switch (value?.toString()) {
        'submitted' => 'Waiting for cashier review',
        'verified' => 'Verified',
        'flagged_unresolved' => 'Needs review',
        _ => value?.toString().replaceAll('_', ' ') ?? 'Not recorded',
      };
  Widget saleCard(Map sale) => Card(
          child: ExpansionTile(
        title: Text('Sales ${money(sale['expected_sales_value'])}'),
        subtitle: Text(
            '${date(sale['created_at'])}\n${readableStatus(sale['status'])} · Difference ${money(sale['variance'])}'),
        childrenPadding: const EdgeInsets.all(16),
        children: [
          for (final pump in (sale['pumps'] as List? ?? []).cast<Map>())
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(pump['name']?.toString() ?? 'Assigned pump'),
              subtitle: Text(
                  'Opening: ${pump['opening'] ?? 'Not recorded'} L · Closing: ${pump['closing'] ?? 'Not recorded'} L\nMetered litres: ${pump['litres'] ?? 'Not recorded'}'),
            ),
          Wrap(spacing: 16, runSpacing: 8, children: [
            Text('Cash: ${money(sale['cash_declared'])}'),
            Text('POS card: ${money(sale['pos_card_declared'])}'),
            Text('POS transfer: ${money(sale['pos_transfer_declared'])}'),
            Text('Bank transfer: ${money(sale['bank_transfer_declared'])}'),
            Text('Credit sales: ${money(sale['credit_sales_declared'])}'),
            Text('Approved expenses: ${money(sale['approved_pump_expenses'])}'),
          ]),
        ],
      ));

  @override
  Widget build(BuildContext context) {
    final profile = data?['profile'] as Map?;
    final adjustments = (data?['adjustments'] as List? ?? []).cast<Map>();
    final payroll = (data?['payroll'] as List? ?? []).cast<Map>();
    return Scaffold(
        appBar: WorkspaceAppBar(
            context: context,
            leading: IconButton(
                tooltip: 'Back',
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back)),
            title: const Text('My records'),
            actions: [
              IconButton(
                  tooltip: 'Refresh my records',
                  onPressed: loading || more ? null : () => load(),
                  icon: const Icon(Icons.refresh))
            ]),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () => load(),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  Text(
                      profile?['full_name']?.toString() ??
                          StationAppState.instance.currentUser.fullName,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  const Text(
                      'Your own sales, pay and shift differences. Only your account can open these records here.'),
                  if (error != null)
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(children: [
                              Text(error!),
                              TextButton(
                                  onPressed: () => load(),
                                  child: const Text('Retry'))
                            ]))),
                  if (data != null) ...[
                    const SizedBox(height: 16),
                    Wrap(spacing: 12, runSpacing: 12, children: [
                      summary('Monthly base salary',
                          money(profile?['base_salary'])),
                      summary('Sales reported across all shifts',
                          money(data!['sales_total']))
                    ]),
                    const SizedBox(height: 20),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final entry in const {
                        'sales': 'Sales history',
                        'pay': 'Pay and shortages'
                      }.entries)
                        ChoiceChip(
                            label: Text(entry.value),
                            selected: section == entry.key,
                            onSelected: (_) =>
                                setState(() => section = entry.key))
                    ]),
                    const SizedBox(height: 16),
                    if (section == 'sales') ...[
                      Text('Cash submissions',
                          style: Theme.of(context).textTheme.titleLarge),
                      for (final entry
                          in (data!['cash_submissions'] as List? ?? []))
                        CashSubmissionCard(
                            drop: InterimCashDrop.fromJson(
                                Map<String, dynamic>.from(entry as Map)),
                            allowCorrection: true,
                            onSaved: () => load()),
                      const SizedBox(height: 16),
                      Text('Shift handovers',
                          style: Theme.of(context).textTheme.titleLarge),
                      const Text(
                          'Each row is your submitted shift handover. Reported sales are separate from cashier verification.'),
                      if (sales.isEmpty)
                        const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('No previous sales submitted yet.')),
                      for (final sale in sales) saleCard(sale),
                      if (canLoadMore)
                        TextButton(
                            onPressed: more ? null : () => load(earlier: true),
                            child: Text(more
                                ? 'Loading earlier shifts…'
                                : 'Load earlier shifts')),
                    ] else ...[
                      Text('Shift differences',
                          style: Theme.of(context).textTheme.titleLarge),
                      const Text(
                          'A pending shortage is still under review. It is not a confirmed salary deduction.'),
                      if (adjustments.isEmpty)
                        const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No recorded shortages or excesses.')),
                      for (final entry in adjustments)
                        Card(
                            child: ListTile(
                                title: Text(
                                    '${entry['adjustment_type']} · ${money(entry['amount'])}'),
                                subtitle: Text(
                                    '${entry['status']} · ${date(entry['created_at'])}\n${entry['decision_notes'] ?? ''}'))),
                      const SizedBox(height: 16),
                      Text('Payroll history',
                          style: Theme.of(context).textTheme.titleLarge),
                      if (payroll.isEmpty)
                        const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                                'No payroll statement has been recorded yet.')),
                      for (final entry in payroll)
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          '${entry['month_year']} · ${entry['status']}'),
                                      Text(
                                          'Base salary: ${money(entry['base_salary'])}'),
                                      Text(
                                          'Shortages deducted: ${money(entry['total_shortages_deducted'])}'),
                                      Text(
                                          'Excess credited: ${money(entry['total_excesses_credited'])}'),
                                      Text(
                                          'Net payable: ${money(entry['net_payable'])}'),
                                      Text(
                                          'Carried deficit: ${money(entry['carried_deficit'])}')
                                    ]))),
                    ],
                  ],
                ])));
  }

  Widget summary(String label, String value) => SizedBox(
      width: 260,
      child: Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label),
                    const SizedBox(height: 8),
                    Text(value, style: Theme.of(context).textTheme.titleLarge)
                  ]))));
}
