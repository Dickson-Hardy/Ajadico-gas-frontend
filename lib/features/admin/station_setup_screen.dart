import '../../core/widgets/workspace_app_bar.dart';
import '../manager/tank_connections_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/operations_policy_setup_card.dart';
import '../../core/widgets/restricted_access_view.dart';
import '../../core/widgets/company_onboarding_card.dart';
import '../../core/widgets/pump_editor_dialog.dart';
import '../manager/tank_changeover_dialog.dart';
import 'price_change_screen.dart';
import '../../core/theme/app_spacing.dart';

/// Director & Admin Forecourt & Station Infrastructure Setup Screen (BRD §1, §3.1, §7)
/// Allows Central Management to configure pumps, tanks, interlocked manifolds, and nozzle plumbing.
class StationSetupScreen extends StatefulWidget {
  final VoidCallback onBack;

  const StationSetupScreen({
    super.key,
    required this.onBack,
  });

  @override
  State<StationSetupScreen> createState() => _StationSetupScreenState();
}

class _StationSetupScreenState extends State<StationSetupScreen> {
  final state = StationAppState.instance;
  bool _isSaving = false;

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

  Future<bool> _confirmSafetyChange({
    required String title,
    required String message,
    required String confirmLabel,
    required Color confirmColor,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message,
            style: TextStyle(
                fontSize: 14, color: Theme.of(context).colorScheme.onSurface)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
            ),
            child: Text(confirmLabel, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _reassignNozzle(int nozzleNumber, String targetTankCode,
      {String? fromTankCode}) async {
    final confirmed = await _confirmSafetyChange(
      title: 'Re-pipe pump $nozzleNumber?',
      message: fromTankCode == null
          ? '${state.pumpLabel(nozzleNumber)} will be re-piped to supply from Tank $targetTankCode.'
          : '${state.pumpLabel(nozzleNumber)} will be re-piped from Tank $fromTankCode to Tank $targetTankCode. Forecourt deliveries from this pump follow the new routing immediately.',
      confirmLabel: 'Re-pipe Pump',
      confirmColor: AppColors.primary,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSaving = true);
    final success =
        await state.assignNozzleSupplyingTank(nozzleNumber, targetTankCode);
    if (mounted) {
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: success ? AppColors.ok : AppColors.cherry,
          content: Text(
            success
                ? '${state.pumpLabel(nozzleNumber)} remapped to supply from Tank $targetTankCode.'
                : 'Failed to update pump pipe routing.',
          ),
        ),
      );
    }
  }

