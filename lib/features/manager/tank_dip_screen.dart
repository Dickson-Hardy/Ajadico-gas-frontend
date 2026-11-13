import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/widgets/operational_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_time_formatter.dart';
import '../../core/widgets/forecourt_tank_gauge.dart';
import '../../core/widgets/status_chip.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

class TankDipItem {
  final String code;
  final String product;
  final double capacity;
  final double calculatedStock;
  double? physicalDip;

  TankDipItem({
    required this.code,
    required this.product,
    required this.capacity,
    required this.calculatedStock,
    this.physicalDip,
  });

  double get variance {
    if (physicalDip == null) return 0.0;
    return physicalDip! - calculatedStock;
  }
}

class TankDipScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSuccess;

  const TankDipScreen({
    super.key,
    required this.onBack,
    required this.onSuccess,
  });

  @override
  State<TankDipScreen> createState() => _TankDipScreenState();
}

class _TankDipScreenState extends State<TankDipScreen> with UnsavedWorkAware {
  final state = StationAppState.instance;
  late List<TankDipItem> _tanks;
  late Map<String, TextEditingController> _controllers;
  late Map<String, TextEditingController> _stickControllers;
  final Map<String, String> _fieldErrors = {};
  Map<String, String> _initialValues = {};
  bool _isSubmitting = false;

