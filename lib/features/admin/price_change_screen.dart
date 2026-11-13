import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/widgets/operational_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/widgets/restricted_access_view.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

class PriceChangeScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSuccess;

  const PriceChangeScreen({
    super.key,
    required this.onBack,
    required this.onSuccess,
  });

  @override
  State<PriceChangeScreen> createState() => _PriceChangeScreenState();
}

class _PriceChangeScreenState extends State<PriceChangeScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;

  String _selectedProduct = 'PMS';
  late TextEditingController _newPriceController;
  final TextEditingController _authorizedReasonController =
      TextEditingController();
  late Map<int, TextEditingController> _meterControllers;

  bool _metersDirty = false;

  @override
  bool get hasUnsavedWork =>
      _authorizedReasonController.text.trim().isNotEmpty ||
      _newPriceController.text.trim() != _currentPriceText(_selectedProduct) ||
      _metersDirty;

  String _currentPriceText(String product) {
    final price = product == 'PMS' ? state.pmsPrice : state.agoPrice;
    return price > 0 ? price.toStringAsFixed(0) : '';
  }

  @override
  void initState() {
    super.initState();
    ShellBackGuard.register(this);
    _newPriceController =
        TextEditingController(text: _currentPriceText(_selectedProduct));
    _authorizedReasonController.addListener(_onReasonChanged);
    _meterControllers = {
      for (var n in state.nozzles)
        n.nozzleNumber: TextEditingController(
          text: (n.closingReading ?? n.openingReading).toStringAsFixed(1),
        )
    };
    for (var c in _meterControllers.values) {
      c.addListener(_onMeterChanged);
    }
  }

  void _onMeterChanged() {
    final dirty = !_areMetersAtBaseline();
    if (dirty != _metersDirty && mounted) setState(() => _metersDirty = dirty);
  }

  bool _areMetersAtBaseline() {
    for (var n in state.nozzles) {
      final controller = _meterControllers[n.nozzleNumber];
      if (controller == null) continue;
      final baseline =
          (n.closingReading ?? n.openingReading).toStringAsFixed(1);
      if (controller.text.trim() != baseline) return false;
    }
    return true;
  }

  void _onReasonChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ShellBackGuard.unregister(this);
    _authorizedReasonController.removeListener(_onReasonChanged);
    _newPriceController.dispose();
    _authorizedReasonController.dispose();
    for (var c in _meterControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onProductChanged(String? prod) {
    if (prod == null) return;
    setState(() {
      _selectedProduct = prod;
      _newPriceController.text = _currentPriceText(prod);
    });
  }

  Future<void> _handleBack() async {
    if (!hasUnsavedWork) {
      widget.onBack();
      return;
    }
    final discard = await confirmDiscardChanges(
      context,
      title: 'Discard price change?',
      message:
          'This screen has unsaved price authorization input. Leaving now discards it.',
    );
    if (discard) widget.onBack();
  }

  Future<void> _submit() async {
    if (state.currentStationCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Configure and select a station before changing prices.')));
      return;
    }
    final reason = _authorizedReasonController.text.trim();
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: Text(
              'Enter a custom authorization directive before applying the price change.'),
        ),
      );
      return;
    }

    final newPrice =
        double.tryParse(_newPriceController.text.trim().replaceAll(',', '')) ??
            0.0;
    if (newPrice <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: Text('Please enter a valid retail price'),
        ),
      );
      return;
    }

    final oldPrice =
        _selectedProduct == 'PMS' ? state.pmsPrice : state.agoPrice;
    final dialogDark = Theme.of(context).brightness == Brightness.dark;
    final dialogScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apply station-wide price change?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$_selectedProduct: ${CurrencyFormatter.formatNaira(oldPrice)}/L  →  ${CurrencyFormatter.formatNaira(newPrice)}/L',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: dialogScheme.onSurface),
            ),
            const SizedBox(height: 10),
            Text(
              'Confirm the price instruction and recorded meter readings before applying the change.',
              style:
                  TextStyle(fontSize: 13, color: dialogScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Directive: $reason',
              style:
                  TextStyle(fontSize: 12, color: dialogScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: dialogDark
                    ? AppColors.darkInput
                    : AppColors.tableHeaderSurface,
                borderRadius: AppRadii.controlRadius,
                border: Border.all(color: dialogScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(Icons.shield_outlined,
                      size: 16,
                      color: dialogDark
                          ? AppColors.darkBankInk
                          : AppColors.primary),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Dual-custody audit trail: Applied under Director authority (${state.currentUser.fullName}). All previous sales lock at the old tariff; new tariff takes effect immediately with recorded meter cutoffs.',
                      style: TextStyle(
                          fontSize: 11, color: dialogScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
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
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
            ),
            child:
                const Text('Apply New Price', style: TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // Collect meter snapshots
    final Map<int, double> snapshots = {};
    for (var n
        in state.nozzles.where((n) => n.productName == _selectedProduct)) {
      final dial = double.tryParse(
          (_meterControllers[n.nozzleNumber]?.text ?? '')
              .trim()
              .replaceAll(',', ''));
      if (dial == null ||
          !dial.isFinite ||
          dial < n.openingReading ||
          (n.closingReading != null && dial < n.closingReading!)) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('Enter a valid, non-decreasing cutoff for ${n.label}.')));
        return;
      }
      snapshots[n.nozzleNumber] = dial;
    }

    try {
      state.authorizePriceChange(
        product: _selectedProduct,
        newPrice: newPrice,
        reason: reason,
        meterSnapshots: snapshots,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Price change was not applied: $e'),
          ),
        );
      }
      return;
    }

    final appliedPrice =
        _selectedProduct == 'PMS' ? state.pmsPrice : state.agoPrice;
    if (appliedPrice != newPrice) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text('Price change did not take effect. Please retry.'),
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.ok,
        behavior: SnackBarBehavior.floating,
        content: Text(
          '$_selectedProduct price changed to ${CurrencyFormatter.formatNaira(newPrice)}/L! Transition meter dials captured across all pumps.',
        ),
      ),
    );

    widget.onSuccess();
  }

  @override
  Widget build(BuildContext context) {
    if (state.currentUser.role != UserRole.director) {
      return _buildRestrictedAccess();
    }

    final reasonReady = _authorizedReasonController.text.trim().isNotEmpty;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Fuel prices',
      guidance: const [
        'Check the station and select the product to change.',
        'Enter the new price and each affected meter reading at the time of the change.',
        'Give the reason and review the change before confirming.'
      ],
      appBar: WorkspaceAppBar(
        context: context,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _handleBack,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Fuel prices',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('Selling prices per litre',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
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
                const OperationalPageHeader(
                    eyebrow: 'STATION OPERATIONS',
                    title: 'Update fuel prices',
                    description:
                        'Enter the new price and the meter reading where it starts for each affected nozzle.'),

                // Scope and Audit Bar
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant),
                    borderRadius: AppRadii.cardRadius,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 600;
                      final stationChip = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.storefront_outlined,
                              size: 15, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Station: ${state.currentStationName}',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface),
                            ),
                          ),
                        ],
                      );
                      final auditChip = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.shield_outlined,
                              size: 15,
                              color: dark
                                  ? AppColors.darkOkInk
                                  : AppColors.primary),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Only authorised staff can change prices',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: dark
                                      ? AppColors.darkOkInk
                                      : AppColors.primary),
                            ),
                          ),
                        ],
                      );
                      final timingChip = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.schedule,
                              size: 15, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'New prices start when saved',
                              style: TextStyle(
                                  fontSize: 12, color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      );

                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            stationChip,
                            const SizedBox(height: 6),
                            timingChip,
                            const SizedBox(height: 6),
                            auditChip,
                          ],
                        );
                      }

                      return Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: 8,
                        children: [stationChip, timingChip, auditChip],
                      );
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Product',
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: scheme.onSurfaceVariant)),
                                  const SizedBox(height: 6),
                                  DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    initialValue: _selectedProduct,
                                    items: [
                                      DropdownMenuItem(
                                          value: 'PMS',
                                          child: Text(
                                              'PMS · ${CurrencyFormatter.formatNaira(state.pmsPrice)}',
                                              overflow: TextOverflow.ellipsis)),
                                      DropdownMenuItem(
                                          value: 'AGO',
                                          child: Text(
                                              'AGO · ${CurrencyFormatter.formatNaira(state.agoPrice)}',
                                              overflow: TextOverflow.ellipsis)),
                                    ],
                                    onChanged: _onProductChanged,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('New Retail Price (₦/L) *',
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: scheme.onSurface,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 6),
                                  TextField(
                                    controller: _newPriceController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                          RegExp(r'[0-9.,]'))
                                    ],
                                    decoration: const InputDecoration(
                                        prefixText:
                                            CurrencyFormatter.nairaSymbol),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text('Price instruction / reason *',
                            style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurface,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _authorizedReasonController,
                          decoration: const InputDecoration(
                            hintText: 'Reason and authorisation reference',
                          ),
                          maxLines: 2,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          reasonReady
                              ? 'This reason will be saved with the price instruction.'
                              : 'Enter the reason for this price change.',
                          style: TextStyle(
                            fontSize: 12,
                            color: reasonReady
                                ? scheme.onSurfaceVariant
                                : (dark ? AppColors.darkBadInk : AppColors.bad),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacing.xs),

                // Transition Meter Readings
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Meter readings at price change',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: scheme.onSurface),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Enter current physical meter reading on each $_selectedProduct pump at the moment of price change:',
                          style: TextStyle(
                              fontSize: 13, color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ...state.nozzles
                            .where((n) => n.productName == _selectedProduct)
                            .map((n) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 140,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('${n.label} (${n.productName})',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: scheme.onSurface)),
                                      Text('Tank ${n.tankCode}',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: scheme.onSurfaceVariant)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: TextField(
                                    controller:
                                        _meterControllers[n.nozzleNumber],
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                      suffixText: 'L',
                                      contentPadding: EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? AppColors.darkCard
              : AppColors.background,
          border: Border(
              top: BorderSide(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppColors.darkLine
                      : AppColors.line)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.security_update_good),
                  onPressed: reasonReady ? _submit : null,
                  label: const Text('Apply price'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: _handleBack,
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRestrictedAccess() {
    return RestrictedAccessView(
      title: 'Fuel prices',
      message:
          'Central retail price governance is limited to the Director role.',
      onBack: widget.onBack,
    );
  }
}
