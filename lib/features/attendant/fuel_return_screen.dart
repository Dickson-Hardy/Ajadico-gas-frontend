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
import '../../state/station_app_state.dart';
import '../../models/shift_adjustment.dart';
import '../../models/nozzle.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

enum NonSaleType { calibrationTest, generatorFuel, companyVehicle }

const Map<NonSaleType, String> _nonSaleLabels = {
  NonSaleType.calibrationTest: 'Pump test / fuel return',
  NonSaleType.generatorFuel: 'Station Generator Fuel (AGO Diesel)',
  NonSaleType.companyVehicle: 'Company Operational Vehicle',
};

class FuelReturnScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSuccess;

  const FuelReturnScreen({
    super.key,
    required this.onBack,
    required this.onSuccess,
  });

  @override
  State<FuelReturnScreen> createState() => _FuelReturnScreenState();
}

class _FuelReturnScreenState extends State<FuelReturnScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;
  bool _evidenceCommitted = false;
  final _evidenceOwner = OfflineSyncService.instance.captureOwner;
  NonSaleType _selectedType = NonSaleType.calibrationTest;
  int? _selectedNozzleNumber;
  final TextEditingController _litresController = TextEditingController();
  final TextEditingController _reasonController = TextEditingController();
  List<CompressedImageResult> _evidencePhotos = [];
  bool _evidenceAttached = false;
  bool _isSubmitting = false;
  bool _dirty = false;

  String? _litresError;
  String? _photoError;
  String? _reasonError;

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
          .discardDraftEvidence(_evidencePhotos, _evidenceOwner);
    }
    ShellBackGuard.unregister(this);
    _litresController.dispose();
    _reasonController.dispose();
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
          'This fuel return has entries that have not been recorded. Leaving now discards them.',
    );
    if (discard && mounted) widget.onBack();
  }

  void _selectType(NonSaleType type) {
    if (_selectedType == type) return;
    setState(() {
      _selectedType = type;
      _dirty = true;
      // Auto-select AGO nozzle if generator fuel selected and available
      if (type == NonSaleType.generatorFuel) {
        final agoNozzle = state.nozzles.cast<NozzleItem?>().firstWhere(
              (n) => n?.productName.toUpperCase() == 'AGO',
              orElse: () => null,
            );
        if (agoNozzle != null) {
          _selectedNozzleNumber = agoNozzle.nozzleNumber;
        }
      }
    });
  }

  bool _validate() {
    final litres =
        double.tryParse(_litresController.text.trim().replaceAll(',', '')) ??
            0.0;
    setState(() {
      _litresError = !litres.isFinite || litres <= 0
          ? 'Enter a valid volume greater than zero'
          : null;
      _photoError = !_evidenceAttached
          ? 'Attach evidence of the return or internal fuel use'
          : null;
      _reasonError = _reasonController.text.trim().isEmpty
          ? 'Enter the purpose and authorization reference; include the plate for vehicle fuel.'
          : null;
    });
    return _litresError == null && _photoError == null && _reasonError == null;
  }

  void _submit() {
    if (state.nozzles.isEmpty) return;
    if (!_validate()) return;

    final nozzle = state.nozzles.firstWhere(
      (n) => n.nozzleNumber == _selectedNozzleNumber,
      orElse: () => state.nozzles.first,
    );
    final litres =
        double.tryParse(_litresController.text.trim().replaceAll(',', '')) ??
            0.0;
    final friendlyType = _nonSaleLabels[_selectedType] ?? 'Non-sale return';

    setState(() => _isSubmitting = true);
    try {
      final photoUrls = _evidencePhotos
          .map((p) => p.remoteStorageUrl)
          .whereType<String>()
          .toList();

      state.recordShiftAdjustment(
        kind: switch (_selectedType) {
          NonSaleType.calibrationTest => ShiftAdjustmentKind.calibrationReturn,
          NonSaleType.generatorFuel => ShiftAdjustmentKind.generatorFuel,
          NonSaleType.companyVehicle => ShiftAdjustmentKind.companyVehicle,
        },
        nozzleNumber: nozzle.nozzleNumber,
        litres: litres,
        reason: _reasonController.text.trim().isEmpty
            ? '$friendlyType from ${nozzle.label}'
            : _reasonController.text.trim(),
        evidence: photoUrls,
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.ok,
          behavior: SnackBarBehavior.floating,
          content: Text(
            '${CurrencyFormatter.formatLitres(litres)} recorded locally; awaiting approval.',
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
          content: Text('Could not record the fuel return. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _buildPathCard({
    required NonSaleType type,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = _selectedType == type;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    return InkWell(
      onTap: () => _selectType(type),
      borderRadius: AppRadii.cardRadius,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: dark ? 0.2 : 0.08)
              : colors.surfaceContainerLow,
          borderRadius: AppRadii.cardRadius,
          border: Border.all(
            color: isSelected ? color : colors.outlineVariant,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Radio<NonSaleType>(
              value: type,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasNozzles = state.nozzles.isNotEmpty;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selectedNozzle = state.nozzles.cast<NozzleItem?>().firstWhere(
          (n) => n?.nozzleNumber == _selectedNozzleNumber,
          orElse: () => hasNozzles ? state.nozzles.first : null,
        );
    final isPmsForGenerator = _selectedType == NonSaleType.generatorFuel &&
        selectedNozzle != null &&
        selectedNozzle.productName.toUpperCase() != 'AGO';

    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Fuel returns and station use',
      guidance: const [
        'Choose the nozzle and explain why the fuel was used.',
        'Enter the litres and any supporting evidence.',
        'Only approved entries reduce the sales expected from your shift.'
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
            const Text('Fuel Return / Non-Sale',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
              '${state.currentUser.displayName} · Pump tests & company fuel use',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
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
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OperationalPageHeader(
                          eyebrow: 'YOUR SHIFT',
                          title: 'Record fuel returned or used',
                          description:
                              'Record fuel used for pump tests or station work. A return to the tank and internal use affect stock differently.'),
                      if (!hasNozzles)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.xl),
                            child: Center(
                              child: Column(
                                children: [
                                  Icon(Icons.local_gas_station_outlined,
                                      size: 48, color: colors.onSurfaceVariant),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    'No active pumps assigned to this shift',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: colors.onSurface),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Please contact your station manager or setup pumps in Admin settings.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        color: colors.onSurfaceVariant,
                                        fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else ...[
                        // Path selection options (TASK-008)
                        Text(
                          'Select Non-Sale Category',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: colors.onSurface,
                          ),
                        ),
                        RadioGroup<NonSaleType>(
                          groupValue: _selectedType,
                          onChanged: (v) {
                            if (v != null) _selectType(v);
                          },
                          child: Column(
                            children: [
                              _buildPathCard(
                                type: NonSaleType.calibrationTest,
                                title: 'Pump test / fuel return',
                                subtitle:
                                    'Fuel pumped into check measure can and returned to underground tank.',
                                icon: Icons.replay_circle_filled_outlined,
                                color: AppColors.ok,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              _buildPathCard(
                                type: NonSaleType.generatorFuel,
                                title: 'Station Generator Fuel (AGO Diesel)',
                                subtitle:
                                    'Diesel dispensed into station backup generator tank for site electricity.',
                                icon: Icons.power_outlined,
                                color: AppColors.bank,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              _buildPathCard(
                                type: NonSaleType.companyVehicle,
                                title: 'Company Operational Vehicle',
                                subtitle:
                                    'Fuel dispensed for station patrol, company tow or administrative vehicle.',
                                icon: Icons.directions_car_outlined,
                                color: AppColors.primary,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: AppSpacing.md),

                        // Visible Accounting Effects Box
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            borderRadius: AppRadii.cardRadius,
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.account_balance_outlined,
                                  size: 18, color: colors.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Accounting Effect',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      switch (_selectedType) {
                                        NonSaleType.calibrationTest =>
                                          'Meter reading advances, but fuel returns to tank. Approved entries subtract from your expected sales so your shift balances accurately.',
                                        NonSaleType.generatorFuel =>
                                          'Internal station consumption. Excluded from attendant sales reconciliation upon manager approval and booked as branch operating expense.',
                                        NonSaleType.companyVehicle =>
                                          'Internal vehicle expense. Excluded from attendant cash collection upon manager approval; vehicle plate required.',
                                      },
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.onSurfaceVariant,
                                        height: 1.3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // AGO Guidance Warning when PMS selected for generator
                        if (isPmsForGenerator) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: colors.brightness == Brightness.dark
                                  ? AppColors.darkWarnSurface
                                  : AppColors.warnSurface,
                              borderRadius: AppRadii.cardRadius,
                              border: Border.all(
                                  color: colors.brightness == Brightness.dark
                                      ? AppColors.darkWarnInk
                                      : AppColors.warn.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.warning_amber_rounded,
                                    size: 18,
                                    color: colors.brightness == Brightness.dark
                                        ? AppColors.darkWarnInk
                                        : AppColors.warnInk),
                                const SizedBox(width: AppSpacing.xs),
                                Expanded(
                                  child: Text(
                                    'AGO Guidance: Station generators run on Diesel (AGO). You have selected a PMS pump. Please ensure this is intended.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          colors.brightness == Brightness.dark
                                              ? AppColors.darkWarnInk
                                              : AppColors.warnInk,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: AppSpacing.md),

                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Pump Used *',
                                    style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: colors.onSurface)),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<int>(
                                  initialValue: _selectedNozzleNumber,
                                  isExpanded: true,
                                  items: state.nozzles.map((n) {
                                    return DropdownMenuItem<int>(
                                      value: n.nozzleNumber,
                                      child: Text(
                                        '${n.label} · ${n.productName} (Tank ${n.tankCode})',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() {
                                        _selectedNozzleNumber = v;
                                        _dirty = true;
                                      });
                                    }
                                  },
                                ),
                                const SizedBox(height: AppSpacing.md),
                                Text('Litres Dispensed *',
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: colors.onSurface,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: _litresController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9.,]'))
                                  ],
                                  decoration: InputDecoration(
                                    hintText: 'e.g. 20.0',
                                    suffixText: 'L',
                                    errorText: _litresError,
                                    errorMaxLines: 2,
                                  ),
                                  onChanged: (_) => setState(() {
                                    _litresError = null;
                                    _dirty = true;
                                  }),
                                ),
                                const SizedBox(height: AppSpacing.md),
                                Text(
                                  _selectedType == NonSaleType.companyVehicle
                                      ? 'Vehicle Plate & Authorization Reason *'
                                      : 'Authorized Purpose & Reference *',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: colors.onSurface),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: _reasonController,
                                  decoration: InputDecoration(
                                    errorText: _reasonError,
                                    errorMaxLines: 3,
                                    hintText: _selectedType ==
                                            NonSaleType.companyVehicle
                                        ? 'e.g. Plate KJA-482-XA · Station Patrol Ref #04'
                                        : (_selectedType ==
                                                NonSaleType.generatorFuel
                                            ? 'e.g. Generator refuel 50L · Power outage log #12'
                                            : 'e.g. 20L check measure can calibration before shift start'),
                                  ),
                                  maxLines: 2,
                                  onChanged: (_) =>
                                      setState(() => _dirty = true),
                                ),
                                const SizedBox(height: AppSpacing.md),
                                EvidencePhotoPicker(
                                  title: _selectedType ==
                                          NonSaleType.calibrationTest
                                      ? 'Pour-back evidence photo'
                                      : (_selectedType ==
                                              NonSaleType.generatorFuel
                                          ? 'Generator tank level / receipt photo'
                                          : 'Vehicle odometer / fuel tank photo'),
                                  photoType: 'calibration',
                                  stationName: state.currentStationName,
                                  staffName: state.currentUser.displayName,
                                  bucketName: 'calibration-evidence',
                                  maxPhotos: 1,
                                  onPhotosChanged: (photos) {
                                    setState(() {
                                      _evidencePhotos = photos;
                                      _evidenceAttached = photos.isNotEmpty;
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
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color:
                                            colors.brightness == Brightness.dark
                                                ? AppColors.darkBadInk
                                                : AppColors.bad),
                                  ),
                                ],
                                if (_evidenceAttached &&
                                    _photoError == null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Evidence photo requirement satisfied.',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            colors.brightness == Brightness.dark
                                                ? AppColors.darkOkInk
                                                : AppColors.ok),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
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
            if (!_isSubmitting && (!hasNozzles || !_evidenceAttached))
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 4),
                child: Text(
                  !hasNozzles
                      ? 'No pumps are configured for this shift. Ask your manager to assign pumps.'
                      : 'Attach the pour-back / evidence photo to enable submission.',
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
                        : const Icon(Icons.check_circle_outline, size: 18),
                    onPressed:
                        (_isSubmitting || !hasNozzles || !_evidenceAttached)
                            ? null
                            : _submit,
                    label: Text(_isSubmitting
                        ? 'Saving entry...'
                        : 'Submit for approval'),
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
