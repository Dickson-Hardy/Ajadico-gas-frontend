import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/constants/app_colors.dart';
import '../../core/network/supabase_repository.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/workspace_app_bar.dart';
import '../../models/station.dart';
import '../../state/station_app_state.dart';

class CompanyOverviewScreen extends StatefulWidget {
  const CompanyOverviewScreen(
      {super.key,
      required this.onSetup,
      required this.onPeople,
      required this.onStation,
      this.onHandovers,
      this.onSalaries,
      this.loader});
  final VoidCallback onSetup, onPeople;
  final VoidCallback? onHandovers, onSalaries;
  final ValueChanged<Station> onStation;
  final Future<Map<String, dynamic>?> Function()? loader;
  @override
  State<CompanyOverviewScreen> createState() => _CompanyOverviewScreenState();
}

class _CompanyOverviewScreenState extends State<CompanyOverviewScreen> {
  Map<String, dynamic>? data;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final actor = StationAppState.instance.currentUser.id;
    setState(() => loading = true);
    Map<String, dynamic>? result;
    try {
      result = await (widget.loader?.call() ??
          SupabaseRepository.instance.fetchCompanyOverview());
    } catch (_) {
      result = null;
    }
    if (!mounted || actor != StationAppState.instance.currentUser.id) return;
    setState(() {
      data = result;
      loading = false;
    });
  }

  double value(Map station, String key) =>
      (station[key] as num?)?.toDouble() ?? 0;
  String money(dynamic amount) =>
      CurrencyFormatter.formatNaira((amount as num?)?.toDouble() ?? 0);
  String date(dynamic raw) {
    final d = DateTime.tryParse(raw?.toString() ?? '');
    return d == null ? 'Not recorded' : DateFormat('d MMM yyyy').format(d);
  }

  void open(Map station) =>
      widget.onStation(Station.fromJson(Map<String, dynamic>.from(station)));

  List<String> issues(Map s) => [
        if (value(s, 'pending_admin_handovers') > 0)
          'Cash handovers awaiting admin: ${value(s, 'pending_admin_handovers').toInt()}',
        if (value(s, 'salary_payments_due') > 0)
          'Approved salaries awaiting payment: ${value(s, 'salary_payments_due').toInt()}',
        if (value(s, 'dips_missing') > 0)
          'Missing manager tank dips: ${value(s, 'dips_missing').toInt()}',
        if (s['last_safe_count'] == null) 'Safe count not recorded',
        if (value(s, 'pending_handovers') > 0)
          'Shift handovers to review: ${value(s, 'pending_handovers').toInt()}',
      ];

  Widget numeric(String text, {bool strong = false}) => Text(text,
      style: TextStyle(
          fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()]));

  Widget _buildRoadmapChip(
      BuildContext context, String text, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: colors.primary),
          const SizedBox(width: 6),
          Text(text,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface)),
        ],
      ),
    );
  }

  Future<void> _showQuickLaunchDialog(BuildContext context) async {
    final nameCtrl = TextEditingController(text: 'Ajadico Lekki Station');
    final codeCtrl = TextEditingController(text: 'LEKKI-01');
    final addressCtrl =
        TextEditingController(text: 'Lekki-Epe Expressway, Lagos');
    bool isProvisioning = false;
    String? error;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isProvisioning,
      builder: (dlgContext) => StatefulBuilder(
        builder: (dlgContext, setDialogState) {
          final colors = Theme.of(dlgContext).colorScheme;
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.bolt, color: AppColors.primary),
                SizedBox(width: 8),
                Text('Quick Launch Station'),
              ],
            ),
            content: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Initialize a complete station with pre-calibrated storage tanks and dispensing nozzles in one tap.',
                      style: TextStyle(
                          fontSize: 13, color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Station Name *',
                        hintText: 'e.g. Lekki Expressway Branch',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: codeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Station Code *',
                        hintText: 'e.g. LEKKI-01',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: addressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Location / Address',
                        hintText: 'e.g. Lekki, Lagos',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Included Hardware Preset:',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: colors.onSurface)),
                          const SizedBox(height: 6),
                          Text('• 1× PMS Tank (33,000L, 15,000L initial dip)',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant)),
                          Text('• 1× AGO Tank (33,000L, 10,000L initial dip)',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant)),
                          Text(
                              '• 2× Dual Dispenser Pumps (4 Nozzles: 2 PMS, 2 AGO)',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant)),
                          Text(
                              '• Standard Nigerian governance policies & approval thresholds',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!,
                          style: TextStyle(color: colors.error, fontSize: 12)),
                    ],
                    if (isProvisioning) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(),
                      const SizedBox(height: 8),
                      const Center(
                        child: Text(
                            'Registering branch & setting up hardware…',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed:
                    isProvisioning ? null : () => Navigator.pop(dlgContext),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.rocket_launch, size: 16),
                label: const Text('Launch Station'),
                onPressed: isProvisioning
                    ? null
                    : () async {
                        final code = codeCtrl.text.trim().toUpperCase();
                        final name = nameCtrl.text.trim();
                        final address = addressCtrl.text.trim();
                        if (code.isEmpty || name.isEmpty) {
                          setDialogState(() =>
                              error = 'Station name and code are required.');
                          return;
                        }
                        setDialogState(() {
                          isProvisioning = true;
                          error = null;
                        });
                        try {
                          final repo = SupabaseRepository.instance;
                          final station = await repo.createStation(
                            code: code,
                            name: name,
                            address: address.isEmpty ? null : address,
                          );
                          if (station == null) {
                            setDialogState(() {
                              isProvisioning = false;
                              error =
                                  'Failed to register station. Please verify your connection or try another code.';
                            });
                            return;
                          }
                          final state = StationAppState.instance;
                          state.switchStation(station);
                          await state.createTank(
                            code: 'PMS-01',
                            productCode: 'PMS',
                            capacityLitres: 33000,
                            initialStockLitres: 15000,
                          );
                          await state.createTank(
                            code: 'AGO-01',
                            productCode: 'AGO',
                            capacityLitres: 33000,
                            initialStockLitres: 10000,
                          );
                          await state.createNozzle(
                            displayName: 'Pump 1 - PMS',
                            productCode: 'PMS',
                            tankCode: 'PMS-01',
                            latestMeterReading: 10000.0,
                          );
                          await state.createNozzle(
                            displayName: 'Pump 1 - AGO',
                            productCode: 'AGO',
                            tankCode: 'AGO-01',
                            latestMeterReading: 10000.0,
                          );
                          await state.createNozzle(
                            displayName: 'Pump 2 - PMS',
                            productCode: 'PMS',
                            tankCode: 'PMS-01',
                            latestMeterReading: 10000.0,
                          );
                          await state.createNozzle(
                            displayName: 'Pump 2 - AGO',
                            productCode: 'AGO',
                            tankCode: 'AGO-01',
                            latestMeterReading: 10000.0,
                          );
                          await state.syncWithSupabase();
                          if (dlgContext.mounted) Navigator.pop(dlgContext);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: AppColors.ok,
                                content: Text(
                                    '$name successfully launched with standard equipment!'),
                              ),
                            );
                            await load();
                          }
                        } catch (e) {
                          setDialogState(() {
                            isProvisioning = false;
                            error = 'Error during setup: $e';
                          });
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stations = (data?['stations'] as List? ?? []).cast<Map>();
    double total(String key) =>
        stations.fold(0.0, (sum, s) => sum + value(s, key));
    final colors = Theme.of(context).colorScheme;
    final attention = stations.where((s) => issues(s).isNotEmpty).toList();
    final stats = <String, String>{
      'Sales reported today': money(total('today_sales')),
      'Cash reported today': money(total('reported_cash_today')),
      'Customer credit outstanding': money(total('customer_credit')),
      'Measured fuel stock':
          CurrencyFormatter.formatLitres(total('stock_litres')),
      'Bank deposits awaiting confirmation': money(total('pending_deposits')),
      'Shift handovers to review':
          total('pending_handovers').toInt().toString(),
    };
    Widget panel(Widget child) => Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.outlineVariant),
          boxShadow: Theme.of(context).brightness == Brightness.dark
              ? null
              : [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(type: MaterialType.transparency, child: child));
    return Scaffold(
        appBar: WorkspaceAppBar(
            context: context,
            title: const Text('All stations'),
            actions: [
              IconButton(
                  tooltip: 'Refresh overview',
                  onPressed: loading ? null : load,
                  icon: const Icon(Icons.refresh)),
              IconButton(
                  tooltip: 'Company setup',
                  onPressed: widget.onSetup,
                  icon: const Icon(Icons.settings_outlined)),
            ]),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : data == null
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Could not load the company overview.'),
                    TextButton(
                        onPressed: load, child: const Text('Connect and retry'))
                  ]))
                : LayoutBuilder(
                    builder: (context, page) => RefreshIndicator(
                        onRefresh: load,
                        child: ListView(
                            padding:
                                EdgeInsets.all(page.maxWidth < 650 ? 20 : 32),
                            children: [
                              OperationalPageHeader(
                                  title: 'Company overview',
                                  description:
                                      '${stations.length} stations · ${date(data!['business_date'])} · Lagos time',
                                  trailing: Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        if (widget.onHandovers != null)
                                          FilledButton.icon(
                                              onPressed: widget.onHandovers,
                                              icon: const Icon(
                                                  Icons.move_to_inbox_outlined,
                                                  size: 18),
                                              label: const Text(
                                                  'Review cash handovers')),
                                        if (widget.onSalaries != null)
                                          OutlinedButton.icon(
                                              onPressed: widget.onSalaries,
                                              icon: const Icon(
                                                  Icons.payments_outlined,
                                                  size: 18),
                                              label: const Text(
                                                  'Salary approvals and payments')),
                                      ])),
                              panel(LayoutBuilder(builder: (context, c) {
                                final columns = c.maxWidth >= 740
                                    ? 3
                                    : c.maxWidth >= 320
                                        ? 2
                                        : 1;
                                return Wrap(children: [
                                  for (final entry in stats.entries)
                                    SizedBox(
                                        width: c.maxWidth / columns,
                                        child: Padding(
                                            padding: const EdgeInsets.all(20),
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(entry.key,
                                                      style: TextStyle(
                                                          color: colors
                                                              .onSurfaceVariant,
                                                          fontSize: 13,
                                                          height: 1.4)),
                                                  const SizedBox(height: 10),
                                                  Text(entry.value,
                                                      style: TextStyle(
                                                          fontSize: 24,
                                                          height: 1.2,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          letterSpacing: -.6,
                                                          fontFeatures: const [
                                                            FontFeature
                                                                .tabularFigures()
                                                          ])),
                                                ]))),
                                ]);
                              })),
                              const SizedBox(height: 24),
                              if (attention.isNotEmpty) ...[
                                panel(Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              20, 20, 20, 8),
                                          child: Wrap(
                                              spacing: 12,
                                              runSpacing: 8,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                    'Branches needing attention',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleLarge
                                                        ?.copyWith(
                                                            fontSize: 20,
                                                            fontWeight:
                                                                FontWeight
                                                                    .w700)),
                                                StatusChip(
                                                    label:
                                                        '${attention.length} to follow up',
                                                    type: ChipType.warn),
                                              ])),
                                      for (var i = 0;
                                          i < attention.length;
                                          i++) ...[
                                        if (i > 0) const Divider(height: 1),
                                        ListTile(
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 20,
                                                    vertical: 8),
                                            title: Text(
                                                attention[i]['name'] as String,
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.w600)),
                                            subtitle: Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 5),
                                                child: Text(
                                                    issues(attention[i])
                                                        .join(' · '),
                                                    style: const TextStyle(
                                                        fontSize: 13,
                                                        height: 1.6))),
                                            trailing: const Icon(
                                                Icons.arrow_forward,
                                                size: 18),
                                            onTap: () => open(attention[i])),
                                      ],
                                    ])),
                                const SizedBox(height: 28),
                              ],
                              Text('Station comparison',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 6),
                              Text(
                                  'Reported sales and cash are based on submitted shifts. Review each branch before making a decision.',
                                  style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                      height: 1.5)),
                              const SizedBox(height: 16),
                              if (stations.isEmpty)
                                OperationalSection(
                                    title: 'Add your first station',
                                    description:
                                        'Your daily home is the company overview.',
                                    trailing: Wrap(
                                      spacing: 8,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              _showQuickLaunchDialog(context),
                                          icon:
                                              const Icon(Icons.bolt, size: 18),
                                          label:
                                              const Text('Quick launch preset'),
                                        ),
                                        FilledButton.icon(
                                          onPressed: widget.onSetup,
                                          icon:
                                              const Icon(Icons.tune, size: 18),
                                          label:
                                              const Text('Open guided setup'),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const SizedBox(height: 8),
                                        Container(
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                            color: colors.surfaceContainerLow,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                                color: colors.outlineVariant),
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Icon(
                                                  Icons
                                                      .local_gas_station_rounded,
                                                  size: 32,
                                                  color: colors.primary),
                                              const SizedBox(width: 14),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                        'Forecourt Operational Roadmap',
                                                        style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            fontSize: 15,
                                                            color: colors
                                                                .onSurface)),
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      'Launch your station network in minutes. Connect fuel tanks, dispensing pumps, configure station staff PINs, and start tracking live cash and fuel audits.',
                                                      style: TextStyle(
                                                          fontSize: 13,
                                                          color: colors
                                                              .onSurfaceVariant,
                                                          height: 1.4),
                                                    ),
                                                    const SizedBox(height: 14),
                                                    Wrap(
                                                      spacing: 12,
                                                      runSpacing: 8,
                                                      children: [
                                                        _buildRoadmapChip(
                                                            context,
                                                            '1. Branch Profile',
                                                            Icons
                                                                .business_outlined),
                                                        _buildRoadmapChip(
                                                            context,
                                                            '2. Tanks & Pumps',
                                                            Icons
                                                                .propane_tank_outlined),
                                                        _buildRoadmapChip(
                                                            context,
                                                            '3. Staff PINs',
                                                            Icons
                                                                .badge_outlined),
                                                        _buildRoadmapChip(
                                                            context,
                                                            '4. Daily Shifts',
                                                            Icons
                                                                .point_of_sale_outlined),
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Wrap(
                                          spacing: 12,
                                          runSpacing: 10,
                                          children: [
                                            FilledButton.icon(
                                              icon: const Icon(Icons.bolt,
                                                  size: 18),
                                              label: const Text(
                                                  'Quick launch preset (Lekki Branch)'),
                                              onPressed: () =>
                                                  _showQuickLaunchDialog(
                                                      context),
                                            ),
                                            OutlinedButton.icon(
                                              icon: const Icon(Icons.tune,
                                                  size: 18),
                                              label: const Text(
                                                  'Open guided setup'),
                                              onPressed: widget.onSetup,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ))
                              else if (page.maxWidth >= 1050)
                                panel(SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: DataTable(
                                      columnSpacing: 24,
                                      horizontalMargin: 20,
                                      headingRowHeight: 48,
                                      dataRowMinHeight: 96,
                                      dataRowMaxHeight: 128,
                                      headingRowColor: WidgetStatePropertyAll(
                                          colors.surfaceContainerLow),
                                      headingTextStyle: TextStyle(
                                          color: colors.onSurfaceVariant,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600),
                                      columns: const [
                                        DataColumn(label: Text('Station')),
                                        DataColumn(
                                            label: Text('Sales today'),
                                            numeric: true),
                                        DataColumn(
                                            label: Text(
                                                'Cash reported / last safe count')),
                                        DataColumn(
                                            label: Text('Fuel stock'),
                                            numeric: true),
                                        DataColumn(label: Text('Follow-up')),
                                        DataColumn(label: Text(''))
                                      ],
                                      rows: [
                                        for (final s in stations)
                                          DataRow(cells: [
                                            DataCell(SizedBox(
                                                width: 150,
                                                child: Column(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(s['name'] as String,
                                                          style:
                                                              const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700)),
                                                      const SizedBox(height: 5),
                                                      Text(
                                                          '${s['code']} · ${s['is_active'] == true ? 'Active' : 'Inactive'}',
                                                          style: TextStyle(
                                                              fontSize: 12,
                                                              color: colors
                                                                  .onSurfaceVariant)),
                                                      Text(
                                                          '${s['active_shifts']} shifts · ${s['pumps']} pumps',
                                                          style: TextStyle(
                                                              fontSize: 12,
                                                              color: colors
                                                                  .onSurfaceVariant)),
                                                    ]))),
                                            DataCell(numeric(
                                                money(s['today_sales']))),
                                            DataCell(Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  numeric(money(s[
                                                      'reported_cash_today'])),
                                                  const SizedBox(height: 5),
                                                  Text(
                                                      s['last_safe_count']
                                                              is Map
                                                          ? 'Safe: ${money((s['last_safe_count'] as Map)['amount'])}'
                                                          : 'Safe count not recorded',
                                                      style: TextStyle(
                                                          fontSize: 12,
                                                          color: colors
                                                              .onSurfaceVariant)),
                                                  if (s['last_safe_count']
                                                      is Map)
                                                    Text(
                                                        date((s['last_safe_count']
                                                                as Map)[
                                                            'business_date']),
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color: colors
                                                                .onSurfaceVariant)),
                                                ])),
                                            DataCell(numeric(
                                                CurrencyFormatter.formatLitres(
                                                    value(s, 'stock_litres')))),
                                            DataCell(SizedBox(
                                                width: 170,
                                                child: issues(s).isEmpty
                                                    ? Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Icon(
                                                              Icons
                                                                  .check_circle_outline,
                                                              size: 16,
                                                              color:
                                                                  AppColors.ok),
                                                          const SizedBox(
                                                              width: 6),
                                                          Text('Healthy',
                                                              style: TextStyle(
                                                                  fontSize: 12,
                                                                  color: colors
                                                                      .onSurfaceVariant)),
                                                        ],
                                                      )
                                                    : Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .center,
                                                        children: [
                                                          StatusChip(
                                                            label:
                                                                '${issues(s).length} Issues',
                                                            type: ChipType.bad,
                                                          ),
                                                          const SizedBox(
                                                              height: 4),
                                                          Text(
                                                            issues(s)
                                                                .join(' · '),
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: colors
                                                                    .error),
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                        ],
                                                      ))),
                                            DataCell(TextButton(
                                                key: ValueKey(
                                                    'station-report-${s['id']}'),
                                                onPressed: () => open(s),
                                                child: const Text(
                                                    'View station reports'))),
                                          ])
                                      ],
                                    )))
                              else
                                panel(Column(children: [
                                  for (var i = 0; i < stations.length; i++) ...[
                                    if (i > 0) const Divider(height: 1),
                                    Padding(
                                        padding: const EdgeInsets.all(20),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Expanded(
                                                        child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                          Text(
                                                              stations[i]
                                                                      ['name']
                                                                  as String,
                                                              style: const TextStyle(
                                                                  fontSize: 17,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700)),
                                                          const SizedBox(
                                                              height: 5),
                                                          Text(
                                                              '${stations[i]['code']} · ${stations[i]['active_shifts']} shifts · ${stations[i]['pumps']} pumps',
                                                              style: TextStyle(
                                                                  fontSize: 12,
                                                                  color: colors
                                                                      .onSurfaceVariant)),
                                                        ])),
                                                    Wrap(
                                                      spacing: 6,
                                                      runSpacing: 4,
                                                      children: [
                                                        StatusChip(
                                                            label: stations[i][
                                                                        'is_active'] ==
                                                                    true
                                                                ? 'Active'
                                                                : 'Inactive',
                                                            type: stations[i][
                                                                        'is_active'] ==
                                                                    true
                                                                ? ChipType.ok
                                                                : ChipType
                                                                    .draft),
                                                        if (issues(stations[i])
                                                            .isNotEmpty)
                                                          StatusChip(
                                                            label:
                                                                '${issues(stations[i]).length} Flagged',
                                                            type: ChipType.bad,
                                                          ),
                                                      ],
                                                    ),
                                                  ]),
                                              const SizedBox(height: 18),
                                              Wrap(
                                                  spacing: 24,
                                                  runSpacing: 14,
                                                  children: [
                                                    _StationValue(
                                                        label: 'Sales today',
                                                        value: money(stations[i]
                                                            ['today_sales'])),
                                                    _StationValue(
                                                        label: 'Cash reported',
                                                        value: money(stations[i]
                                                            [
                                                            'reported_cash_today'])),
                                                    _StationValue(
                                                        label: 'Measured stock',
                                                        value: CurrencyFormatter
                                                            .formatLitres(value(
                                                                stations[i],
                                                                'stock_litres'))),
                                                  ]),
                                              const SizedBox(height: 16),
                                              Text(
                                                  stations[i]['last_safe_count']
                                                          is Map
                                                      ? 'Last saved safe count: ${money((stations[i]['last_safe_count'] as Map)['amount'])} · ${date((stations[i]['last_safe_count'] as Map)['business_date'])}'
                                                      : 'Safe count not recorded',
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      color: colors
                                                          .onSurfaceVariant,
                                                      height: 1.5)),
                                              const SizedBox(height: 8),
                                              Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: TextButton.icon(
                                                      key: ValueKey(
                                                          'station-report-${stations[i]['id']}'),
                                                      onPressed: () =>
                                                          open(stations[i]),
                                                      icon: const Icon(
                                                          Icons.arrow_forward,
                                                          size: 17),
                                                      label: const Text(
                                                          'View station reports'))),
                                            ])),
                                  ]
                                ])),
                              const SizedBox(height: 20),
                              Wrap(spacing: 12, runSpacing: 8, children: [
                                TextButton.icon(
                                    onPressed: widget.onPeople,
                                    icon: const Icon(Icons.people_outline,
                                        size: 18),
                                    label: const Text('Manage people')),
                                TextButton.icon(
                                    onPressed: widget.onSetup,
                                    icon: const Icon(Icons.tune, size: 18),
                                    label: const Text('Guided station setup')),
                              ]),
                            ]))));
  }
}

class _StationValue extends StatelessWidget {
  const _StationValue({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 5),
        Text(value,
            style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()])),
      ]);
}
