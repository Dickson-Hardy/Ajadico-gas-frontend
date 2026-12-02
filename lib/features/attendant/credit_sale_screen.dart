import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/offline/offline_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/services/camera_compression_service.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/evidence_photo_picker.dart';
import '../../core/widgets/forecourt_sync_bar.dart';
import '../../models/credit_customer.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/widgets/step_card.dart';
import '../../core/theme/app_spacing.dart';

class CreditSaleScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSuccess;

  CreditSaleScreen({
    super.key,
    required this.onBack,
    VoidCallback? onSuccess,
    VoidCallback? onSubmitSuccess,
  }) : onSuccess = onSuccess ?? onSubmitSuccess ?? onBack;

  // Constructor alias for backward compatibility
  const CreditSaleScreen.compat({
    super.key,
    required this.onBack,
    required this.onSuccess,
  });

  @override
  State<CreditSaleScreen> createState() => _CreditSaleScreenState();
}

class _CreditSaleScreenState extends State<CreditSaleScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;
  bool _evidenceCommitted = false;
  final _evidenceOwner = OfflineSyncService.instance.captureOwner;

  CreditCustomer? _selectedCustomer;

  /// The director sets this per customer; unknown customers default to needing a slip.
  bool get _slipRequired => _selectedCustomer?.requiresRequisitionSlip ?? true;
  bool get _slipReady => !_slipRequired || _requisitionUploaded;
  int? _selectedNozzleNumber;
  final TextEditingController _litresController = TextEditingController();
  final TextEditingController _vehicleController = TextEditingController();
  final TextEditingController _driverController = TextEditingController();

  List<CompressedImageResult> _requisitionPhotos = [];
  bool _requisitionUploaded = false;
  bool _isSubmitting = false;
  bool _dirty = false;

  String? _customerError;
  String? _litresError;
  String? _vehicleError;
  String? _photoError;

  double get _currentPrice {
    if (state.nozzles.isEmpty) return state.pmsPrice;
    for (final n in state.nozzles) {
      if (n.nozzleNumber == _selectedNozzleNumber) return n.pricePerLitre;
    }
    return state.nozzles.first.pricePerLitre;
  }

  double get _litres =>
      double.tryParse(_litresController.text.replaceAll(',', '').trim()) ?? 0.0;
  double get _totalAmount => _litres * _currentPrice;

  String get _selectedNozzleLabel {
    for (final n in state.nozzles) {
      if (n.nozzleNumber == _selectedNozzleNumber) {
        return '${n.label} · ${n.productName} (Tank ${n.tankCode})';
      }
    }
    return '—';
  }

  @override
  bool get hasUnsavedWork => _dirty;

  @override
  void initState() {
    super.initState();
    if (state.nozzles.isNotEmpty) {
      _selectedNozzleNumber = state.nozzles.first.nozzleNumber;
    }
    ShellBackGuard.register(this);
  }

  @override
  void dispose() {
    if (!_evidenceCommitted) {
      CameraCompressionService.instance
          .discardDraftEvidence(_requisitionPhotos, _evidenceOwner);
    }
    ShellBackGuard.unregister(this);
    _litresController.dispose();
    _vehicleController.dispose();
    _driverController.dispose();
    super.dispose();
  }

  Future<void> _handleBack() async {
    if (!hasUnsavedWork) {
      widget.onBack();
      return;
    }
    final discard = await confirmDiscardChanges(
      context,
      title: 'Discard unsaved changes?',
      message:
          'This credit sale has entries that have not been recorded. Leaving now discards them.',
    );
    if (discard && mounted) widget.onBack();
  }

  bool _validate() {
    setState(() {
      _customerError = _selectedCustomer == null
          ? 'Choose the credit customer'
          : null;
      _litresError =
          _litres <= 0 ? 'Enter the litres sold' : null;
      _vehicleError = _vehicleController.text.trim().isEmpty
          ? 'Enter the vehicle plate number'
          : null;
      _photoError = !_slipReady
          ? 'This customer needs a photo of the signed requisition slip'
          : null;
    });
    return _customerError == null &&
        _litresError == null &&
        _vehicleError == null &&
        _photoError == null;
  }

  void _showConfirmation() {
    final customer = _selectedCustomer!;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record credit sale?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This debits ${customer.name}\'s ledger and counts toward your shift remittance upon manager verification.',
              style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.sm),
            _buildSummaryLine('Customer', customer.name),
            _buildSummaryLine('Pump', _selectedNozzleLabel),
            _buildSummaryLine(
                'Litres', CurrencyFormatter.formatLitres(_litres)),
            _buildSummaryLine(
                'Price', '${CurrencyFormatter.formatNaira(_currentPrice)}/L'),
            _buildSummaryLine('Vehicle', _vehicleController.text.trim()),
            if (_driverController.text.trim().isNotEmpty)
              _buildSummaryLine('Driver', _driverController.text.trim()),
            const Divider(height: 18),
            _buildSummaryLine(
                'Amount', CurrencyFormatter.formatNaira(_totalAmount),
                isTotal: true),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _recordCreditSale();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
            ),
            child: const Text('Save credit sale'),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryLine(String label, String value, {bool isTotal = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: isTotal ? 15 : 13,
                    fontWeight: isTotal ? FontWeight.bold : FontWeight.w500)),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(value,
              style: TextStyle(
                  fontSize: isTotal ? 16 : 13,
                  fontWeight: FontWeight.bold,
                  color: isTotal ? AppColors.primary : null)),
        ],
      ),
    );
  }

  Future<void> _recordCreditSale() async {
    setState(() => _isSubmitting = true);
    try {
      final nozzle = state.nozzles.firstWhere(
        (n) => n.nozzleNumber == _selectedNozzleNumber,
        orElse: () => state.nozzles.first,
      );

      final photoUrls = _requisitionPhotos
          .map((p) => p.remoteStorageUrl ?? p.fileName)
          .toList();

      state.recordCreditSale(
        customerId: _selectedCustomer!.id,
        nozzleNumber: nozzle.nozzleNumber,
        litres: _litres,
        vehiclePlate: _vehicleController.text.trim(),
        driverName: _driverController.text.trim().isEmpty
            ? 'Driver'
            : _driverController.text.trim(),
        evidencePhotos: photoUrls,
      );

      _dirty = false;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.ok,
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Credit sale for ${_selectedCustomer!.name} (${CurrencyFormatter.formatNaira(_totalAmount)}) saved locally; queued for manager review.',
          ),
        ),
      );

      _evidenceCommitted = true;
      widget.onSuccess();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: Text('Could not record credit sale. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasNozzles = state.nozzles.isNotEmpty;
    final customers = state.creditCustomers;

    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Credit sale',
      guidance: const [
        'Choose the customer and the pump used.',
        'Enter the litres and vehicle details.',
        'Check the amount and add the slip photo if this customer needs one.'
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
            const Text('Credit sale',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
              '${state.currentUser.displayName} · Approved credit customers',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          ForecourtSyncBar(
              stationName: '${state.currentStationName} · Forecourt'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OperationalPageHeader(
                          eyebrow: 'YOUR SHIFT',
                          title: 'Record a credit sale',
                          description:
                              'Record fuel given on credit to an approved customer. Do not add it to your cash, POS or transfers.'),

                      // Step 1: Customer Selection
                      StepCard(
                        stepNumber: 1,
                        title: 'Credit customer',
                        subtitle:
                            'Only customers approved by a director can buy on credit.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (customers.isEmpty)
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.sm),
                                decoration: BoxDecoration(
                                  color: colors.brightness == Brightness.dark
                                      ? AppColors.darkWarnSurface
                                      : AppColors.warnSurface,
                                  borderRadius: AppRadii.controlRadius,
                                ),
                                child: Text(
                                  'No credit customers found. Connect to the internet, or ask your manager.',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color:
                                          colors.brightness == Brightness.dark
                                              ? AppColors.darkWarnInk
                                              : AppColors.warnInk),
                                ),
                              )
                            else
                              DropdownButtonFormField<CreditCustomer>(
                                isExpanded: true,
                                initialValue: _selectedCustomer,
                                decoration: InputDecoration(
                                  labelText: 'Customer *',
                                  errorText: _customerError,
                                  border: const OutlineInputBorder(),
                                ),
                                items: customers.map((c) {
                                  return DropdownMenuItem(
                                    value: c,
                                    child: Text(
                                      '${c.name} (Outstanding: ${CurrencyFormatter.formatNaira(c.outstanding)})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  setState(() {
                                    _selectedCustomer = val;
                                    _customerError = null;
                                    _dirty = true;
                                  });
                                },
                              ),
                          ],
                        ),
                      ),

                      // Step 2: Pump & Quantity
                      StepCard(
                        stepNumber: 2,
                        title: 'Pump and litres',
                        subtitle:
                            'Choose the pump and enter the litres sold.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DropdownButtonFormField<int>(
                              isExpanded: true,
                              initialValue: _selectedNozzleNumber,
                              decoration: const InputDecoration(
                                labelText: 'Pump *',
                                border: OutlineInputBorder(),
                              ),
                              items: state.nozzles.map((n) {
                                return DropdownMenuItem(
                                  value: n.nozzleNumber,
                                  child: Text(
                                    '${n.label} · ${n.productName} (Tank ${n.tankCode}) · ${CurrencyFormatter.formatNaira(n.pricePerLitre)}/L',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) {
                                setState(() {
                                  _selectedNozzleNumber = val;
                                  _dirty = true;
                                });
                              },
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextField(
                              controller: _litresController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.,]')),
                              ],
                              decoration: InputDecoration(
                                labelText: 'Litres sold *',
                                hintText: 'e.g. 50.0',
                                suffixText: 'L',
                                errorText: _litresError,
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setState(() {
                                _litresError = null;
                                _dirty = true;
                              }),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Container(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerLow,
                                borderRadius: AppRadii.controlRadius,
                                border:
                                    Border.all(color: colors.outlineVariant),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Credit sale amount',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Text(
                                    CurrencyFormatter.formatNaira(_totalAmount),
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Step 3: Vehicle, Driver & Requisition Proof
                      StepCard(
                        stepNumber: 3,
                        title: _slipRequired
                            ? 'Vehicle and requisition slip'
                            : 'Vehicle details',
                        subtitle: _slipRequired
                            ? 'Enter the plate number and take a photo of the signed requisition slip.'
                            : 'Enter the plate number. The director does not require a requisition slip for this customer.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _vehicleController,
                              decoration: InputDecoration(
                                labelText:
                                    'Vehicle plate number *',
                                hintText: 'e.g. LAG-923-AA',
                                errorText: _vehicleError,
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setState(() {
                                _vehicleError = null;
                                _dirty = true;
                              }),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextField(
                              controller: _driverController,
                              decoration: const InputDecoration(
                                labelText: 'Driver name (optional)',
                                hintText: 'e.g. John Okon',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (_) => setState(() => _dirty = true),
                            ),
                            const SizedBox(height: 14),
                            EvidencePhotoPicker(
                              title: _slipRequired
                                  ? 'Signed requisition slip *'
                                  : 'Requisition slip (optional)',
                              subtitle: _slipRequired
                                  ? 'The director requires a photo of the signed slip for this customer.'
                                  : 'Add a photo if the customer gave you a slip.',
                              photoType: 'credit',
                              stationName: state.currentStationName,
                              staffName: state.currentUser.displayName,
                              bucketName: 'credit-requisitions',
                              maxPhotos: 1,
                              onPhotosChanged: (photos) {
                                setState(() {
                                  _requisitionPhotos = photos;
                                  _requisitionUploaded = photos.isNotEmpty;
                                  _photoError = null;
                                  _dirty = true;
                                });
                              },
                            ),
                            if (_photoError != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                _photoError!,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.brightness == Brightness.dark
                                        ? AppColors.darkBadInk
                                        : AppColors.bad),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: AppSpacing.md),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_isSubmitting && (!hasNozzles || !_slipReady))
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 4),
                child: Text(
                  !hasNozzles
                      ? 'No pumps are configured for this shift. Ask your manager to assign pumps.'
                      : 'Add the photo of the signed requisition slip to continue.',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
              ),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    icon: _isSubmitting
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: colors.onPrimary),
                          )
                        : const Icon(Icons.check),
                    onPressed:
                        (_isSubmitting || !hasNozzles || !_slipReady)
                            ? null
                            : () {
                                if (_validate()) _showConfirmation();
                              },
                    label: Text(
                      _isSubmitting
                          ? 'Saving credit sale...'
                          : 'Save credit sale',
                    ),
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
          ],
        ),
      ),
    );
  }
}
