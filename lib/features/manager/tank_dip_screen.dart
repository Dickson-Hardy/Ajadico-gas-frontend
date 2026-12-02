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

  /// Last saved dip on this tank and the calculated stock at that moment.
  final double? previousDip;
  final DateTime? previousDipAt;
  final double? bookAtPreviousDip;
  double? physicalDip;

  TankDipItem({
    required this.code,
    required this.product,
    required this.capacity,
    required this.calculatedStock,
    this.previousDip,
    this.previousDipAt,
    this.bookAtPreviousDip,
    this.physicalDip,
  });

  bool get hasPreviousDip => previousDip != null && bookAtPreviousDip != null;

  /// Sales, deliveries and returns recorded since the last dip (negative when
  /// more fuel was sold than received).
  double get movementSincePreviousDip =>
      hasPreviousDip ? calculatedStock - bookAtPreviousDip! : 0;

  /// What today's dip should read: last dip moved by the recorded movement.
  /// Before the first dip on a tank, fall back to calculated stock.
  double get expected =>
      hasPreviousDip ? previousDip! + movementSincePreviousDip : calculatedStock;

  double get variance {
    if (physicalDip == null) return 0.0;
    return physicalDip! - expected;
  }
}

/// Dip-check severity shared by the entry card and history.
ChipType dipCheckChip(double difference) {
  if (difference.abs() <= StationAppState.dipCheckToleranceLitres) {
    return ChipType.ok;
  }
  return difference < 0 ? ChipType.bad : ChipType.warn;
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
      final last = state.lastDipFor(t.code);
      return TankDipItem(
        code: t.code,
        product: t.product,
        capacity: t.capacity,
        calculatedStock: t.bookStock,
        previousDip: (last?['physical_dip_litres'] as num?)?.toDouble(),
        previousDipAt: DateTime.tryParse(last?['recorded_at']?.toString() ?? '')
            ?.toLocal(),
        bookAtPreviousDip: (last?['book_stock_litres'] as num?)?.toDouble(),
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
                        'Dip each tank and enter the litres from its calibration chart. The app compares it with the last dip and the sales recorded since. Leave tanks you did not dip blank.'),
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
                          _buildExpectation(tank),
                          const SizedBox(height: AppSpacing.xs),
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
                                      Text('Dip check',
                                          style: TextStyle(
                                              fontSize: 13,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant)),
                                      const SizedBox(height: AppSpacing.xs),
                                      StatusChip(
                                        label: entered == null
                                            ? 'Not entered'
                                            : (v.abs() < 0.5
                                                ? 'Matches'
                                                : '${v > 0 ? 'Excess +' : 'Short −'}${CurrencyFormatter.formatLitres(v.abs())}'),
                                        type: entered == null
                                            ? ChipType.draft
                                            : dipCheckChip(v),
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
                  'How the dip check works',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Expected stock = your last dip − fuel sold since + fuel received since. Example: last dip 43,250 L, 250 L sold, so today should read 43,000 L. A dip of 42,950 L is short by 50 L and is flagged. Delivery dips are recorded separately on Receive delivery.',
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

  Widget _buildExpectation(TankDipItem tank) {
    final muted = TextStyle(
        fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant);
    if (!tank.hasPreviousDip) {
      return Text(
          "First dip on this tank. It becomes the starting point for the next dip check.",
          style: muted);
    }
    final move = tank.movementSincePreviousDip;
    final when = tank.previousDipAt == null
        ? ''
        : ' (${formatDateAndTime(tank.previousDipAt!)})';
    return Column(
      key: ValueKey('dip-expectation-${tank.code}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Last dip: ${CurrencyFormatter.formatLitres(tank.previousDip!)}$when',
            style: muted),
        Text(
            move <= 0
                ? 'Sold since (net): ${CurrencyFormatter.formatLitres(-move)}'
                : 'Received since (net): ${CurrencyFormatter.formatLitres(move)}',
            style: muted),
        Text('Expected now: ${CurrencyFormatter.formatLitres(tank.expected)}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _buildVarianceBreakdown(TankDipItem tank, double? entered, double v) {
    if (entered == null) return const SizedBox.shrink();
    final absV = v.abs();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final isNormal = absV <= StationAppState.dipCheckToleranceLitres;
    final isModerate = !isNormal && v > 0;

    final Color statusColor = dark
        ? (isNormal
            ? AppColors.darkOkInk
            : (isModerate ? AppColors.darkWarnInk : AppColors.darkBadInk))
        : (isNormal
            ? AppColors.ok
            : (isModerate ? AppColors.warn : AppColors.bad));
    final tolerance =
        StationAppState.dipCheckToleranceLitres.toStringAsFixed(0);
    final String severityLabel = isNormal
        ? 'Within $tolerance L of the expected stock'
        : (v < 0
            ? 'Short by ${CurrencyFormatter.formatLitres(absV)}: this will be flagged'
            : 'Excess of ${CurrencyFormatter.formatLitres(absV)}: this will be flagged');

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
              Text(tank.hasPreviousDip ? 'Expected now:' : 'Calculated stock:',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              Text(
                CurrencyFormatter.formatLitres(tank.expected),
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
              Text('Your dip:',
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
              Text('Difference:',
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
              'Each dip is compared with the dip before it and the fuel recorded since.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (history.isEmpty)
              Text(
                'No tank dips recorded yet.',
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
                  final expected =
                      (row['expected_litres'] as num?)?.toDouble();
                  final diff = (row['dip_to_dip_difference_litres'] as num?)
                          ?.toDouble() ??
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
                                  'Dip ${CurrencyFormatter.formatLitres(measured)} · ${expected != null ? 'expected ${CurrencyFormatter.formatLitres(expected)}' : 'first dip, book ${CurrencyFormatter.formatLitres(book)}'}${recorded != null ? ' · ${formatDateAndTime(recorded.toLocal())}' : ''}',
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
                            type: dipCheckChip(diff),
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
    final previousDip = (row['previous_dip_litres'] as num?)?.toDouble();
    final expected = (row['expected_litres'] as num?)?.toDouble();
    final diff = (row['dip_to_dip_difference_litres'] as num?)?.toDouble() ??
        (row['variance_litres'] as num?)?.toDouble() ??
        (measured - book);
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
              if (previousDip != null)
                _dipDetailRow(
                    'Previous dip', CurrencyFormatter.formatLitres(previousDip)),
              if (expected != null)
                _dipDetailRow(
                    'Expected', CurrencyFormatter.formatLitres(expected)),
              _dipDetailRow('Dip', CurrencyFormatter.formatLitres(measured)),
              if (expected == null)
                _dipDetailRow(
                    'Calculated stock', CurrencyFormatter.formatLitres(book)),
              _dipDetailRow(
                'Difference',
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
