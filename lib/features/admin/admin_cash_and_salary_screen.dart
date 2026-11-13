import '../../core/widgets/operational_register_row.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/network/admin_work_repository.dart';
import '../../core/network/supabase_repository.dart';
import '../../core/utils/business_day.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/restricted_access_view.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';

typedef AdminWorkLoader = Future<Map<String, dynamic>> Function(
    String, DateTime, UserRole);
typedef AdminWorkAction = Future<void> Function(String, Map<String, dynamic>);

class AdminCashAndSalaryScreen extends StatefulWidget {
  const AdminCashAndSalaryScreen(
      {super.key,
      required this.onBack,
      this.salaries = false,
      this.loader,
      this.action});
  final VoidCallback onBack;
  final bool salaries;
  final AdminWorkLoader? loader;
  final AdminWorkAction? action;
  @override
  State<AdminCashAndSalaryScreen> createState() =>
      _AdminCashAndSalaryScreenState();
}

class _AdminCashAndSalaryScreenState extends State<AdminCashAndSalaryScreen> {
  final state = StationAppState.instance;
  final repository = AdminWorkRepository();
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;
  String filter = 'all';
  int request = 0;
  late String scope;
  DateTime period = DateTime(BusinessDay.lagos(DateTime.now()).year,
      BusinessDay.lagos(DateTime.now()).month);
  String get currentScope =>
      '${state.currentUser.id}/${state.currentUser.role}/${state.currentStationId}';
  bool get admin => state.currentUser.role == UserRole.director;
  bool get allowed =>
      state.currentUser.isActive &&
      (admin ||
          state.currentUser.role == UserRole.cashier ||
          (!widget.salaries && state.currentUser.role == UserRole.manager));

  @override
  void initState() {
    super.initState();
    scope = currentScope;
    state.addListener(changed);
    load();
  }

  @override
  void dispose() {
    request++;
    state.removeListener(changed);
    super.dispose();
  }

  void changed() {
    if (currentScope != scope) {
      scope = currentScope;
      data = null;
      load();
    }
  }

  Future<void> load() async {
    final ticket = ++request;
    if (!allowed) {
      setState(() => loading = false);
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await (widget.loader ?? repository.load)(
          state.currentStationId, period, state.currentUser.role);
      if (!mounted || ticket != request) return;
      setState(() {
        data = result;
        loading = false;
      });
    } catch (_) {
      if (!mounted || ticket != request) return;
      setState(() {
        loading = false;
        error = 'Could not load records. Check your connection and retry.';
      });
    }
  }

