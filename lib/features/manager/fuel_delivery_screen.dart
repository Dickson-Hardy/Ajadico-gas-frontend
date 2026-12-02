import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/offline/offline_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/services/camera_compression_service.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_time_formatter.dart';
import '../../core/widgets/evidence_photo_picker.dart';
import '../../core/widgets/forecourt_sync_bar.dart';
import '../../core/widgets/status_chip.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

class FuelDeliveryScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSuccess;

  const FuelDeliveryScreen({
    super.key,
    required this.onBack,
    required this.onSuccess,
  });

  @override
  State<FuelDeliveryScreen> createState() => _FuelDeliveryScreenState();
}

class _FuelDeliveryScreenState extends State<FuelDeliveryScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;
  bool _evidenceCommitted = false;
  final _evidenceOwner = OfflineSyncService.instance.captureOwner;

  int _activeStep = 0;
  String _formError = '';

  String _selectedTank = '';
  final TextEditingController _supplierController = TextEditingController();
  final TextEditingController _waybillNumberController =
      TextEditingController();
  final TextEditingController _statedLitresController = TextEditingController();
  final TextEditingController _dipBeforeController = TextEditingController();
  final TextEditingController _dipAfterController = TextEditingController();
  late final TextEditingController _pricePerLitreController;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  List<CompressedImageResult> _waybillPhotos = [];
  bool _photoRequiredError = false;
  bool _isSubmitting = false;
  String _initialDipBefore = '';

  double get _statedLitres =>
      double.tryParse(
          _statedLitresController.text.trim().replaceAll(',', '')) ??
      0.0;
  double get _dipBefore =>
      double.tryParse(_dipBeforeController.text.trim().replaceAll(',', '')) ??
      0.0;
  double get _dipAfter =>
      double.tryParse(_dipAfterController.text.trim().replaceAll(',', '')) ??
      0.0;
  double get _receivedLitres =>
      (_dipAfter > _dipBefore) ? (_dipAfter - _dipBefore) : 0.0;
  double get _discrepancy => _receivedLitres - _statedLitres;
  double get _purchasePrice =>
      double.tryParse(
          _pricePerLitreController.text.trim().replaceAll(',', '')) ??
      0.0;

  double? get _selectedTankDip {
    for (final t in state.tanks) {
      if (t.code == _selectedTank) return t.physicalDip;
    }
    return null;
  }

  LiveTankStock? get _tankObject {
    for (final t in state.tanks) {
      if (t.code == _selectedTank) return t;
    }
    return null;
  }

  @override
  bool get hasUnsavedWork =>
      _supplierController.text.trim().isNotEmpty ||
      _waybillNumberController.text.trim().isNotEmpty ||
      _statedLitresController.text.trim().isNotEmpty ||
      _dipBeforeController.text != _initialDipBefore ||
      _dipAfterController.text.trim().isNotEmpty ||
      _pricePerLitreController.text.trim().isNotEmpty ||
      _waybillPhotos.isNotEmpty;

  Future<void> _handleBack() async {
    if (_isSubmitting) return;
    if (hasUnsavedWork) {
      final discard = await confirmDiscardChanges(
        context,
        title: 'Discard fuel delivery?',
        message:
            'This delivery has not been saved. Leaving discards the draft.',
      );
      if (discard != true || !mounted) return;
    }
    widget.onBack();
  }

  @override
  void initState() {
    super.initState();
    if (state.tanks.isNotEmpty) {
      _selectedTank = state.tanks.first.code;
      if (state.tanks.first.physicalDip > 0) {
        _dipBeforeController.text =
            state.tanks.first.physicalDip.toStringAsFixed(0);
      }
    }
    _pricePerLitreController = TextEditingController();
    _initialDipBefore = _dipBeforeController.text;
    ShellBackGuard.register(this);
  }

  @override
  void dispose() {
    if (!_evidenceCommitted) {
      CameraCompressionService.instance
          .discardDraftEvidence(_waybillPhotos, _evidenceOwner);
    }
    ShellBackGuard.unregister(this);
    _supplierController.dispose();
    _waybillNumberController.dispose();
    _statedLitresController.dispose();
    _dipBeforeController.dispose();
    _dipAfterController.dispose();
    _pricePerLitreController.dispose();
    super.dispose();
  }

  bool _validateStep(int step) {
    if (step == 0) {
      if (_selectedTank.isEmpty) {
        setState(() => _formError = 'Configure and select a receiving tank.');
        return false;
      }
      if (_supplierController.text.trim().isEmpty) {
        setState(() => _formError = 'Enter the petroleum supplier name.');
        return false;
      }
      if (_waybillNumberController.text.trim().isEmpty) {
        setState(() => _formError = 'Enter the tanker waybill number.');
        return false;
      }
      final stated = double.tryParse(
              _statedLitresController.text.trim().replaceAll(',', '')) ??
          0.0;
      if (stated <= 0) {
        setState(
            () => _formError = 'Enter stated volume in litres from waybill.');
        return false;
      }
      final price = double.tryParse(
              _pricePerLitreController.text.trim().replaceAll(',', '')) ??
          0.0;
      if (price <= 0) {
        setState(() =>
            _formError = 'Enter a purchase price per litre greater than ₦0.');
        return false;
      }
      setState(() => _formError = '');
      return true;
    }
    if (step == 1) {
      final before =
          double.tryParse(_dipBeforeController.text.trim().replaceAll(',', ''));
      if (before == null || before < 0) {
        setState(() =>
            _formError = 'Enter the measured physical dip before discharge.');
        return false;
      }
      final after =
          double.tryParse(_dipAfterController.text.trim().replaceAll(',', ''));
      if (after == null) {
        setState(() =>
            _formError = 'Enter the measured physical dip after discharge.');
        return false;
      }
      if (after <= before) {
        setState(() => _formError =
            'Dip after discharge must be greater than dip before discharge.');
        return false;
      }
      if (_waybillPhotos.isEmpty) {
        setState(() {
          _photoRequiredError = true;
          _formError =
              'Attach the waybill & calibration dip chart photo before proceeding.';
        });
        return false;
      }
      setState(() {
        _photoRequiredError = false;
        _formError = '';
      });
      return true;
    }
    return true;
  }

  void _submit() {
    if (!_validateStep(0) || !_validateStep(1)) return;

    if (_discrepancy < 0) {
      _confirmShortage();
      return;
    }
    _recordDelivery();
  }

  void _confirmShortage() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm short-landing'),
        content: Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: dark ? AppColors.darkWarnSurface : AppColors.warnSurface,
            borderRadius: AppRadii.cardRadius,
            border: Border.all(
                color: dark ? AppColors.darkWarnInk : AppColors.warn),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Received volume is ${CurrencyFormatter.formatLitres(_discrepancy.abs())} below the waybill figure of ${CurrencyFormatter.formatLitres(_statedLitres)}.',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'This shortage will be booked against Tank $_selectedTank and flagged for Manager review with the waybill evidence.',
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Go back'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _recordDelivery();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.bad,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
            child: const Text('Record short-landing'),
          ),
        ],
      ),
    );
  }

  void _recordDelivery() {
    setState(() => _isSubmitting = true);
    try {
      state.recordFuelDelivery(
        tankCode: _selectedTank,
        supplier: _supplierController.text.trim(),
        waybillNumber: _waybillNumberController.text.trim(),
        statedLitres: _statedLitres,
        dipBefore: _dipBefore,
        dipAfter: _dipAfter,
        purchasePrice: _purchasePrice,
        waybillReferences: _waybillPhotos
            .map((photo) => photo.remoteStorageUrl)
            .whereType<String>()
            .toList(),
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.ok,
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Delivery of ${CurrencyFormatter.formatLitres(_receivedLitres)} recorded for Tank $_selectedTank. Check the sync indicator for upload status.',
          ),
        ),
      );

      _evidenceCommitted = true;
      widget.onSuccess();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text(
                'Could not record this fuel delivery: $e. Review the entries and retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _twoUp(List<Widget> children) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 650) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              children[0],
              const SizedBox(height: AppSpacing.md),
              children[1]
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: children[0]),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: children[1]),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final pageDark = Theme.of(context).brightness == Brightness.dark;
    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Fuel delivery',
      guidance: const [
        'Choose the receiving tank and enter the supplier and waybill details.',
        'Record the tank dip before and after delivery.',
        'Review the difference and attach the waybill before saving.'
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
            const Text('Fuel delivery',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('${state.currentUser.displayName} · Fuel received',
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
      body: Column(
        children: [
          // Forecourt Sync Bar
          ForecourtSyncBar(stationName: state.currentStationName),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Form(
                    key: _formKey,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const OperationalPageHeader(
                            eyebrow: 'STATION OPERATIONS',
                            title: 'Record a fuel delivery',
                            description:
                                'Enter the delivery details, measure the receiving tank, then review the litres received.'),

                        // Error Banner if step validation fails
                        if (_formError.isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: pageDark
                                  ? AppColors.darkBadSurface
                                  : AppColors.badSurface,
                              borderRadius: AppRadii.cardRadius,
                              border: Border.all(
                                  color: pageDark
                                      ? AppColors.darkBadInk
                                      : AppColors.bad),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.error_outline,
                                    color: pageDark
                                        ? AppColors.darkBadInk
                                        : AppColors.bad,
                                    size: 20),
                                const SizedBox(width: AppSpacing.xs),
                                Expanded(
                                  child: Text(
                                    _formError,
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: pageDark
                                            ? AppColors.darkBadInk
                                            : AppColors.bad),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],

                        // Step Navigation Stepper
                        _buildStepNavigationTabs(),
                        const SizedBox(height: AppSpacing.md),

                        // Active Step Content
                        if (_activeStep == 0) ...[
                          _buildStep0DeliveryDetails(),
                        ] else if (_activeStep == 1) ...[
                          _buildStep1MeasuredQuantities(),
                        ] else ...[
                          _buildStep2ReviewAndStockImpact(),
                        ],

                        const SizedBox(height: AppSpacing.md),
                        _buildDeliveryHistoryCard(),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomActionBar(),
    );
  }

  Widget _buildStepNavigationTabs() {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          _buildStepTab(0, '1. Details', Icons.local_shipping_outlined),
          _buildStepTab(1, '2. Measurements', Icons.straighten_outlined),
          _buildStepTab(2, '3. Review', Icons.verified_outlined),
        ],
      ),
    );
  }

  Widget _buildStepTab(int step, String label, IconData icon) {
    final isSelected = _activeStep == step;
    final isDone = _activeStep > step;

    return Expanded(
      child: InkWell(
        onTap: () {
          if (step > _activeStep) {
            // Validate every step between the current and the target so
            // the user can never jump into a later step with incomplete data.
            for (var i = _activeStep; i < step; i++) {
              if (!_validateStep(i)) return;
            }
          }
          setState(() {
            _activeStep = step;
            _formError = '';
          });
        },
        borderRadius: AppRadii.cardRadius,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: AppRadii.cardRadius,
            border: Border(
              bottom: BorderSide(
                color: isSelected ? AppColors.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isDone ? Icons.check_circle : icon,
                size: 18,
                color: isSelected
                    ? AppColors.primary
                    : (isDone
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? AppColors.primary
                      : (isDone
                          ? Theme.of(context).colorScheme.onSurface
                          : Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep0DeliveryDetails() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.info_outline, size: 18, color: AppColors.bank),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Step 1: Waybill & Tank Destination',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),

            // Note: Keep Supplier as the FIRST TextFormField to preserve test compatibility
            Text('Supplier name',
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextFormField(
              controller: _supplierController,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Enter the petroleum supplier name.'
                  : null,
              decoration: InputDecoration(
                hintText:
                    'Supplier company name (e.g., NNPC Retail, TotalEnergies)',
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
                border: OutlineInputBorder(borderRadius: AppRadii.cardRadius),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            _twoUp([
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Receiving tank',
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedTank.isEmpty ? null : _selectedTank,
                    validator: (value) => value == null || value.isEmpty
                        ? 'Configure and select a tank'
                        : null,
                    isExpanded: true,
                    items: state.tanks.map((t) {
                      return DropdownMenuItem(
                        value: t.code,
                        child: Text(
                            'Tank ${t.code} · ${t.product} (Cap: ${CurrencyFormatter.formatLitres(t.capacity)})'),
                      );
                    }).toList(),
                    onChanged: (v) {
                      setState(() {
                        _selectedTank = v ?? _selectedTank;
                        final dip = _selectedTankDip;
                        _dipBeforeController.text = (dip != null && dip > 0)
                            ? dip.toStringAsFixed(0)
                            : '';
                        _initialDipBefore = _dipBeforeController.text;
                      });
                    },
                    decoration: InputDecoration(
                      filled: true,
                      fillColor:
                          Theme.of(context).colorScheme.surfaceContainerLow,
                      border:
                          OutlineInputBorder(borderRadius: AppRadii.cardRadius),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Waybill number',
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _waybillNumberController,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter the tanker waybill number.'
                        : null,
                    decoration: InputDecoration(
                      hintText: 'Supplier waybill reference',
                      filled: true,
                      fillColor:
                          Theme.of(context).colorScheme.surfaceContainerLow,
                      border:
                          OutlineInputBorder(borderRadius: AppRadii.cardRadius),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                  ),
                ],
              ),
            ]),
            const SizedBox(height: AppSpacing.md),

            _twoUp([
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Litres on the waybill',
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _statedLitresController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                    ],
                    validator: (v) {
                      final val =
                          double.tryParse((v ?? '').trim().replaceAll(',', ''));
                      if (val == null || val <= 0) {
                        return 'Enter stated volume in litres from waybill.';
                      }
                      return null;
                    },
                    decoration: InputDecoration(
                      suffixText: 'L',
                      filled: true,
                      fillColor:
                          Theme.of(context).colorScheme.surfaceContainerLow,
                      border:
                          OutlineInputBorder(borderRadius: AppRadii.cardRadius),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Purchase Price per Litre (₦/L)',
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _pricePerLitreController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                    ],
                    validator: (v) {
                      final val =
                          double.tryParse((v ?? '').trim().replaceAll(',', ''));
                      if (val == null || val <= 0) {
                        return 'Enter a purchase price per litre greater than ₦0.';
                      }
                      return null;
                    },
                    decoration: InputDecoration(
                      prefixText: CurrencyFormatter.nairaSymbol,
                      filled: true,
                      fillColor:
                          Theme.of(context).colorScheme.surfaceContainerLow,
                      border:
                          OutlineInputBorder(borderRadius: AppRadii.cardRadius),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1MeasuredQuantities() {
    final tank = _tankObject;
    final pageDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.straighten,
                    size: 18, color: AppColors.primary),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Step 2: Physical Tank Dip Measurements',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: AppRadii.cardRadius,
                border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(Icons.storage_outlined,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Receiving: Tank $_selectedTank (${tank?.product ?? 'PMS'}) · Capacity: ${CurrencyFormatter.formatLitres(tank?.capacity ?? 0)} · Pre-discharge Book Dip: ${CurrencyFormatter.formatLitres(tank?.physicalDip ?? 0)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            _twoUp([
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tank dip before delivery (L)',
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _dipBeforeController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                    ],
                    validator: (v) {
                      final val =
                          double.tryParse((v ?? '').trim().replaceAll(',', ''));
                      if (val == null || val < 0) {
                        return 'Enter the measured dip before discharge.';
                      }
                      return null;
                    },
                    decoration: InputDecoration(
                      suffixText: 'L',
                      filled: true,
                      fillColor:
                          Theme.of(context).colorScheme.surfaceContainerLow,
                      border:
                          OutlineInputBorder(borderRadius: AppRadii.cardRadius),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tank dip after delivery (L)',
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _dipAfterController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                    ],
                    validator: (v) {
                      final val =
                          double.tryParse((v ?? '').trim().replaceAll(',', ''));
                      if (val == null) {
                        return 'Enter the measured dip after discharge.';
                      }
                      if (val <= _dipBefore) {
                        return 'Dip after must be greater than dip before.';
                      }
                      return null;
                    },
                    decoration: InputDecoration(
                      suffixText: 'L',
                      filled: true,
                      fillColor:
                          Theme.of(context).colorScheme.surfaceContainerLow,
                      border:
                          OutlineInputBorder(borderRadius: AppRadii.cardRadius),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ]),
            const SizedBox(height: AppSpacing.md),

            // Live Calculation Preview
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: AppRadii.cardRadius,
                border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Litres received',
                            style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                        const SizedBox(height: 2),
                        Text(
                          CurrencyFormatter.formatLitres(_receivedLitres),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('Difference from the waybill',
                            style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                        const SizedBox(height: 2),
                        Text(
                          '${_discrepancy >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres(_discrepancy.abs())}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _discrepancy < 0
                                ? (pageDark
                                    ? AppColors.darkBadInk
                                    : AppColors.bad)
                                : (_discrepancy > 0
                                    ? AppColors.warn
                                    : (pageDark
                                        ? AppColors.darkOkInk
                                        : AppColors.ok)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // Evidence Photo Picker
            EvidencePhotoPicker(
              title: 'Delivery note & dip chart photo',
              photoType: 'waybill',
              stationName: state.currentStationName,
              staffName: state.currentUser.displayName,
              bucketName: 'delivery-waybills',
              onPhotosChanged: (photos) {
                setState(() {
                  _waybillPhotos = photos;
                  if (photos.isNotEmpty) _photoRequiredError = false;
                });
              },
            ),
            if (_photoRequiredError) ...[
              const SizedBox(height: 6),
              Text(
                'Attach the waybill photo before proceeding.',
                style: TextStyle(
                    fontSize: 12,
                    color: pageDark ? AppColors.darkBadInk : AppColors.bad),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStep2ReviewAndStockImpact() {
    final tank = _tankObject;
    final cap = tank?.capacity ?? 0;
    final exceedsCapacity = cap > 0 && _dipAfter > cap;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (exceedsCapacity) ...[
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: AppColors.badSurface,
              borderRadius: AppRadii.cardRadius,
              border: Border.all(color: AppColors.bad),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning, color: AppColors.bad, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'WARNING: Dip Exceeds Tank Capacity!',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.bad),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Dip after (${CurrencyFormatter.formatLitres(_dipAfter)}) exceeds nominal tank capacity (${CurrencyFormatter.formatLitres(cap)}). Verify ullage and chart calibration immediately.',
                        style:
                            const TextStyle(fontSize: 12, color: AppColors.bad),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],

        // Audit Summary Card
        Card(
          elevation: 1,
          shape: RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text('Review this delivery',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface)),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    StatusChip(
                      label: _discrepancy < 0
                          ? 'Shortage'
                          : (_discrepancy > 0 ? 'Excess' : 'Matched'),
                      type: _discrepancy < 0
                          ? ChipType.bad
                          : (_discrepancy > 0 ? ChipType.warn : ChipType.ok),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildSummaryRow('Receiving Destination',
                    'Tank $_selectedTank · ${tank?.product ?? 'PMS'}'),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                _buildSummaryRow('Supplier & Waybill',
                    '${_supplierController.text.trim()} · ${_waybillNumberController.text.trim()}'),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                _buildSummaryRow('Waybill Quantity Stated',
                    CurrencyFormatter.formatLitres(_statedLitres)),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                _buildSummaryRow('Physical Dip (Before → After)',
                    '${CurrencyFormatter.formatLitres(_dipBefore)} → ${CurrencyFormatter.formatLitres(_dipAfter)}'),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                _buildSummaryRow('Actual Physical Volume Received',
                    CurrencyFormatter.formatLitres(_receivedLitres)),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Delivery difference',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface)),
                            const SizedBox(height: 4),
                            Text(
                              _discrepancy < 0
                                  ? 'Discharge shortage recorded against depot waybill'
                                  : (_discrepancy > 0
                                      ? 'Excess litres recorded'
                                      : 'Exact match with waybill'),
                              style: TextStyle(
                                fontSize: 12,
                                color: _discrepancy < 0
                                    ? AppColors.bad
                                    : (_discrepancy > 0
                                        ? AppColors.warn
                                        : AppColors.ok),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${_discrepancy >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres(_discrepancy.abs())}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: _discrepancy < 0
                              ? AppColors.bad
                              : (_discrepancy > 0
                                  ? AppColors.warn
                                  : AppColors.ok),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                _buildSummaryRow(
                  'Purchase Price per Litre',
                  CurrencyFormatter.formatNaira(_purchasePrice),
                ),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                _buildSummaryRow(
                  'Total Delivery Cost Valuation',
                  CurrencyFormatter.formatNaira(
                      _receivedLitres * _purchasePrice),
                ),
                Divider(color: Theme.of(context).colorScheme.outlineVariant),
                _buildSummaryRow(
                  'Waybill Evidence',
                  _waybillPhotos.isNotEmpty
                      ? 'Attached (${_waybillPhotos.length} photo${_waybillPhotos.length > 1 ? 's' : ''})'
                      : 'None attached',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Inventory Stock Impact Guidance
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: AppRadii.cardRadius,
            border:
                Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.inventory_2_outlined,
                  size: 18, color: AppColors.bank),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Confirming discharge will immediately update Tank $_selectedTank physical dip to ${CurrencyFormatter.formatLitres(_dipAfter)} and credit inventory with ${CurrencyFormatter.formatLitres(_receivedLitres)}. All transactions will be queued for offline-first sync.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBottomActionBar() {
    return Container(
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
            final isNarrow = constraints.maxWidth < 500;

            final barScheme = Theme.of(context).colorScheme;
            final onPrimary = barScheme.onPrimary;
            final primaryBtn = ElevatedButton.icon(
              icon: _activeStep == 2
                  ? (_isSubmitting
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: onPrimary),
                        )
                      : Icon(Icons.check_circle_outline,
                          color: onPrimary, size: 18))
                  : Icon(Icons.arrow_forward, color: onPrimary, size: 18),
              onPressed: _isSubmitting
                  ? null
                  : () {
                      if (_activeStep == 0) {
                        if (_validateStep(0)) {
                          setState(() => _activeStep = 1);
                        }
                      } else if (_activeStep == 1) {
                        if (_validateStep(1)) {
                          setState(() => _activeStep = 2);
                        }
                      } else {
                        _submit();
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape:
                    RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
              ),
              label: Text(
                _activeStep == 0
                    ? 'Proceed to Dip Measurements'
                    : (_activeStep == 1
                        ? 'Proceed to Review & Stock Impact'
                        : (_isSubmitting
                            ? 'Confirming Discharge...'
                            : 'Confirm Tanker Discharge')),
                style: TextStyle(fontWeight: FontWeight.bold, color: onPrimary),
              ),
            );

            final secondaryBtn = OutlinedButton(
              onPressed: () {
                if (_activeStep == 0) {
                  _handleBack();
                } else if (_activeStep == 1) {
                  setState(() => _activeStep = 0);
                } else {
                  setState(() => _activeStep = 1);
                }
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape:
                    RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
              ),
              child: Text(
                _activeStep == 0
                    ? 'Back to Dashboard'
                    : (_activeStep == 1
                        ? 'Back to Details'
                        : 'Back to Measurements'),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface),
              ),
            );

            if (isNarrow) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  primaryBtn,
                  const SizedBox(height: AppSpacing.xs),
                  secondaryBtn,
                ],
              );
            }

            return Row(
              children: [
                Expanded(flex: 2, child: primaryBtn),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: secondaryBtn),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500)),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeliveryHistoryCard() {
    final history = state.deliveries;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history, size: 18, color: scheme.primary),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Previous tanker deliveries (${history.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Recent waybills and measured receipts stored for this station.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (history.isEmpty)
              Text(
                'No previous fuel deliveries recorded yet.',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              )
            else
              for (var i = 0; i < history.length && i < 20; i++) ...[
                if (i > 0) const Divider(height: 16),
                Builder(builder: (_) {
                  final d = history[i];
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showDeliveryDetail(d),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${d.tankCode} · ${d.supplier} (${d.waybillNumber})',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Received ${CurrencyFormatter.formatLitres(d.receivedLitres)} of ${CurrencyFormatter.formatLitres(d.statedLitres)} stated · ${formatDateAndTime(d.deliveredAt)}',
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
                            label: d.discrepancy.abs() < 1
                                ? 'Exact'
                                : '${d.discrepancy >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres(d.discrepancy.abs())}',
                            type: d.discrepancy.abs() <= 100
                                ? ChipType.ok
                                : (d.discrepancy < -100
                                    ? ChipType.bad
                                    : ChipType.warn),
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

  void _showDeliveryDetail(dynamic d) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${d.tankCode} · ${d.supplier}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _deliveryDetailRow('Waybill', d.waybillNumber as String),
              _deliveryDetailRow(
                  'Delivered', formatDateAndTime(d.deliveredAt as DateTime)),
              _deliveryDetailRow('Dip before',
                  CurrencyFormatter.formatLitres(d.dipBeforeLitres as double)),
              _deliveryDetailRow('Dip after',
                  CurrencyFormatter.formatLitres(d.dipAfterLitres as double)),
              _deliveryDetailRow('Stated quantity',
                  CurrencyFormatter.formatLitres(d.statedLitres as double)),
              _deliveryDetailRow('Received quantity',
                  CurrencyFormatter.formatLitres(d.receivedLitres as double)),
              _deliveryDetailRow(
                'Discrepancy',
                (d.discrepancy as double).abs() < 1
                    ? 'Exact'
                    : '${d.discrepancy >= 0 ? '+' : '−'}${CurrencyFormatter.formatLitres((d.discrepancy as double).abs())}',
              ),
              _deliveryDetailRow('Cost per litre',
                  CurrencyFormatter.formatNaira(d.costPerLitre as double)),
              _deliveryDetailRow(
                'Total invoice cost',
                CurrencyFormatter.formatNaira(
                    (d.statedLitres as double) * (d.costPerLitre as double)),
              ),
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

  Widget _deliveryDetailRow(String label, String value) {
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
