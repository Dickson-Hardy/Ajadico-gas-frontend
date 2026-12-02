import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/offline/offline_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/camera_compression_service.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/evidence_photo_picker.dart';
import '../../core/widgets/forecourt_sync_bar.dart';
import '../../core/widgets/status_chip.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

class RemittanceScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSubmitSuccess;

  const RemittanceScreen({
    super.key,
    required this.onBack,
    required this.onSubmitSuccess,
  });

  @override
  State<RemittanceScreen> createState() => _RemittanceScreenState();
}

class _RemittanceScreenState extends State<RemittanceScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;
  bool _evidenceCommitted = false;
  final _evidenceOwner = OfflineSyncService.instance.captureOwner;

  final TextEditingController _finalCashController = TextEditingController();
  final TextEditingController _posCardController = TextEditingController();
  final TextEditingController _posTransferController = TextEditingController();
  final TextEditingController _bankTransferController = TextEditingController();

  double get _creditSales => state.totalAttendantCreditSales();
  List<CompressedImageResult> _evidencePhotos = [];
  bool _isSubmitting = false;
  bool _dirty = false;
  String? _declarationError;
  String? _evidenceError;

  double get _acknowledgedDrops => state.totalAttendantAcknowledgedDrops();
  double get _finalCash =>
      double.tryParse(_finalCashController.text.replaceAll(',', '')) ?? 0.0;
  double get _totalCash => _acknowledgedDrops + _finalCash;

  double get _grossSales => state.currentForecourtSalesValue;
  double get _approvedExclusions =>
      state.currentShiftAdjustments.approvedFuelValue;
  double get _approvedExpenses =>
      state.currentShiftAdjustments.approvedExpenses;

  double get _expectedSalesValue {
    return _grossSales - _approvedExclusions;
  }

  double get _posCard =>
      double.tryParse(_posCardController.text.replaceAll(',', '')) ?? 0.0;
  double get _posTransfer =>
      double.tryParse(_posTransferController.text.replaceAll(',', '')) ?? 0.0;
  double get _bankTransfer =>
      double.tryParse(_bankTransferController.text.replaceAll(',', '')) ?? 0.0;

  double get _electronicPayments => _posCard + _posTransfer + _bankTransfer;
  double get _totalAccountedValue =>
      _totalCash + _electronicPayments + _creditSales + _approvedExpenses;

  double get _moneyDeclared => _totalCash + _electronicPayments;
  double get _variance => _totalAccountedValue - _expectedSalesValue;

  /// Balanced within ₦1 tolerance so rounding residue does not read as a shortfall.
  double get _varianceAbs => _variance.abs();
  bool get _varianceBalanced => _varianceAbs < 1.0;

  /// Advance blockers surfaced before the attendant fills the whole form.
  String? get _gateMessage {
    if (state.currentShiftAdjustments.hasPending) {
      return 'Some expenses or pump test entries still need the cashier or manager to approve them before you close your shift.';
    }
    if (!state.closingReadingsSubmitted ||
        state.totalAttendantPendingDrops() > 0) {
      return 'Save your closing readings and wait for the cashier to confirm your cash drops before you close your shift.';
    }
    return null;
  }

  /// Non-cash channels must be backed by photographed merchant slips (§4.3).
  bool get _needsEvidence =>
      _posCard > 0 || _posTransfer > 0 || _bankTransfer > 0;
  bool get _evidenceAttached => _evidencePhotos.isNotEmpty;

  @override
  bool get hasUnsavedWork => _dirty && !state.remittanceSubmitted;

  @override
  void initState() {
    super.initState();
    // Auto-prefill non-cash values from in-shift logged transactions if available
    final cardLogged = state.totalAttendantPosCard();
    if (cardLogged > 0) _posCardController.text = cardLogged.toStringAsFixed(0);

    final transferLogged = state.totalAttendantPosTransfer();
    if (transferLogged > 0) {
      _posTransferController.text = transferLogged.toStringAsFixed(0);
    }

    final bankLogged = state.totalAttendantBankTransfer();
    if (bankLogged > 0) {
      _bankTransferController.text = bankLogged.toStringAsFixed(0);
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
    _finalCashController.dispose();
    _posCardController.dispose();
    _posTransferController.dispose();
    _bankTransferController.dispose();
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
          'This declaration has entries that have not been submitted. Leaving now discards them.',
      minimumButtonHeight: 44,
    );
    if (discard && mounted) widget.onBack();
  }

  void _submit() {
    final gate = _gateMessage;
    if (gate != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.warn, content: Text(gate)));
      return;
    }
    setState(() {
      _declarationError = (_moneyDeclared <= 0 && _creditSales <= 0)
          ? 'Please declare your sales cash and non-cash collections.'
          : null;
      _evidenceError = _needsEvidence && !_evidenceAttached
          ? 'Attach at least one photo of the merchant slip or transfer receipt before submitting.'
          : null;
    });
    if (_declarationError != null || _evidenceError != null) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final photoUrls =
          _evidencePhotos.map((p) => p.remoteStorageUrl ?? p.fileName).toList();

      state.submitRemittance(
        cash: _totalCash,
        posCard: _posCard,
        posTransfer: _posTransfer,
        bankTransfer: _bankTransfer,
        credit: _creditSales,
        evidencePhotos: photoUrls,
        finalCashHandover: _finalCash,
      );
      state.markRemittanceSubmitted();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.ok,
          behavior: SnackBarBehavior.floating,
          content: Text(
              'Shift account saved on this device. It goes to the cashier when the tablet is online.'),
        ),
      );

      _evidenceCommitted = true;
      widget.onSubmitSuccess();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.bad,
          behavior: SnackBarBehavior.floating,
          content: Text('Could not send your shift account. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _buildReceiptRow(String label, String value,
      {bool isBold = false,
      bool isMuted = false,
      Color? valueColor,
      String? prefix}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                if (prefix != null) ...[
                  Text(
                    prefix,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isBold ? 14 : 13,
                      fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
                      color:
                          isMuted ? colors.onSurfaceVariant : colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            value,
            style: TextStyle(
              fontSize: isBold ? 14 : 13,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: valueColor ??
                  (isMuted ? colors.onSurfaceVariant : colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Shift handover',
      guidance: const [
        'Check your closing readings and any pending approvals.',
        'Enter cash, card payments, transfers and credit in their separate sections.',
        'Review the difference and evidence before handing over your shift.'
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
            const Text('Shift handover',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
              '${state.currentUser.displayName} · ${DateFormat('EEE dd MMM · h:mm a').format(DateTime.now())}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Live Forecourt Status Bar
          ForecourtSyncBar(
              stationName: '${state.currentStationName} · Forecourt'),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OperationalPageHeader(
                          eyebrow: 'YOUR SHIFT',
                          title: 'Complete your shift handover',
                          description:
                              'Record the payments collected during your shift. Check each payment type and the final difference before submitting.'),

                      // Advance-blocker banner (visible before filling the form)
                      if (_gateMessage != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: colors.brightness == Brightness.dark
                                ? AppColors.darkWarnSurface
                                : AppColors.warnSurface,
                            borderRadius: AppRadii.cardRadius,
                            border: Border.all(
                              color: colors.brightness == Brightness.dark
                                  ? AppColors.darkWarnInk
                                  : AppColors.warnInk.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.lock_clock_outlined,
                                  size: 18,
                                  color: colors.brightness == Brightness.dark
                                      ? AppColors.darkWarnInk
                                      : AppColors.warnInk),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Text(
                                  _gateMessage!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.brightness == Brightness.dark
                                        ? AppColors.darkWarnInk
                                        : AppColors.warnInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // RECEIPT-STYLE RECONCILIATION REVIEW (REQ-004, TASK-007)
                      Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        const Icon(Icons.receipt_long_outlined,
                                            size: 20),
                                        const SizedBox(width: AppSpacing.xs),
                                        Flexible(
                                          child: Text(
                                            'Check your totals',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color: colors.onSurface,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  StatusChip(
                                    label: _varianceBalanced
                                        ? 'Balanced'
                                        : (_variance < 0
                                            ? 'Shortage'
                                            : 'Excess'),
                                    type: _varianceBalanced
                                        ? ChipType.ok
                                        : (_variance < 0
                                            ? ChipType.bad
                                            : ChipType.warn),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              const Divider(height: 1),
                              const SizedBox(height: 10),

                              // 1. Gross sales
                              _buildReceiptRow(
                                '1. Gross metered sales',
                                CurrencyFormatter.formatNaira(_grossSales),
                              ),

                              // 2. Approved exclusions
                              _buildReceiptRow(
                                '2. Approved non-sale fuel (exclusions)',
                                '- ${CurrencyFormatter.formatNaira(_approvedExclusions)}',
                                isMuted: true,
                              ),

                              // Expected collectible sales subtotal
                              Container(
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerHighest,
                                  borderRadius: AppRadii.badgeRadius,
                                ),
                                child: _buildReceiptRow(
                                  '= Expected Collectible Sales',
                                  CurrencyFormatter.formatNaira(
                                      _expectedSalesValue),
                                  isBold: true,
                                ),
                              ),
                              const SizedBox(height: 6),

                              // 3. Prior cash drops
                              _buildReceiptRow(
                                '3. Prior cash drops (acknowledged)',
                                CurrencyFormatter.formatNaira(
                                    _acknowledgedDrops),
                              ),

                              // 4. Final cash handover
                              _buildReceiptRow(
                                '4. Final cash handover (this submission)',
                                CurrencyFormatter.formatNaira(_finalCash),
                                valueColor: AppColors.primary,
                                isBold: true,
                              ),

                              // 5. Electronic payments
                              _buildReceiptRow(
                                '5. Electronic payments (POS & transfers)',
                                CurrencyFormatter.formatNaira(
                                    _electronicPayments),
                              ),

                              // 6. Credit sales & approved expenses
                              _buildReceiptRow(
                                '6. Credit sales on signed requisitions',
                                CurrencyFormatter.formatNaira(_creditSales),
                              ),
                              _buildReceiptRow(
                                '   Approved pump expenses',
                                CurrencyFormatter.formatNaira(
                                    _approvedExpenses),
                                isMuted: true,
                              ),

                              const SizedBox(height: 6),
                              Divider(color: colors.outlineVariant),
                              const SizedBox(height: 4),

                              // 7. Total Accounted Value
                              _buildReceiptRow(
                                '7. Total Accounted Value',
                                CurrencyFormatter.formatNaira(
                                    _totalAccountedValue),
                                isBold: true,
                              ),

                              // 8. Variance
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final labelColumn = Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '8. Handover Variance',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                            color: colors.onSurface,
                                          ),
                                        ),
                                        Text(
                                          _variance < 0 && !_varianceBalanced
                                              ? 'A shortage needs review before any pay deduction'
                                              : (_varianceBalanced
                                                  ? 'Shift collections balanced'
                                                  : 'Excess recorded for review'),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: _variance < 0 &&
                                                    !_varianceBalanced
                                                ? (colors.brightness ==
                                                        Brightness.dark
                                                    ? AppColors.darkBadInk
                                                    : AppColors.bad)
                                                : (_varianceBalanced
                                                    ? (colors.brightness ==
                                                            Brightness.dark
                                                        ? AppColors.darkOkInk
                                                        : AppColors.ok)
                                                    : (colors.brightness ==
                                                            Brightness.dark
                                                        ? AppColors.darkWarnInk
                                                        : AppColors.warnInk)),
                                          ),
                                        ),
                                      ],
                                    );
                                    final varianceValue = Text(
                                      CurrencyFormatter.formatVariance(
                                          _variance),
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        color:
                                            _variance < 0 && !_varianceBalanced
                                                ? (colors.brightness ==
                                                        Brightness.dark
                                                    ? AppColors.darkBadInk
                                                    : AppColors.bad)
                                                : (_varianceBalanced
                                                    ? colors.onSurface
                                                    : (colors.brightness ==
                                                            Brightness.dark
                                                        ? AppColors.darkOkInk
                                                        : AppColors.ok)),
                                      ),
                                    );
                                    if (constraints.maxWidth < 300) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          labelColumn,
                                          const SizedBox(height: AppSpacing.xs),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: varianceValue,
                                          ),
                                        ],
                                      );
                                    }
                                    return Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(child: labelColumn),
                                        const SizedBox(width: AppSpacing.xs),
                                        Flexible(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerRight,
                                            child: varianceValue,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),

                              const Divider(height: 1),
                              const SizedBox(height: AppSpacing.xs),

                              // 9. Evidence completeness
                              Row(
                                children: [
                                  Icon(
                                    _needsEvidence
                                        ? (_evidenceAttached
                                            ? Icons.check_circle_outline
                                            : Icons.warning_amber_rounded)
                                        : Icons.info_outline,
                                    size: 16,
                                    color: _needsEvidence
                                        ? (_evidenceAttached
                                            ? (colors.brightness ==
                                                    Brightness.dark
                                                ? AppColors.darkOkInk
                                                : AppColors.ok)
                                            : (colors.brightness ==
                                                    Brightness.dark
                                                ? AppColors.darkWarnInk
                                                : AppColors.warnInk))
                                        : colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '9. Evidence: ${_needsEvidence ? (_evidenceAttached ? "Complete (${_evidencePhotos.length} photo(s) attached)" : "Merchant slip photos required") : "No merchant slip required"}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: _needsEvidence
                                            ? (_evidenceAttached
                                                ? (colors.brightness ==
                                                        Brightness.dark
                                                    ? AppColors.darkOkInk
                                                    : AppColors.ok)
                                                : (colors.brightness ==
                                                        Brightness.dark
                                                    ? AppColors.darkWarnInk
                                                    : AppColors.warnInk))
                                            : colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: AppSpacing.md),

                      // Payment Entry Inputs Card
                      Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Shift entries',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: colors.onSurface),
                              ),
                              if (_declarationError != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  _declarationError!,
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          colors.brightness == Brightness.dark
                                              ? AppColors.darkBadInk
                                              : AppColors.bad),
                                ),
                              ],
                              const SizedBox(height: 14),

                              // 1. Physical Sales Cash Section
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerLow,
                                  borderRadius: AppRadii.dialogRadius,
                                  border: Border.all(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.payments_outlined,
                                            size: 20, color: AppColors.primary),
                                        const SizedBox(width: AppSpacing.xs),
                                        Expanded(
                                          child: Text('Physical Cash Handover',
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.bold,
                                                  color: colors.onSurface)),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Type only the remaining cash in your pouch. Prior acknowledged cash drops (${CurrencyFormatter.formatNaira(_acknowledgedDrops)}) are added automatically.',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: colors.onSurfaceVariant),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    _buildInputField(
                                      'Final Handover Cash (₦) *',
                                      _finalCashController,
                                      hint: '0',
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: AppSpacing.md),

                              // 2. Electronic Payment Channels
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerLow,
                                  borderRadius: AppRadii.dialogRadius,
                                  border: Border.all(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.point_of_sale_outlined,
                                            size: 20, color: AppColors.pos),
                                        const SizedBox(width: AppSpacing.xs),
                                        Expanded(
                                          child: Text(
                                              'Electronic Payment Channels',
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.bold,
                                                  color: colors.onSurface)),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Enter total successful non-cash collections. Physical receipts must be photographed below.',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: colors.onSurfaceVariant),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    _buildInputField(
                                      'POS Card Terminal Payments (₦)',
                                      _posCardController,
                                      hint: '0',
                                    ),
                                    const SizedBox(height: 10),
                                    _buildInputField(
                                      'POS Transfer (Dynamic Terminal) (₦)',
                                      _posTransferController,
                                      hint: '0',
                                    ),
                                    const SizedBox(height: 10),
                                    _buildInputField(
                                      'Direct Station Bank Transfer (₦)',
                                      _bankTransferController,
                                      hint: '0',
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: AppSpacing.md),

                              // Evidence photo attachment
                              EvidencePhotoPicker(
                                title: 'Merchant Slips & Transfer Receipts',
                                subtitle:
                                    'Required when POS Card, POS Transfer, or Bank Transfer amounts are declared.',
                                bucketName: 'remittance-evidence',
                                initialPhotos: _evidencePhotos,
                                onPhotosChanged: (photos) => setState(() {
                                  _evidencePhotos = photos;
                                  _dirty = true;
                                  _evidenceError = null;
                                }),
                              ),
                              if (_evidenceError != null) ...[
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  _evidenceError!,
                                  style: TextStyle(
                                    color: colors.brightness == Brightness.dark
                                        ? AppColors.darkBadInk
                                        : AppColors.bad,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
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
          color: colors.surface,
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_isSubmitting && _needsEvidence && !_evidenceAttached)
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 2),
                child: Text(
                  'Attach merchant slip photos to enable submission.',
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
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: colors.onPrimary),
                          )
                        : Icon(Icons.send_rounded,
                            color: colors.onPrimary, size: 18),
                    onPressed: (_isSubmitting ||
                            (_needsEvidence && !_evidenceAttached))
                        ? null
                        : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: colors.onPrimary,
                      disabledForegroundColor:
                          colors.onPrimary.withValues(alpha: 0.55),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.dialogRadius),
                    ),
                    label: Text(
                      _isSubmitting
                          ? 'Submitting handover...'
                          : 'Submit shift handover',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: colors.onPrimary),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _handleBack,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.dialogRadius),
                    ),
                    child: Text('Back to shift',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: colors.onSurface)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputField(String label, TextEditingController controller,
      {String? subtitle, String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600),
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.primary,
                      fontStyle: FontStyle.italic),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
          ],
          decoration: InputDecoration(
            prefixText: CurrencyFormatter.nairaSymbol,
            hintText: hint,
            filled: true,
            fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
            border: OutlineInputBorder(
                borderRadius: AppRadii.cardRadius,
                borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant)),
            enabledBorder: OutlineInputBorder(
                borderRadius: AppRadii.cardRadius,
                borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant)),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
          onChanged: (_) => setState(() {
            _dirty = true;
            _declarationError = null;
          }),
        ),
      ],
    );
  }
}