  List<Map<String, dynamic>> rows(String key) => (data?[key] as List? ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  String money(dynamic value) =>
      CurrencyFormatter.formatNaira((value as num?)?.toDouble() ?? 0);
  String branch(Map<String, dynamic> row) =>
      (row['stations'] as Map?)?['name']?.toString() ??
      state.currentStationName;

  /// Keep entries open after failure; identity is stable across retries.
  Future<void> editor(
      {required String title,
      required String operation,
      String? stationName,
      required List<Widget> Function(void Function(void Function())) fields,
      required Map<String, dynamic> Function() entry}) async {
    final form = GlobalKey<FormState>();
    final originalScope = scope;
    final actor = state.currentUser;
    String? failure;
    bool saving = false;
    final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, update) => PopScope(
                canPop: !saving,
                child: AlertDialog(
                    title: Text(title),
                    content: SizedBox(
                        width: 480,
                        child: SingleChildScrollView(
                            child: Form(
                                key: form,
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(stationName ??
                                          state.currentStationName),
                                      const SizedBox(height: 16),
                                      AbsorbPointer(
                                          absorbing: saving,
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: fields(update))),
                                      if (failure != null) ...[
                                        const SizedBox(height: 12),
                                        Text(failure!,
                                            style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .error))
                                      ]
                                    ])))),
                    actions: [
                      TextButton(
                          onPressed: saving
                              ? null
                              : () => Navigator.pop(dialogContext),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (!form.currentState!.validate()) return;
                                  if (originalScope != currentScope ||
                                      !allowed ||
                                      state.currentUser.id != actor.id) {
                                    update(() => failure =
                                        'Your session or branch changed. Close this form and try again.');
                                    return;
                                  }
                                  update(() {
                                    saving = true;
                                    failure = null;
                                  });
                                  try {
                                    await (widget.action ?? repository.execute)(
                                        operation, entry());
                                    if (!mounted || !dialogContext.mounted)
                                      return;
                                    Navigator.pop(dialogContext);
                                    await state.refreshBranchCashOutflows();
                                    if (mounted &&
                                        originalScope == currentScope)
                                      await load();
                                  } catch (e) {
                                    if (dialogContext.mounted)
                                      update(() {
                                        saving = false;
                                        failure = e is StateError
                                            ? e.message.toString()
                                            : 'Could not save. Refresh the records before trying again.';
                                      });
                                  }
                                },
                          child: Text(saving ? 'Saving…' : title))
                    ]))));
    await Navigator.of(context).push(route);
    await route.completed;
  }

  Widget textField(TextEditingController controller, String label,
          {bool amount = false, bool required = true}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextFormField(
              controller: controller,
              keyboardType: amount
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              decoration: InputDecoration(labelText: label),
              maxLines: amount ? 1 : null,
              validator: (value) {
                if (required && (value ?? '').trim().isEmpty)
                  return 'Enter $label';
                if (amount) {
                  final number = double.tryParse(value ?? '');
                  if (number == null ||
                      !number.isFinite ||
                      number < 0 ||
                      number >= 1e12 ||
                      !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value!))
                    return 'Enter a valid amount with up to two decimal places';
                }
                return null;
              }));

  Future<void> handover() async {
    final amount = TextEditingController(), note = TextEditingController();
    String? recipient;
    DateTime date = BusinessDay.lagos(DateTime.now());
    final id = SupabaseRepository.instance.generateUuid();
    try {
      await editor(
          title: 'Record cash handover',
          operation: 'handover',
          fields: (update) => [
                const Text(
                    'Record physical cash already handed to the selected admin. The admin confirms their count separately.'),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Admin who received cash'),
                    items: rows('admins')
                        .map((a) => DropdownMenuItem(
                            value: a['id'].toString(),
                            child: Text(a['name'].toString())))
                        .toList(),
                    onChanged: (value) => recipient = value,
                    validator: (v) =>
                        v == null ? 'Choose the receiving admin' : null),
                const SizedBox(height: 16),
                textField(amount, 'Cash amount', amount: true),
                OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                        'Business date: ${DateFormat('yyyy-MM-dd').format(date)}'),
                    onPressed: () async {
                      final chosen = await showDatePicker(
                          context: context,
                          initialDate: date,
                          firstDate: DateTime(2020),
                          lastDate: BusinessDay.lagos(DateTime.now()));
                      if (chosen != null && mounted)
                        update(() => date = chosen);
                    }),
                const SizedBox(height: 16),
                textField(note, 'Handover note or receipt reference',
                    required: false),
              ],
          entry: () => {
                'id': id,
                'station_id': state.currentStationId,
                'recipient_id': recipient,
                'business_date': DateFormat('yyyy-MM-dd').format(date),
                'amount': double.parse(amount.text),
                'notes': note.text.trim()
              });
    } finally {
      amount.dispose();
      note.dispose();
    }
  }

  Future<void> review(Map<String, dynamic> row) async {
    final counted = TextEditingController(
        text: row['counted_amount']?.toString() ?? row['amount'].toString());
    final note = TextEditingController();
    String decision = 'confirmed';
    try {
      await editor(
          title: 'Save cash review',
          operation: 'review',
          stationName: branch(row),
          fields: (_) => [
                Text(
                    '${row['sender_name']} handed over ${money(row['amount'])} to ${row['recipient_name']}.'),
                const SizedBox(height: 16),
                textField(counted, 'Cash counted', amount: true),
                DropdownButtonFormField<String>(
                    initialValue: decision,
                    decoration: const InputDecoration(labelText: 'Decision'),
                    items: const [
                      DropdownMenuItem(
                          value: 'confirmed', child: Text('Confirm receipt')),
                      DropdownMenuItem(
                          value: 'flagged', child: Text('Flag a difference'))
                    ],
                    onChanged: (v) => decision = v!),
                const SizedBox(height: 16),
                textField(note, 'Review or resolution note', required: false),
              ],
          entry: () => {
                'id': row['id'],
                'counted_amount': double.parse(counted.text),
                'status': decision,
                'review_note': note.text.trim()
              });
    } finally {
      counted.dispose();
      note.dispose();
    }
  }

  Future<void> approve() async {
    final note = TextEditingController();
    Map<String, dynamic>? employee;
    final id = SupabaseRepository.instance.generateUuid();
    try {
      await editor(
          title: 'Approve salary',
          operation: 'approve',
          fields: (update) => [
                Text(DateFormat('MMMM yyyy').format(period)),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Employee'),
                    items: rows('staff')
                        .map((s) => DropdownMenuItem(
                            value: s['id'].toString(),
                            child: Text('${s['name']} · ${s['role']}')))
                        .toList(),
                    onChanged: (v) => update(() => employee =
                        rows('staff').firstWhere((s) => s['id'] == v)),
                    validator: (v) => v == null ? 'Choose an employee' : null),
                const SizedBox(height: 16),
                if (employee != null)
                  Text('Salary to approve: ${money(employee!['amount'])}'),
                const SizedBox(height: 8),
                const Text(
                    'Attendant pay includes approved shift deductions. Pending differences must be reviewed first.'),
                const SizedBox(height: 16),
                textField(note, 'Approval note'),
              ],
          entry: () => {
                'id': id,
                'station_id': state.currentStationId,
                'employee_id': employee!['id'],
                'period_start': DateFormat('yyyy-MM-dd').format(period),
                'amount': employee!['amount'],
                'approval_note': note.text.trim()
              });
    } finally {
      note.dispose();
    }
  }

  Future<void> pay(Map<String, dynamic> row) async {
    final reference = TextEditingController();
    String source = admin ? 'admin_cash' : 'branch_cash';
    final paymentId = SupabaseRepository.instance.generateUuid();
    try {
      await editor(
          title: 'Mark salary paid',
          operation: 'pay',
          fields: (_) => [
                Text('${row['employee_name']} · ${money(row['amount'])}'),
                Text('Approved by ${row['approved_by_name']}'),
                const SizedBox(height: 16),
                const Text(
                    'Record a payment you have completed. This does not send money.'),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                    initialValue: source,
                    decoration:
                        const InputDecoration(labelText: 'Payment source'),
                    items: [
                      DropdownMenuItem(
                          value: admin ? 'admin_cash' : 'branch_cash',
                          child: Text(admin ? 'Admin cash' : 'Branch cash')),
                      const DropdownMenuItem(
                          value: 'bank_transfer', child: Text('Bank transfer'))
                    ],
                    onChanged: (v) => source = v!),
                const SizedBox(height: 16),
                textField(reference, 'Receipt or transfer reference'),
              ],
          entry: () => {
                'id': row['id'],
                'payment_id': paymentId,
                'payment_source': source,
                'payment_reference': reference.text.trim()
              });
    } finally {
      reference.dispose();
    }
  }

  bool completed(Map<String, dynamic> row) =>
      row['status'] == 'paid' || row['status'] == 'confirmed';
  String calendar(dynamic raw, {bool month = false}) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    return date == null
        ? (raw?.toString() ?? '')
        : DateFormat(month ? 'MMMM yyyy' : 'd MMM yyyy').format(date);
  }

  String clock(dynamic raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    return date == null
        ? (raw?.toString() ?? '')
        : DateFormat('d MMM yyyy · h:mm a').format(BusinessDay.lagos(date));
  }

  String statusLabel(Map<String, dynamic> row) => switch (row['status']) {
        'pending' => 'Awaiting receipt',
        'flagged' => 'Difference flagged',
        'confirmed' => 'Receipt confirmed',
        'approved' => 'Awaiting payment',
        'paid' => 'Paid',
        _ => 'Needs review',
      };
  ChipType statusTone(Map<String, dynamic> row) => row['status'] == 'flagged'
      ? ChipType.bad
      : completed(row)
          ? ChipType.ok
          : ChipType.warn;
  Widget record(Map<String, dynamic> row) {
    final salary = widget.salaries;
    final details = <Widget>[];
    Widget? action;
    if (salary) {
      details.add(Text(
          'Approved by ${row['approved_by_name']} · ${clock(row['approved_at'])}'));
      if ((row['approval_note'] ?? '').toString().isNotEmpty)
        details.add(Text(row['approval_note'].toString()));
      if (completed(row)) {
        details.add(
            Text('Paid by ${row['paid_by_name']} · ${clock(row['paid_at'])}'));
        details.add(Text('${{
          'branch_cash': 'Branch cash',
          'admin_cash': 'Admin cash',
          'bank_transfer': 'Bank transfer'
        }[row['payment_source']]} · ${row['payment_reference']}'));
      } else {
        action = OutlinedButton(
            onPressed: () => pay(row), child: const Text('Mark salary paid'));
      }
    } else {
      details.add(Text('Recorded: ${clock(row['created_at'])}'));
      if ((row['notes'] ?? '').toString().isNotEmpty)
        details.add(Text(row['notes'].toString()));
      if (row['counted_amount'] != null)
        details.add(Text('Admin counted: ${money(row['counted_amount'])}'));
      if ((row['review_note'] ?? '').toString().isNotEmpty)
        details.add(Text('Review: ${row['review_note']}'));
      if (row['reviewed_at'] != null)
        details.add(Text('Reviewed: ${clock(row['reviewed_at'])}'));
      if (admin &&
          row['recipient_id'] == state.currentUser.id &&
          !completed(row))
        action = OutlinedButton(
            onPressed: () => review(row),
            child: const Text('Review cash received'));
    }
    return OperationalRegisterRow(
        title: (salary ? row['employee_name'] : row['sender_name']).toString(),
        subtitle:
            '${branch(row)} · ${calendar(salary ? row['period_start'] : row['business_date'], month: salary)}',
        amount: money(row['amount']),
        status: statusLabel(row),
        tone: statusTone(row),
        contextLine: salary
            ? 'Approved by ${row['approved_by_name']}'
            : 'Given to ${row['recipient_name']}',
        details: details,
        action: action);
  }

  @override
  Widget build(BuildContext context) {
    if (!allowed)
      return RestrictedAccessView(
          title: widget.salaries ? 'Salary payments' : 'Cash handovers',
          onBack: widget.onBack);
    final records = rows(widget.salaries ? 'salaries' : 'handovers');
    final open = records.where((r) => !completed(r)).toList();
    final closed = records.where(completed).toList();
    final visible = filter == 'attention'
        ? open
        : filter == 'completed'
            ? closed
            : [...open, ...closed];
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
        appBar: WorkspaceAppBar(
            context: context,
            title: Text(widget.salaries ? 'Salary payments' : 'Cash handovers'),
            leading: IconButton(
                tooltip: 'Back',
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back)),
            actions: [
              IconButton(
                  tooltip: 'Refresh records',
                  onPressed: loading ? null : load,
                  icon: const Icon(Icons.refresh))
            ]),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : error != null
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(error!),
                    TextButton(onPressed: load, child: const Text('Retry'))
                  ]))
                : LayoutBuilder(
                    builder: (context, c) => ListView(
                            padding: EdgeInsets.all(c.maxWidth < 650 ? 20 : 32),
                            children: [
                              OperationalPageHeader(
                                  title: widget.salaries
                                      ? (admin
                                          ? 'Salary approvals and payments'
                                          : 'Pay admin-approved salaries')
                                      : admin
                                          ? 'Branch cash handovers'
                                          : 'Hand over branch cash',
                                  description: widget.salaries
                                      ? '${state.currentStationName} · Approve first, then record the completed payment.'
                                      : '${admin ? 'All branches' : state.currentStationName} · Physical cash handed to a named admin.',
                                  trailing: widget.salaries
                                      ? (admin
                                          ? FilledButton.icon(
                                              onPressed: approve,
                                              icon: const Icon(Icons.check,
                                                  size: 18),
                                              label:
                                                  const Text('Approve salary'))
                                          : null)
                                      : !admin
                                          ? FilledButton.icon(
                                              onPressed: handover,
                                              icon: const Icon(
                                                  Icons.outbox_outlined,
                                                  size: 18),
                                              label: const Text(
                                                  'Record cash handover'))
                                          : null),
                              if (widget.salaries)
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 20),
                                    child: Wrap(
                                        spacing: 10,
                                        runSpacing: 8,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          OutlinedButton(
                                              onPressed: () {
                                                setState(() => period =
                                                    DateTime(period.year,
                                                        period.month - 1));
                                                load();
                                              },
                                              child:
                                                  const Text('Previous month')),
                                          Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 10),
                                              child: Text(
                                                  DateFormat('MMMM yyyy')
                                                      .format(period),
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600))),
                                          OutlinedButton(
                                              onPressed: period.year ==
                                                          BusinessDay.lagos(
                                                                  DateTime
                                                                      .now())
                                                              .year &&
                                                      period.month ==
                                                          BusinessDay.lagos(
                                                                  DateTime
                                                                      .now())
                                                              .month
                                                  ? null
                                                  : () {
                                                      setState(() => period =
                                                          DateTime(
                                                              period.year,
                                                              period.month +
                                                                  1));
                                                      load();
                                                    },
                                              child: const Text('Next month')),
                                        ])),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                for (final entry in {
                                  'all': 'All (${records.length})',
                                  'attention':
                                      'Needs attention (${open.length})',
                                  'completed': 'Completed (${closed.length})'
                                }.entries)
                                  ChoiceChip(
                                      label: Text(entry.value),
                                      selected: filter == entry.key,
                                      onSelected: (_) =>
                                          setState(() => filter = entry.key)),
                              ]),
                              const SizedBox(height: 16),
                              if (records.isEmpty)
                                OperationalSection(
                                    title: widget.salaries
                                        ? 'No salary approvals for this month'
                                        : 'No cash handovers yet',
                                    child: Text(widget.salaries
                                        ? 'Admin-approved salaries will appear here for payment.'
                                        : 'Handovers identify both the branch sender and the admin recipient.'))
                              else if (visible.isEmpty)
                                OperationalSection(
                                    title: 'No matching records',
                                    child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton(
                                            onPressed: () =>
                                                setState(() => filter = 'all'),
                                            child: const Text(
                                                'Show all records'))))
                              else
                                Material(
                                    color: colors.surface,
                                    shape: RoundedRectangleBorder(
                                        side: BorderSide(
                                            color: colors.outlineVariant),
                                        borderRadius:
                                            BorderRadius.circular(10)),
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(children: [
                                      for (var i = 0;
                                          i < visible.length;
                                          i++) ...[
                                        if (i > 0) const Divider(height: 1),
                                        record(visible[i]),
                                      ]
                                    ])),
                              const SizedBox(height: 16),
                              Text(
                                  widget.salaries
                                      ? 'Payments are recorded against an admin approval. Each employee can be paid once per month.'
                                      : 'Cash handovers are separate from POS, transfers, customer credit and bank confirmation.',
                                  style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 12,
                                      height: 1.6)),
                              const SizedBox(height: 8),
                              Text(
                                  widget.salaries
                                      ? 'Showing the selected month. Refresh before recording a payment.'
                                      : 'Open handovers and up to 200 recent confirmed receipts. Refresh to see new activity.',
                                  style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 12,
                                      height: 1.6)),
                            ])));
  }
}