  @override
  bool get hasUnsavedWork {
    for (final entry in _controllers.entries) {
      if (entry.value.text.trim() != (_initialValues[entry.key] ?? ''))
        return true;
    }
    for (final entry in _stickControllers.entries) {
      if (entry.value.text.trim() != (_initialValues[entry.key] ?? ''))
        return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _initTanks();
    ShellBackGuard.register(this);
  }

  void _initTanks() {
    _tanks = state.tanks.map((t) {
      return TankDipItem(
        code: t.code,
        product: t.product,
        capacity: t.capacity,
        calculatedStock: t.bookStock,
        physicalDip: null,
      );
    }).toList();

    _controllers = {
      for (var t in _tanks) t.code: TextEditingController(),
    };
    _stickControllers = {
      for (var t in _tanks) t.code: TextEditingController(),
    };
    _initialValues = {
      for (var t in _tanks) t.code: _controllers[t.code]!.text,
    };
  }

  @override
  void dispose() {
    ShellBackGuard.unregister(this);
    for (var c in _controllers.values) {
      c.dispose();
    }
    for (var c in _stickControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Dip-stick reading is optional; when captured it is kept with the audit
  /// trail so the physical measurement can be re-checked later.
  double? _dipStickCm(String tankCode) {
    final raw = _stickControllers[tankCode]!.text.trim();
    if (raw.isEmpty) return null;
    final parsed = double.tryParse(raw.replaceAll(',', ''));
    if (parsed == null || parsed < 0) return null;
    return parsed;
  }

  String? _validateDipStick(String tankCode) {
    final raw = _stickControllers[tankCode]!.text.trim();
    if (raw.isEmpty) return null;
    final parsed = double.tryParse(raw.replaceAll(',', ''));
    if (parsed == null) return 'Enter a valid number.';
    if (parsed < 0) return 'Dip stick reading cannot be negative.';
    return null;
  }

  String? _validateDip(TankDipItem tank, {bool allowEmpty = false}) {
    final raw = _controllers[tank.code]!.text.trim();
    if (raw.isEmpty) {
      return allowEmpty
          ? null
          : 'Enter the measured physical dip, or leave blank if this tank was not dipped.';
    }
    final parsed = double.tryParse(raw.replaceAll(',', ''));
    if (parsed == null) return 'Enter a valid number.';
    if (parsed < 0) return 'Dip cannot be negative.';
    if (parsed > tank.capacity) {
      return 'Exceeds capacity of ${CurrencyFormatter.formatLitres(tank.capacity)}.';
    }
    return null;
  }

  void _onDipChanged(TankDipItem tank, String val) {
    final parsed = double.tryParse(val.replaceAll(',', '').trim());
    setState(() {
      tank.physicalDip = parsed;
      if (parsed == null && val.trim().isEmpty) {
        _fieldErrors.remove(tank.code);
      } else {
        final error = _validateDip(tank);
        if (error == null) {
          _fieldErrors.remove(tank.code);
        } else {
          _fieldErrors[tank.code] = error;
        }
      }
    });
  }

  Future<void> _confirmDiscard(VoidCallback onDiscard) async {
    if (!hasUnsavedWork) {
      onDiscard();
      return;
    }
    final discard = await confirmDiscardChanges(
      context,
      title: 'Discard dip readings?',
      message:
          'This screen still has dip entries that have not been submitted. Leaving now discards them.',
    );
    if (discard) onDiscard();
  }

  Future<void> _submit() async {
    final dipped = _tanks
        .where((t) => _controllers[t.code]!.text.trim().isNotEmpty)
        .toList();
    if (dipped.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          backgroundColor: AppColors.warn,
          content: Text(
              'Enter at least one physical dip reading, or go back if no tanks were dipped today.')));
      return;
    }
    final errors = <String, String>{};
    for (var t in dipped) {
      final error = _validateDip(t, allowEmpty: true);
      if (error != null) errors[t.code] = error;
      final stickError = _validateDipStick(t.code);
      if (stickError != null) errors['${t.code}-stick'] = stickError;
    }
    if (errors.isNotEmpty) {
      setState(() {
        _fieldErrors
          ..clear()
          ..addAll(errors);
      });
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      for (var t in dipped) {
        await state.recordTankDipAudit(
          tankCode: t.code,
          physicalDipLitres: t.physicalDip!,
          dipStickCm: _dipStickCm(t.code) ?? 0.0,
        );
        if (!mounted) return;
        _controllers[t.code]!.clear();
        _stickControllers[t.code]!.clear();
        _initialValues[t.code] = '';
        t.physicalDip = null;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: AppColors.ok,
        content: Text(
            '${dipped.length} of ${_tanks.length} tank dip readings saved on this device and queued to sync.'),
      ));
      widget.onSuccess();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.bad,
            content: const Text(
                'Could not save the tank dip readings. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Tank dips',
      guidance: const [
        'Take a fresh dip for each tank you measure.',
        'Enter the measured litres. The dip stick height is optional.',
        'Check the difference before saving. A dip records a measurement; stock corrections stay separate.'
      ],
      appBar: WorkspaceAppBar(
        context: context,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => _confirmDiscard(widget.onBack),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tank dips',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('Measured fuel stock',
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
            constraints: const BoxConstraints(maxWidth: 850),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OperationalPageHeader(
                    eyebrow: 'STATION OPERATIONS',
                    title: 'Record tank dips',
                    description:
                        'Measure each tank and compare the result with calculated stock. Leave tanks you have not measured blank.'),
                _buildMeasurementVersusCorrectionCard(),
                ..._tanks.map((tank) {
                  final v = tank.variance;
                  final entered = tank.physicalDip;
                  final previous = state.tanks
                      .where((item) => item.code == tank.code)
                      .firstOrNull;
                  final currentLevel = entered ??
                      (previous?.physicalDip ?? tank.calculatedStock);
                  final fieldError = _fieldErrors[tank.code];

                  return Card(
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (previous != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                  state.dailyDipConfirmed(
                                          previous, DateTime.now())
                                      ? 'Morning dip recorded today'
                                      : state.dailyDipQueued(
                                              previous, DateTime.now())
                                          ? 'Saved on this device - waiting to sync'
                                          : 'Morning dip still to record today',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                            ),
                          // Graphical Gauge showing dynamic live animation as manager types
                          if (entered == null) ...[
                            Text(
                                'Previous recorded dip · ${CurrencyFormatter.formatLitres(previous?.physicalDip ?? tank.calculatedStock)}. Enter a fresh measurement below.',
                                style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant)),
                            const SizedBox(height: AppSpacing.xs),
                          ],
                          ForecourtTankGauge(
                            tankCode: tank.code,
                            productName: tank.product,
                            capacityLitres: tank.capacity,
                            currentLitres: currentLevel,
                            isDraft: entered != null,
                            calculatedStockLitres: tank.calculatedStock,
                            lastDipTime: entered == null &&
                                    (previous?.lastDipTime.year ?? 0) > 1970
                                ? previous?.lastDipTime
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Dip Input Field & Quick Adjustment
                          LayoutBuilder(builder: (context, constraints) {
                            final narrow = constraints.maxWidth < 600;
                            return Flex(
                              direction:
                                  narrow ? Axis.vertical : Axis.horizontal,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: narrow ? 0 : 2,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Measured fuel (litres)',
                                        style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface),
                                      ),
                                      const SizedBox(height: 6),
                                      TextField(
                                        controller: _controllers[tank.code],
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        inputFormatters: [
                                          FilteringTextInputFormatter.allow(
                                              RegExp(r'[0-9.,]')),
                                        ],
                                        decoration: InputDecoration(
                                          hintText: 'e.g. 32,100',
                                          suffixText: 'Litres',
                                          errorText: fieldError,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 14, vertical: 12),
                                          border: OutlineInputBorder(
                                              borderRadius:
                                                  AppRadii.cardRadius),
                                        ),
                                        onChanged: (val) =>
                                            _onDipChanged(tank, val),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(
                                    width: AppSpacing.md,
                                    height: AppSpacing.md),
                                Expanded(
                                  flex: narrow ? 0 : 1,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Dip stick height (cm, optional)',
                                        style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface),
                                      ),
                                      const SizedBox(height: 6),
                                      TextField(
                                        controller:
                                            _stickControllers[tank.code],
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        inputFormatters: [
                                          FilteringTextInputFormatter.allow(
                                              RegExp(r'[0-9.,]')),
                                        ],
                                        decoration: InputDecoration(
                                          hintText: 'Optional',
                                          suffixText: 'cm',
                                          errorText: _fieldErrors[
                                              '${tank.code}-stick'],
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 14, vertical: 12),
                                          border: OutlineInputBorder(
                                              borderRadius:
                                                  AppRadii.cardRadius),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(
                                    width: AppSpacing.md,
                                    height: AppSpacing.md),
                                Expanded(
                                  flex: narrow ? 0 : 1,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('Difference',
                                          style: TextStyle(
                                              fontSize: 13,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant)),
                                      const SizedBox(height: AppSpacing.xs),
                                      StatusChip(
                                        label: entered == null
                                            ? 'Not entered'
                                            : (v == 0
                                                ? 'Balanced'
                                                : '${v >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres(v.abs())}'),
                                        type: entered == null
                                            ? ChipType.draft
                                            : (v.abs() > 150
                                                ? ChipType.bad
                                                : (v.abs() > 50
                                                    ? ChipType.warn
                                                    : ChipType.ok)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }),
                          _buildVarianceBreakdown(tank, entered, v),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: AppSpacing.md),
                _buildDipHistoryCard(),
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 450;
              final cancelBtn = OutlinedButton(
                onPressed: () => _confirmDiscard(widget.onBack),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Cancel'),
              );
              final submitBtn = ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: AppColors.ok,
                  foregroundColor: Colors.white,
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: const Text('Save dip readings'),
              );
              if (isNarrow) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(width: double.infinity, child: submitBtn),
                    const SizedBox(height: AppSpacing.xs),
                    SizedBox(width: double.infinity, child: cancelBtn),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: cancelBtn),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(flex: 2, child: submitBtn),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMeasurementVersusCorrectionCard() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color:
            dark ? AppColors.darkInput : AppColors.bank.withValues(alpha: 0.08),
        borderRadius: AppRadii.dialogRadius,
        border: Border.all(
            color: dark
                ? AppColors.darkLine
                : AppColors.bank.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline,
              color: dark ? AppColors.darkBankInk : AppColors.bank, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Measured stock and calculated stock',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'A dip records the fuel you measured. It does not change recorded sales or calculated stock. Any difference stays visible for review.',
                  style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                      height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVarianceBreakdown(TankDipItem tank, double? entered, double v) {
    if (entered == null) return const SizedBox.shrink();
    final absV = v.abs();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final isNormal = absV <= 50;
    final isModerate = absV > 50 && absV <= 150;

    final Color statusColor = dark
        ? (isNormal
            ? AppColors.darkOkInk
            : (isModerate ? AppColors.darkWarnInk : AppColors.darkBadInk))
        : (isNormal
            ? AppColors.ok
            : (isModerate ? AppColors.warn : AppColors.bad));
    final String severityLabel = isNormal
        ? 'Normal Operating Tolerance (±50L)'
        : (isModerate
            ? 'Difference needs review'
            : 'Large difference: review required');

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.08),
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: statusColor.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isNormal
                    ? Icons.check_circle
                    : (isModerate ? Icons.warning_amber : Icons.error),
                color: statusColor,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  severityLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 4,
            children: [
              Text('Calculated stock:',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              Text(
                CurrencyFormatter.formatLitres(tank.calculatedStock),
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 4,
            children: [
              Text('Measured stock:',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              Text(
                CurrencyFormatter.formatLitres(entered),
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 4,
            children: [
              Text('Difference (measured − calculated):',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              Text(
                '${v >= 0 ? "+" : "−"}${CurrencyFormatter.formatLitres(absV)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: statusColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDipHistoryCard() {
    final history = state.tankDipHistory;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Previous tank dips (${history.length})',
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
              'Recent physical dip measurements recorded across station tanks.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (history.isEmpty)
              Text(
                'No previous tank dip measurements recorded yet.',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              )
            else
              for (var i = 0; i < history.length && i < 20; i++) ...[
                if (i > 0) const Divider(height: 16),
                Builder(builder: (_) {
                  final row = history[i];
                  final code = row['tank_code']?.toString() ?? 'Tank';
                  final prod = row['product']?.toString() ?? '';
                  final measured =
                      (row['physical_dip_litres'] as num?)?.toDouble() ?? 0;
                  final book =
                      (row['book_stock_litres'] as num?)?.toDouble() ?? 0;
                  final diff =
                      (row['variance_litres'] as num?)?.toDouble() ??
                          (measured - book);
                  final recorded = DateTime.tryParse(
                    row['recorded_at']?.toString() ?? '',
                  );
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showDipDetail(row),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  prod.isEmpty ? code : '$code · $prod',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Measured ${CurrencyFormatter.formatLitres(measured)} vs Book ${CurrencyFormatter.formatLitres(book)}${recorded != null ? ' · ${formatDateAndTime(recorded)}' : ''}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusChip(
                            label:
                                '${diff >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres(diff.abs())}',
                            type: diff.abs() > 150
                                ? ChipType.bad
                                : (diff.abs() > 50
                                    ? ChipType.warn
                                    : ChipType.ok),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right,
                              size: 18, color: scheme.onSurfaceVariant),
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

  void _showDipDetail(Map<String, dynamic> row) {
    final code = row['tank_code']?.toString() ?? 'Tank';
    final prod = row['product']?.toString() ?? '';
    final measured = (row['physical_dip_litres'] as num?)?.toDouble() ?? 0;
    final book = (row['book_stock_litres'] as num?)?.toDouble() ?? 0;
    final diff =
        (row['variance_litres'] as num?)?.toDouble() ?? (measured - book);
    final stickCm = (row['dip_stick_cm'] as num?)?.toDouble();
    final recorded = DateTime.tryParse(row['recorded_at']?.toString() ?? '');
    final notes = row['notes']?.toString();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(prod.isEmpty ? '$code · Tank dip' : '$code · $prod'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (recorded != null)
                _dipDetailRow('Recorded', formatDateAndTime(recorded)),
              if (stickCm != null)
                _dipDetailRow('Dip stick', '${stickCm.toStringAsFixed(1)} cm'),
              _dipDetailRow(
                  'Measured stock', CurrencyFormatter.formatLitres(measured)),
              _dipDetailRow(
                  'Calculated book', CurrencyFormatter.formatLitres(book)),
              _dipDetailRow(
                'Variance',
                '${diff >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres(diff.abs())}',
              ),
              if (notes != null && notes.trim().isNotEmpty) ...[
                const Divider(height: 18),
                Text(notes,
                    style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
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

  Widget _dipDetailRow(String label, String value) {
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