  void _showSetupResultSnackBar(String result,
      {required String createdMessage, required String failedMessage}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: switch (result) {
          'created' => AppColors.ok,
          'queued' => AppColors.warn,
          _ => AppColors.bad,
        },
        behavior: SnackBarBehavior.floating,
        content: switch (result) {
          'created' => Text(createdMessage),
          'queued' => const Text('Saved — will sync when online'),
          _ => Text(failedMessage),
        },
      ),
    );
  }

  Future<void> _applyStandardPreset() async {
    final confirmed = await _confirmSafetyChange(
      title: 'Apply Standard Hardware Preset?',
      message:
          'This will automatically configure standard filling station equipment for ${state.currentStationName}:\n\n'
          '• Tank PMS-01 (33,000 L PMS, 15,000 L opening)\n'
          '• Tank AGO-01 (33,000 L AGO, 10,000 L opening)\n'
          '• Pump 1 (Dispenser 1: PMS Nozzle + AGO Nozzle)\n'
          '• Pump 2 (Dispenser 2: PMS Nozzle + AGO Nozzle)\n\n'
          'Existing equipment will be preserved.',
      confirmLabel: 'Apply Preset',
      confirmColor: AppColors.primary,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isSaving = true);
    try {
      if (!state.tanks.any((t) => t.code == 'PMS-01')) {
        await state.createTank(
          code: 'PMS-01',
          productCode: 'PMS',
          capacityLitres: 33000,
          initialStockLitres: 15000,
        );
      }
      if (!state.tanks.any((t) => t.code == 'AGO-01')) {
        await state.createTank(
          code: 'AGO-01',
          productCode: 'AGO',
          capacityLitres: 33000,
          initialStockLitres: 10000,
        );
      }
      if (!state.nozzles.any((n) => n.displayName == 'Pump 1 - PMS')) {
        await state.createNozzle(
          displayName: 'Pump 1 - PMS',
          productCode: 'PMS',
          tankCode: 'PMS-01',
          latestMeterReading: 10000.0,
        );
      }
      if (!state.nozzles.any((n) => n.displayName == 'Pump 1 - AGO')) {
        await state.createNozzle(
          displayName: 'Pump 1 - AGO',
          productCode: 'AGO',
          tankCode: 'AGO-01',
          latestMeterReading: 10000.0,
        );
      }
      if (!state.nozzles.any((n) => n.displayName == 'Pump 2 - PMS')) {
        await state.createNozzle(
          displayName: 'Pump 2 - PMS',
          productCode: 'PMS',
          tankCode: 'PMS-01',
          latestMeterReading: 10000.0,
        );
      }
      if (!state.nozzles.any((n) => n.displayName == 'Pump 2 - AGO')) {
        await state.createNozzle(
          displayName: 'Pump 2 - AGO',
          productCode: 'AGO',
          tankCode: 'AGO-01',
          latestMeterReading: 10000.0,
        );
      }
      await state.syncWithSupabase();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.ok,
            content: Text('Standard forecourt hardware successfully applied!'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.cherry,
            content: Text('Could not apply preset. Check connection and retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _showAddTankDialog() async {
    final codeController = TextEditingController();
    final capacityController = TextEditingController();
    final stockController = TextEditingController(text: '0');
    String product = 'PMS';
    String error = '';
    bool isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Add Storage Tank'),
            content: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Tank Code *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: codeController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(hintText: 'T3'),
                      onChanged: (_) => setDialogState(() => error = ''),
                    ),
                    const SizedBox(height: 14),
                    const Text('Product *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      initialValue: product,
                      items: const [
                        DropdownMenuItem(
                            value: 'PMS', child: const Text('PMS')),
                        DropdownMenuItem(
                            value: 'AGO', child: const Text('AGO')),
                      ],
                      onChanged: (v) => setDialogState(() {
                        if (v != null) product = v;
                        error = '';
                      }),
                    ),
                    const SizedBox(height: 14),
                    const Text('Capacity (L) *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: capacityController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                      ],
                      decoration: const InputDecoration(hintText: 'e.g. 15000'),
                      onChanged: (_) => setDialogState(() => error = ''),
                    ),
                    const SizedBox(height: 14),
                    const Text('Initial Stock (L) *',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: stockController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                      ],
                      decoration: const InputDecoration(hintText: '0'),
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
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final code = codeController.text.trim();
                        final capacity = double.tryParse(capacityController.text
                                .trim()
                                .replaceAll(',', '')) ??
                            0.0;
                        final stock = double.tryParse(stockController.text
                                .trim()
                                .replaceAll(',', '')) ??
                            0.0;
                        if (code.isEmpty) {
                          setDialogState(() => error = 'Enter a tank code.');
                          return;
                        }
                        if (capacity <= 0) {
                          setDialogState(() =>
                              error = 'Enter a capacity greater than 0 L.');
                          return;
                        }
                        if (stock < 0) {
                          setDialogState(() =>
                              error = 'Initial stock cannot be negative.');
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          error = '';
                        });
                        final result = await state.createTank(
                          code: code,
                          productCode: product,
                          capacityLitres: capacity,
                          initialStockLitres: stock,
                        );
                        if (!mounted) return;
                        if (ctx.mounted) Navigator.pop(ctx);
                        _showSetupResultSnackBar(
                          result,
                          createdMessage: 'Tank $code created',
                          failedMessage: 'Could not add tank',
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                child: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Add Tank'),
              ),
            ],
          );
        },
      ),
    );

    codeController.dispose();
    capacityController.dispose();
    stockController.dispose();
  }

  Future<void> _showAddNozzleDialog() async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PumpEditorDialog());
    if (saved == true && mounted) {
      _showSetupResultSnackBar('created',
          createdMessage: 'Pump saved', failedMessage: 'Pump was not saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (state.currentUser.role != UserRole.director) {
      return _buildRestrictedAccess();
    }

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: WorkspaceAppBar(
        context: context,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Station & Forecourt Setup',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            Text(
              '${state.currentStationName} (${state.currentStationCode})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: widget.onBack,
        ),
        actions: [
          if (state.hasInterlockedTanks)
            if (MediaQuery.sizeOf(context).width < 600)
              IconButton(
                icon: const Icon(Icons.alt_route, color: AppColors.amber),
                tooltip: 'Execute Manifold Switch',
                onPressed: () => TankChangeoverDialog.show(context, state),
              )
            else
              TextButton.icon(
                icon: const Icon(Icons.alt_route, color: AppColors.amber),
                label: const Text('Execute Manifold Switch',
                    style: TextStyle(
                        color: AppColors.primary, fontWeight: FontWeight.w600)),
                onPressed: () => TankChangeoverDialog.show(context, state),
              ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Station Infrastructure Overview Card
                const CompanyOnboardingCard(),
                const SizedBox(height: AppSpacing.md),
                const OperationsPolicySetupCard(),
                const SizedBox(height: AppSpacing.md),
                // 1. Explicit Storage Tanks & Manifold Configuration Section
                OutlinedButton.icon(
                    onPressed: () => TankConnectionsDialog.show(context, state),
                    icon: const Icon(Icons.account_tree_outlined),
                    label: const Text('Tank connections')),
                const SizedBox(height: 16),
                _buildTanksSection(context),
                const SizedBox(height: AppSpacing.xl),

                // 2. Opening Physical Stock & Calibration Dips Section
                _buildOpeningStockSection(context),
                const SizedBox(height: AppSpacing.xl),

                // 3. Named Forecourt Pumps & Dispenser Routing Section
                _buildNamedPumpsSection(context),
                const SizedBox(height: AppSpacing.xl),

                // 4. Fuel prices Section
                _buildPricesSection(context),
                const SizedBox(height: AppSpacing.xl),

                // 5. Review station setup Section
                _buildReviewSection(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRestrictedAccess() {
    return RestrictedAccessView(
      title: 'Station & Forecourt Setup',
      onBack: widget.onBack,
    );
  }

  Widget _buildTanksSection(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Tanks and fuel',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: colors.onSurface),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_circle_outline, size: 18),
              label: const Text('Add Tank'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _isSaving ? null : _showAddTankDialog,
            ),
            if (state.tanks.isEmpty)
              FilledButton.icon(
                icon: const Icon(Icons.bolt, size: 18),
                label: const Text('Standard Preset'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _isSaving ? null : _applyStandardPreset,
            ),
            Text(
              '${state.tanks.length} Tanks Registered',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (state.tanks.isEmpty)
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.bolt, color: AppColors.primary, size: 22),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text('Standard Forecourt Preset Available',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Fast-track configuration by auto-generating standard 33,000L PMS and AGO underground storage tanks and 4 dispensing nozzles.',
                    style:
                        TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _isSaving ? null : _applyStandardPreset,
                    icon: const Icon(Icons.flash_on, size: 16),
                    label: const Text('Apply Standard Hardware Preset'),
                  ),
                ],
              ),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.alt_route, color: colors.onSurface),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            'Tank connections',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: colors.onSurface),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: state.hasInterlockedTanks
                            ? AppColors.warnSurface
                            : AppColors.lightEmerald,
                        borderRadius: AppRadii.controlRadius,
                      ),
                      child: Text(
                        state.hasInterlockedTanks
                            ? 'Interlocked Manifold Station'
                            : 'Fixed Dedicated Piping',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: state.hasInterlockedTanks
                              ? AppColors.warnInk
                              : AppColors.okInk,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Configure shared manifold changeover valves or fixed one-to-one tank-to-pump piping for this station.',
                  style:
                      TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.sm),
                Divider(color: colors.outlineVariant),
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Product tank connections'),
                    subtitle: const Text(
                        'Choose the tanks and pumps in each connection. The manager switches one supplying tank at a time.'),
                    onTap: () => TankConnectionsDialog.show(context, state),
                    trailing: const Icon(Icons.chevron_right)),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ...state.tanks.map((tank) {
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: tank.product == 'PMS'
                                  ? AppColors.warnSurface
                                  : AppColors.lightEmerald,
                              borderRadius: AppRadii.controlRadius,
                            ),
                            child: Text(
                              '${tank.code} • ${tank.product}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: tank.product == 'PMS'
                                    ? AppColors.warnInk
                                    : AppColors.okInk,
                              ),
                            ),
                          ),
                          Text(
                            'Capacity: ${CurrencyFormatter.formatLitres(tank.capacity)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ],
                      ),
                      if (state.hasInterlockedTanks && tank.isInterlocked)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: tank.isActiveSupply
                                ? AppColors.lightEmerald
                                : AppColors.warnSurface,
                            borderRadius: AppRadii.controlRadius,
                            border: Border.all(
                              color: tank.isActiveSupply
                                  ? AppColors.emerald
                                  : AppColors.amber,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                tank.isActiveSupply
                                    ? Icons.check_circle
                                    : Icons.pause_circle_outline,
                                size: 14,
                                color: tank.isActiveSupply
                                    ? AppColors.okInk
                                    : AppColors.warnInk,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                tank.isActiveSupply
                                    ? 'ACTIVE SUPPLY'
                                    : 'STANDBY',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: tank.isActiveSupply
                                      ? AppColors.okInk
                                      : AppColors.warnInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (state.hasInterlockedTanks) ...[
                    Divider(color: colors.outlineVariant),
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tank.isInterlocked
                            ? tank.connectionName
                            : 'Independent tank'),
                        subtitle: Text(tank.isInterlocked
                            ? (tank.isActiveSupply
                                ? 'Supplying connected pumps'
                                : 'Standby tank')
                            : 'Pumps use their assigned tank'),
                        onTap: () => TankConnectionsDialog.show(context, state),
                        trailing: const Icon(Icons.chevron_right)),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildOpeningStockSection(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Starting stock & tank dips',
          style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: colors.onSurface),
        ),
        const SizedBox(height: 4),
        Text(
          'Physical dip calibration versus book inventory baseline.',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: AppRadii.cardRadius,
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_outlined, size: 20, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Initial physical dips establish the verified audit baseline for forecourt inventory reconciliation. Dip calibration cannot be falsified after launch without creating variance alerts.',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurface),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ...state.tanks.map((tank) {
          final variance = tank.physicalDip - tank.bookStock;
          final isNormal = variance.abs() <= 50;
          final isModerate = variance.abs() <= 150;
          final statusColor = isNormal
              ? AppColors.okInk
              : (isModerate ? AppColors.warnInk : AppColors.cherry);
          final statusBg = isNormal
              ? AppColors.lightEmerald
              : (isModerate ? AppColors.warnSurface : AppColors.lightCherry);

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: tank.product == 'PMS'
                              ? AppColors.warnSurface
                              : AppColors.lightEmerald,
                          borderRadius: AppRadii.badgeRadius,
                        ),
                        child: Text(
                          '${tank.code} (${tank.product})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: tank.product == 'PMS'
                                ? AppColors.warnInk
                                : AppColors.okInk,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: AppRadii.badgeRadius,
                        ),
                        child: Text(
                          isNormal
                              ? 'Normal Baseline'
                              : (isModerate
                                  ? 'Moderate Variance'
                                  : 'Audit Alert'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Physical Dip: ${CurrencyFormatter.formatLitres(tank.physicalDip)}',
                        style: TextStyle(
                            fontSize: 12, color: colors.onSurfaceVariant),
                      ),
                      Text(
                        'Calculated Book: ${CurrencyFormatter.formatLitres(tank.bookStock)}',
                        style: TextStyle(
                            fontSize: 12, color: colors.onSurfaceVariant),
                      ),
                      Text(
                        'Variance: ${variance >= 0 ? "+" : ""}${CurrencyFormatter.formatLitres(variance)}',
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
            ),
          );
        }),
      ],
    );
  }

  Widget _buildNamedPumpsSection(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Pump connections',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: colors.onSurface),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_circle_outline, size: 18),
              label: const Text('Add Pump'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _isSaving ? null : _showAddNozzleDialog,
            ),
            Text(
              '${state.nozzles.length} Pumps Configured',
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: AppRadii.cardRadius,
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 20, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Pump identities (UUIDs) and nozzle numbers are permanently tracked for audit integrity. Renaming a pump (e.g. \'Pump 1 - Island A\') or re-piping it to another tank updates forecourt routing without breaking transaction history or meter continuity.',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurface),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ...state.nozzles.map((nozzle) {
          final eligibleTanks = state.tanks
              .where((t) => t.product == nozzle.productName)
              .toList();

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: LayoutBuilder(builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 460;
                final pumpInfo = Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.onSurface,
                        borderRadius: AppRadii.cardRadius,
                      ),
                      child: Text(
                        'P',
                        style: TextStyle(
                            color: colors.surface,
                            fontWeight: FontWeight.bold,
                            fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${nozzle.label} (${nozzle.productName})',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            nozzle.isPendingSync
                                ? 'Waiting to sync — the server assigns the pump number'
                                : 'Latest Meter: ${CurrencyFormatter.formatLitres(nozzle.openingReading)}',
                            style: TextStyle(
                                fontSize: 12, color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Rename pump',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: _isSaving
                          ? null
                          : () async {
                              await showDialog<bool>(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (_) =>
                                      PumpEditorDialog(pump: nozzle));
                              if (mounted) setState(() {});
                            },
                    ),
                  ],
                );

                final supplyingTankWidget = Column(
                  crossAxisAlignment: isNarrow
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.end,
                  children: [
                    Text('Supplying Tank:',
                        style: TextStyle(
                            fontSize: 12, color: colors.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    DropdownButton<String>(
                      value: nozzle.tankCode,
                      underline: Container(height: 2, color: colors.primary),
                      items: eligibleTanks.map((t) {
                        return DropdownMenuItem<String>(
                          value: t.code,
                          child: Text('Tank ${t.code} (${t.product})',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                        );
                      }).toList(),
                      onChanged: _isSaving
                          ? null
                          : (newTank) {
                              if (newTank != null &&
                                  newTank != nozzle.tankCode) {
                                _reassignNozzle(nozzle.nozzleNumber, newTank,
                                    fromTankCode: nozzle.tankCode);
                              }
                            },
                    ),
                  ],
                );

                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      pumpInfo,
                      const SizedBox(height: AppSpacing.xs),
                      supplyingTankWidget,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: pumpInfo),
                    const SizedBox(width: AppSpacing.sm),
                    supplyingTankWidget,
                  ],
                );
              }),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPricesSection(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Fuel prices',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: colors.onSurface),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.price_change_outlined, size: 18),
              label: const Text('Authorize Price Change'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (ctx) => PriceChangeScreen(
                    onBack: () => Navigator.pop(ctx),
                    onSuccess: () {
                      Navigator.pop(ctx);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Active retail prices applied to forecourt dispenser meter calculations.',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PMS (Petrol)',
                          style: TextStyle(
                              fontSize: 12, color: colors.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text(
                        CurrencyFormatter.formatNaira(state.pmsPrice),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text('per Litre',
                          style: TextStyle(
                              fontSize: 11, color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('AGO (Diesel)',
                          style: TextStyle(
                              fontSize: 12, color: colors.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text(
                        CurrencyFormatter.formatNaira(state.agoPrice),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text('per Litre',
                          style: TextStyle(
                              fontSize: 11, color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReviewSection(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final totalCapacity =
        state.tanks.fold<double>(0.0, (acc, t) => acc + t.capacity);
    final isConfigured = state.tanks.isNotEmpty && state.nozzles.isNotEmpty;

    // (fg, bg) ink pairs chosen for AA contrast on their tinted surfaces.
    final tanksTone = dark
        ? (AppColors.darkBankInk, AppColors.darkInput)
        : (AppColors.bankInk, AppColors.bankSurface);
    final tealTone = dark
        ? (AppColors.darkOkInk, AppColors.darkOkSurface)
        : (AppColors.okInk, AppColors.lightEmerald);
    final amberTone = dark
        ? (AppColors.darkWarnInk, AppColors.darkWarnSurface)
        : (AppColors.warnInk, AppColors.warnSurface);
    final redTone = dark
        ? (AppColors.darkBadInk, AppColors.darkBadSurface)
        : (AppColors.badInk, AppColors.lightCherry);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.assessment_outlined,
                    color: AppColors.primary, size: 22),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Review station setup',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: colors.onSurface),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _buildSummaryBadge(
                  '${state.tanks.length} Tanks',
                  '${CurrencyFormatter.formatLitres(totalCapacity)} cap',
                  tanksTone.$1,
                  tanksTone.$2,
                ),
                _buildSummaryBadge(
                  '${state.nozzles.length} Pumps',
                  'Active nozzles',
                  tealTone.$1,
                  tealTone.$2,
                ),
                _buildSummaryBadge(
                  state.hasInterlockedTanks ? 'Interlocked' : 'Fixed Dedicated',
                  'Piping mode',
                  state.hasInterlockedTanks ? amberTone.$1 : tealTone.$1,
                  state.hasInterlockedTanks ? amberTone.$2 : tealTone.$2,
                ),
                _buildSummaryBadge(
                  isConfigured ? 'Ready for Audit' : 'Incomplete',
                  isConfigured ? 'Pumps & Tanks Set' : 'Missing Config',
                  isConfigured ? tealTone.$1 : redTone.$1,
                  isConfigured ? tealTone.$2 : redTone.$2,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Forecourt setup parameters are cryptographically logged to the audit trail. Starting live commercial operations requires manager opening meter verification and attendant handover assignment.',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryBadge(String title, String subtitle, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadii.controlRadius,
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 12, color: fg)),
          Text(subtitle,
              style:
                  TextStyle(fontSize: 10, color: fg.withValues(alpha: 0.85))),
        ],
      ),
    );
  }
}
