import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/offline/offline_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/camera_compression_service.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/evidence_photo_picker.dart';
import '../../core/widgets/priority_action_card.dart';
import '../../core/widgets/status_chip.dart';
import '../../models/bank_deposit.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

/// The 5 operational lifecycle states for cash banking in Ajadico.
enum DepositLifecycleState {
  prepared,
  handedToBank,
  awaitingConfirmation,
  confirmed,
  disputed,
}

extension DepositLifecycleStateX on DepositLifecycleState {
  String get label {
    switch (this) {
      case DepositLifecycleState.prepared:
        return '1. Prepared';
      case DepositLifecycleState.handedToBank:
        return '2. Handed to Bank';
      case DepositLifecycleState.awaitingConfirmation:
        return '3. Awaiting Confirmation';
      case DepositLifecycleState.confirmed:
        return '4. Confirmed';
      case DepositLifecycleState.disputed:
        return '5. Disputed';
    }
  }

  String get description {
    switch (this) {
      case DepositLifecycleState.prepared:
        return 'Cash counted in station safe; destination and bearer assigned.';
      case DepositLifecycleState.handedToBank:
        return 'Cash taken from the safe and sent to the bank.';
      case DepositLifecycleState.awaitingConfirmation:
        return 'Stamped bank teller attached; awaiting commercial bank credit alert.';
      case DepositLifecycleState.confirmed:
        return 'Verified by Director against company bank statement.';
      case DepositLifecycleState.disputed:
        return 'Discrepancy logged between teller slip and bank credit.';
    }
  }

  Color get color {
    switch (this) {
      case DepositLifecycleState.prepared:
        return AppColors.slate;
      case DepositLifecycleState.handedToBank:
        return AppColors.bank;
      case DepositLifecycleState.awaitingConfirmation:
        return AppColors.warn;
      case DepositLifecycleState.confirmed:
        return AppColors.ok;
      case DepositLifecycleState.disputed:
        return AppColors.bad;
    }
  }

  IconData get icon {
    switch (this) {
      case DepositLifecycleState.prepared:
        return Icons.inventory_2_outlined;
      case DepositLifecycleState.handedToBank:
        return Icons.local_shipping_outlined;
      case DepositLifecycleState.awaitingConfirmation:
        return Icons.hourglass_top_outlined;
      case DepositLifecycleState.confirmed:
        return Icons.check_circle_outline;
      case DepositLifecycleState.disputed:
        return Icons.warning_amber_rounded;
    }
  }
}

class BankDepositDialog extends StatefulWidget {
  final double availableCash;
  final VoidCallback onDepositRecorded;
  final BankDepositRecord? initialRecord;

  const BankDepositDialog({
    super.key,
    required this.availableCash,
    required this.onDepositRecorded,
    this.initialRecord,
  });

  @override
  State<BankDepositDialog> createState() => _BankDepositDialogState();
}

class _BankDepositDialogState extends State<BankDepositDialog> {
  final state = StationAppState.instance;
  bool _evidenceCommitted = false;
  final _evidenceOwner = OfflineSyncService.instance.captureOwner;

  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _bankController = TextEditingController();
  final TextEditingController _tellerController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  String get _selectedBank => _bankController.text.trim();
  String _selectedBearer = '';
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  List<CompressedImageResult> _slipPhotos = [];
  String _formError = '';
  bool _isSubmitting = false;
  bool _allowClose = false;
  bool _askingToClose = false;

  // Active step in guided workflow: 0 = Preparation, 1 = Handover Proof, 2 = Review & Confirm
  int _activeStep = 0;
  bool _showLifecycleOverview = false;

  bool get _hasDraft =>
      [_amountController, _bankController, _tellerController, _notesController]
          .any((controller) => controller.text.trim().isNotEmpty) ||
      _slipPhotos.isNotEmpty;

  void _draftChanged() {
    if (mounted) setState(() {});
  }

  void _closeAfterSave() {
    setState(() => _allowClose = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> _requestClose() async {
    if (_isSubmitting || _askingToClose) return;
    if (_hasDraft) {
      _askingToClose = true;
      final discard = await confirmDiscardChanges(
        context,
        title: 'Discard deposit entry?',
        message:
            'This deposit has not been recorded. Leaving discards the draft.',
      );
      _askingToClose = false;
      if (discard != true || !mounted) return;
    }
    _closeAfterSave();
  }

  double? get _lastDepositAmount {
    if (state.deposits.isEmpty) return null;
    return state.deposits.first.amount;
  }

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _amountController,
      _bankController,
      _tellerController,
      _notesController
    ]) {
      controller.addListener(_draftChanged);
    }
    final roleName = state.currentUser.role == UserRole.manager
        ? 'Branch Manager'
        : (state.currentUser.role == UserRole.director
            ? 'Director'
            : 'Station Cashier');
    _selectedBearer = '${state.currentUser.displayName} ($roleName)';

    if (widget.initialRecord != null) {
      final rec = widget.initialRecord!;
      _amountController.text = _amountText(rec.amount);
      _bankController.text = rec.bankName;
      _tellerController.text = rec.tellerNumber ?? '';
      _notesController.text = rec.notes ?? '';
      _selectedBearer = rec.bearerName;
    }
  }

  @override
  void dispose() {
    if (!_evidenceCommitted) {
      CameraCompressionService.instance
          .discardDraftEvidence(_slipPhotos, _evidenceOwner);
    }
    _bankController.dispose();
    _amountController.dispose();
    _tellerController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String _amountText(double amt) => amt == amt.roundToDouble()
      ? amt.toStringAsFixed(0)
      : amt.toStringAsFixed(2);

  void _setAmount(double amt) {
    setState(() {
      _amountController.text = _amountText(amt);
      _formError = '';
    });
  }

  double get _currentAmount =>
      double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0.0;

  bool _validateStep(int step) {
    if (step == 0) {
      if (_currentAmount <= 0) {
        setState(() => _formError = 'Enter a deposit amount greater than ₦0.');
        return false;
      }
      if (_selectedBank.isEmpty) {
        setState(() =>
            _formError = 'Enter the commercial bank and destination account.');
        return false;
      }
      setState(() => _formError = '');
      return true;
    }
    if (step == 1) {
      if (_tellerController.text.trim().isEmpty) {
        setState(() =>
            _formError = 'Enter the stamped bank teller or reference number.');
        return false;
      }
      if (_slipPhotos.isEmpty) {
        setState(() => _formError =
            'Attach the stamped bank teller photo before handing over cash.');
        return false;
      }
      setState(() => _formError = '');
      return true;
    }
    return true;
  }

  Future<void> _submitDeposit() async {
    final formValid = _formKey.currentState?.validate() ?? false;
    final photoMissing = _slipPhotos.isEmpty;
    if (!formValid || photoMissing) {
      setState(() {
        _formError = photoMissing
            ? 'Attach the stamped bank teller photo before handing over cash.'
            : 'Complete all required fields correctly.';
      });
      return;
    }
    setState(() => _formError = '');

    final amt = _currentAmount;

    if (amt > widget.availableCash && widget.availableCash > 0) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final dlgDark = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.warning_amber_rounded,
                    color: dlgDark ? AppColors.darkWarnInk : AppColors.warn),
                const SizedBox(width: AppSpacing.xs),
                const Text('More than the cash in the safe'),
              ],
            ),
            content: Text(
              'The deposit amount of ${CurrencyFormatter.formatNaira(amt)} exceeds the currently computed safe cash (${CurrencyFormatter.formatNaira(widget.availableCash)}).\n\nDo you still wish to proceed with recording this deposit?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Review Amount'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.bad,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('Proceed Anyway'),
              ),
            ],
          );
        },
      );
      if (confirm != true) return;
    }

    setState(() => _isSubmitting = true);

    try {
      final dep = await state.recordBankDeposit(
        amount: amt,
        bankName: _selectedBank,
        bearerName: _selectedBearer,
        tellerNumber: _tellerController.text.trim(),
        slipUrl:
            _slipPhotos.isNotEmpty ? _slipPhotos.first.remoteStorageUrl : '',
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
      );

      if (!mounted) return;

      if (dep != null) {
        _evidenceCommitted = true;
        _closeAfterSave();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.ok,
            behavior: SnackBarBehavior.floating,
            content: Text(
              'Deposit of ${CurrencyFormatter.formatNaira(amt)} recorded. Awaiting bank confirmation.',
            ),
          ),
        );
        widget.onDepositRecorded();
      } else {
        setState(() {
          _isSubmitting = false;
          _formError =
              'Could not record this deposit. Please review the entries and retry.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _formError =
              'Could not record this deposit. Please review the entries and retry.';
        });
      }
    } finally {
      if (mounted && _formError.isEmpty) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    final List<String> bearerOptions = [
      _selectedBearer,
      ...state.staff
          .where((user) =>
              user.isActive &&
              (user.stationId == state.currentStationId ||
                  user.id == state.currentUser.id))
          .map((user) => user.fullName),
    ].toSet().toList();

    final dialogContent = Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header Row
          _buildHeader(),
          Divider(
              height: 20, color: dark ? AppColors.darkLine : AppColors.line),

          // Error banner
          if (_formError.isNotEmpty) _buildErrorBanner(),

          // 5-State Lifecycle Stepper Tracker
          _buildLifecycleBar(),
          const SizedBox(height: AppSpacing.md),

          // Workflow Step Switcher (Preparation -> Handover -> Review)
          _buildStepNavigationTabs(),
          const SizedBox(height: AppSpacing.md),

          // Step Body
          if (_activeStep == 0) ...[
            _buildStep0Preparation(bearerOptions),
          ] else if (_activeStep == 1) ...[
            _buildStep1HandoverProof(),
          ] else ...[
            _buildStep2ReviewSummary(),
          ],

          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );

    return PopScope(
      canPop: !_isSubmitting && (_allowClose || !_hasDraft),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _requestClose();
      },
      child: Dialog.fullscreen(
        child: OperationalFormScaffold(
          stationName: state.currentStationName,
          taskTitle: 'Cash for bank lodgement',
          guidance: const [
            'Choose the cash amount, bank account and person taking it to the bank.',
            'Record the handover and attach its evidence.',
            'A handover is not bank confirmation. The Director must match the bank credit alert.',
          ],
          appBar: AppBar(
            leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Close',
                onPressed: _requestClose),
            title: const Text('Cash for bank lodgement'),
            actions: [
              IconButton(
                icon: Icon(
                    _showLifecycleOverview ? Icons.info : Icons.info_outline),
                tooltip: 'Deposit stages',
                onPressed: () => setState(
                    () => _showLifecycleOverview = !_showLifecycleOverview),
              )
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: dialogContent)),
          ),
          bottomNavigationBar: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                    top: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant))),
            child: SafeArea(top: false, child: _buildBottomActionButtons()),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() => OperationalPageHeader(
        eyebrow: 'BANK DEPOSIT',
        title: 'Prepare a cash handover',
        description:
            '${_stepTitle(_activeStep)}. Keep the cash handover and the bank confirmation separate.',
      );

  String _stepTitle(int step) {
    switch (step) {
      case 0:
        return 'Step 1: Choose the cash and bank account';
      case 1:
        return 'Step 2: Record handover and evidence';
      case 2:
        return 'Step 3: Review and save';
      default:
        return '';
    }
  }

  Widget _buildErrorBanner() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: dark ? AppColors.darkBadSurface : AppColors.badSurface,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: dark ? AppColors.darkBadInk : AppColors.bad),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline,
              color: dark ? AppColors.darkBadInk : AppColors.bad, size: 20),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              _formError,
              style: TextStyle(
                  fontSize: 13,
                  color: dark ? AppColors.darkBadInk : AppColors.bad),
            ),
          ),
        ],
      ),
    );
  }

  Color _stageTone(DepositLifecycleState stage, bool dark) {
    if (!dark) return stage.color;
    switch (stage) {
      case DepositLifecycleState.prepared:
        return AppColors.darkDraftInk;
      case DepositLifecycleState.handedToBank:
        return AppColors.darkBankInk;
      case DepositLifecycleState.awaitingConfirmation:
        return AppColors.darkWarnInk;
      case DepositLifecycleState.confirmed:
        return AppColors.darkOkInk;
      case DepositLifecycleState.disputed:
        return AppColors.darkBadInk;
    }
  }

  Widget _buildLifecycleBar() {
    final stages = DepositLifecycleState.values;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    // Current target state when completing this workflow is awaitingConfirmation
    const activeStage = DepositLifecycleState.awaitingConfirmation;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: dark ? AppColors.darkInput : AppColors.lightBackground,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: dark ? AppColors.darkLine : AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.sync_alt,
                  size: 16,
                  color: dark ? AppColors.darkBankInk : AppColors.bank),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Deposit progress',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface),
                ),
              ),
              StatusChip(
                label: _activeStep == 2
                    ? 'Ready for Lodge'
                    : (_activeStep == 1 ? 'Proof Pending' : 'Drafting'),
                type: _activeStep == 2 ? ChipType.ok : ChipType.bank,
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Wrapping lifecycle stage badges so labels never clip on narrow screens
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: stages.map((stage) {
              final isCurrent = stage == DepositLifecycleState.prepared &&
                      _activeStep == 0 ||
                  stage == DepositLifecycleState.handedToBank &&
                      _activeStep == 1 ||
                  stage == activeStage && _activeStep == 2;
              final tone = _stageTone(stage, dark);
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isCurrent ? tone.withValues(alpha: 0.15) : null,
                  borderRadius: AppRadii.controlRadius,
                  border: Border.all(
                    color: isCurrent
                        ? tone
                        : (dark ? AppColors.darkLine : AppColors.line),
                    width: isCurrent ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(stage.icon,
                        size: 14,
                        color: isCurrent ? tone : scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        stage.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              isCurrent ? FontWeight.bold : FontWeight.normal,
                          color: isCurrent ? tone : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          if (_showLifecycleOverview) ...[
            const SizedBox(height: AppSpacing.sm),
            Divider(
                height: 12, color: dark ? AppColors.darkLine : AppColors.line),
            ...stages.map((st) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(st.icon, size: 14, color: _stageTone(st, dark)),
                      const SizedBox(width: 6),
                      Text('${st.label}: ',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _stageTone(st, dark))),
                      Expanded(
                        child: Text(st.description,
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant)),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }

  Widget _buildStepNavigationTabs() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: dark ? AppColors.darkInput : AppColors.background,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: dark ? AppColors.darkLine : AppColors.line),
      ),
      child: Row(
        children: [
          _buildStepTab(0, '1. Prepare cash', Icons.payments_outlined),
          _buildStepTab(1, '2. Handover proof', Icons.receipt_long_outlined),
          _buildStepTab(2, '3. Review', Icons.verified_outlined),
        ],
      ),
    );
  }

  Widget _buildStepTab(int step, String label, IconData icon) {
    final isSelected = _activeStep == step;
    final isDone = _activeStep > step;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? AppColors.darkBankInk : AppColors.bank;

    return Expanded(
      child: InkWell(
        onTap: () {
          if (step > _activeStep && !_validateStep(_activeStep)) return;
          setState(() {
            _activeStep = step;
            _formError = '';
          });
        },
        borderRadius: AppRadii.cardRadius,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected ? accent.withValues(alpha: 0.12) : null,
            borderRadius: AppRadii.cardRadius,
            border: Border(
              bottom: BorderSide(
                color: isSelected ? accent : Colors.transparent,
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
                    ? accent
                    : (isDone
                        ? (dark ? AppColors.darkOkInk : AppColors.ok)
                        : Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? accent
                      : (isDone
                          ? Theme.of(context).colorScheme.onSurface
                          : Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep0Preparation(List<String> bearerOptions) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Available Cash in Safe Card
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: dark ? AppColors.darkInput : AppColors.background,
            borderRadius: AppRadii.cardRadius,
            border:
                Border.all(color: dark ? AppColors.darkLine : AppColors.line),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text('Cash available in the safe:',
                    style: TextStyle(
                        fontSize: 13, color: scheme.onSurfaceVariant)),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                CurrencyFormatter.formatNaira(widget.availableCash),
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: dark ? AppColors.darkOkInk : AppColors.ok),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Quick-fill chips
        Text('Quick Amount Presets',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: scheme.onSurfaceVariant)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: Icon(Icons.done_all,
                  size: 18, color: dark ? AppColors.darkOkInk : AppColors.ok),
              label: const Text('All Safe Cash'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor:
                    dark ? AppColors.darkOkSurface : AppColors.okSurface,
                foregroundColor:
                    dark ? AppColors.lightBackground : AppColors.ink,
                side: BorderSide(
                    color: dark ? AppColors.darkOkInk : AppColors.ok),
              ),
              onPressed: widget.availableCash > 0
                  ? () => _setAmount(widget.availableCash)
                  : null,
            ),
            if (_lastDepositAmount != null)
              OutlinedButton.icon(
                icon: Icon(Icons.history,
                    size: 18,
                    color: dark ? AppColors.darkBankInk : AppColors.bank),
                label: Text(
                    'Last deposit (${CurrencyFormatter.formatNaira(_lastDepositAmount!)})'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor:
                      dark ? AppColors.darkInput : AppColors.lightBackground,
                  foregroundColor:
                      dark ? AppColors.lightBackground : AppColors.ink,
                ),
                onPressed: () => _setAmount(_lastDepositAmount!),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // Amount Input (FIRST TextFormField in widget tree to preserve test compatibility)
        Text('Amount to Deposit (₦) *',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface)),
        const SizedBox(height: 4),
        TextFormField(
          controller: _amountController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: scheme.onSurface),
          validator: (v) {
            final amt =
                double.tryParse((v ?? '').trim().replaceAll(',', '')) ?? 0.0;
            if (amt <= 0) {
              return 'Enter a valid deposit amount greater than ₦0.';
            }
            return null;
          },
          decoration: const InputDecoration(
            prefixText: CurrencyFormatter.nairaSymbol,
            hintText: '0',
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Target Commercial Bank Account
        Text('Target Company Bank Account *',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface)),
        const SizedBox(height: 4),
        TextFormField(
          controller: _bankController,
          decoration: const InputDecoration(
            labelText: 'Bank and destination account',
            hintText: 'e.g. Zenith Bank - 1012345678',
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Enter the bank and destination account'
              : null,
        ),
        const SizedBox(height: AppSpacing.md),

        // Depositor / Bearer
        Text('Person taking the cash to the bank *',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface)),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          initialValue: _selectedBearer,
          isExpanded: true,
          items: bearerOptions
              .map((b) => DropdownMenuItem(
                  value: b,
                  child: Text(b,
                      style: const TextStyle(fontSize: 13),
                      overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => _selectedBearer = val);
          },
          decoration: const InputDecoration(
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
        ),
      ],
    );
  }

  Widget _buildStep1HandoverProof() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Handover guidance banner
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: dark
                ? AppColors.darkInput
                : AppColors.bank.withValues(alpha: 0.08),
            borderRadius: AppRadii.cardRadius,
            border: Border.all(
                color: dark
                    ? AppColors.darkBankInk.withValues(alpha: 0.35)
                    : AppColors.bank.withValues(alpha: 0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined,
                  color: dark ? AppColors.darkBankInk : AppColors.bank,
                  size: 20),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Physical Custody Transfer: Ensure the cash has been counted and handed to the bearer. Attach the bank teller receipt stamped by the commercial bank cashier.',
                  style: TextStyle(fontSize: 12, color: scheme.onSurface),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Stamped Teller Reference Number
        Text('Bank Teller / Transaction Ref No. *',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface)),
        const SizedBox(height: 4),
        TextFormField(
          controller: _tellerController,
          validator: (v) => (v == null || v.trim().isEmpty)
              ? 'Enter the stamped bank teller or reference number.'
              : null,
          decoration: const InputDecoration(
            hintText: 'e.g. TEL-889410 or NIBSS Session ID',
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Stamped Teller Slip Photo Attachment
        Text('Stamped Bank Teller Photo / Proof *',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface)),
        const SizedBox(height: 4),
        EvidencePhotoPicker(
          title: 'Stamped Bank Teller Slip',
          subtitle:
              'Photo of the stamped teller paper or commercial bank POS slip',
          photoType: 'bank_teller_slip',
          stationName: state.currentStationName,
          staffName: state.currentUser.displayName,
          bucketName: 'bank-teller-slips',
          maxPhotos: 1,
          onPhotosChanged: (photos) {
            setState(() {
              _slipPhotos = photos;
              if (photos.isNotEmpty) _formError = '';
            });
          },
        ),
        const SizedBox(height: AppSpacing.md),

        // Operational Notes
        Text('Audit Notes / Memo (Optional)',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface)),
        const SizedBox(height: 4),
        TextField(
          controller: _notesController,
          decoration: const InputDecoration(
            hintText: 'e.g. Morning shift proceeds banking; seal bag #201',
          ),
          maxLines: 2,
        ),
      ],
    );
  }

  Widget _buildStep2ReviewSummary() {
    final amt = _currentAmount;
    final remainingSafeCash = widget.availableCash - amt;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PriorityActionCard(
          title: 'Ready to record bank lodgement',
          description:
              'Review the reconciliation summary below before debiting the station safe.',
          actionLabel: 'Save cash handover',
          actionIcon: Icons.send_rounded,
          onAction: _isSubmitting ? null : _submitDeposit,
          status: amt > widget.availableCash && widget.availableCash > 0
              ? PriorityCardStatus.blocked
              : PriorityCardStatus.actionRequired,
          blockerReason: amt > widget.availableCash && widget.availableCash > 0
              ? 'Deposit amount exceeds safe balance. Confirmation will be required.'
              : null,
        ),
        const SizedBox(height: AppSpacing.md),

        // Receipt-Style Breakdown Card
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: dark ? AppColors.darkInput : AppColors.background,
            borderRadius: AppRadii.dialogRadius,
            border:
                Border.all(color: dark ? AppColors.darkLine : AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.receipt,
                      size: 18,
                      color: dark ? AppColors.darkBankInk : AppColors.bank),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Deposit Handover Manifest',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface),
                  ),
                ],
              ),
              Divider(
                  height: 20,
                  color: dark ? AppColors.darkLine : AppColors.line),
              _summaryRow('Deposit Amount:', CurrencyFormatter.formatNaira(amt),
                  isBold: true, valueColor: scheme.primary),
              _summaryRow('Target Account:',
                  _selectedBank.isEmpty ? 'Not specified' : _selectedBank),
              _summaryRow('Taken to bank by:', _selectedBearer),
              _summaryRow(
                  'Teller Ref No.:',
                  _tellerController.text.trim().isEmpty
                      ? 'Missing'
                      : _tellerController.text.trim()),
              _summaryRow(
                'Slip Photo:',
                _slipPhotos.isNotEmpty
                    ? '1 Attached (${_slipPhotos.first.fileName})'
                    : 'Missing (Required)',
                valueColor: _slipPhotos.isNotEmpty
                    ? (dark ? AppColors.darkOkInk : AppColors.ok)
                    : (dark ? AppColors.darkBadInk : AppColors.bad),
              ),
              Divider(
                  height: 20,
                  color: dark ? AppColors.darkLine : AppColors.line),
              _summaryRow('Safe Cash Before:',
                  CurrencyFormatter.formatNaira(widget.availableCash)),
              _summaryRow(
                'Safe Cash Remaining:',
                CurrencyFormatter.formatNaira(remainingSafeCash),
                isBold: true,
                valueColor: remainingSafeCash < 0
                    ? (dark ? AppColors.darkBadInk : AppColors.bad)
                    : (dark ? AppColors.darkOkInk : AppColors.ok),
              ),
              Divider(
                  height: 20,
                  color: dark ? AppColors.darkLine : AppColors.line),
              Row(
                children: [
                  Expanded(
                    child: Text('Lifecycle Status After Submit:',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                  ),
                  StatusChip(
                    label: DepositLifecycleState.awaitingConfirmation.label,
                    type: ChipType.warn,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value,
      {bool isBold = false, Color? valueColor}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
                color: valueColor ?? scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActionButtons() {
    return Row(
      children: [
        if (_activeStep > 0) ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.arrow_back),
            label: const Text('Back'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(90, 48),
            ),
            onPressed: _isSubmitting
                ? null
                : () => setState(() {
                      _activeStep--;
                      _formError = '';
                    }),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(
          child: _activeStep < 2
              ? ElevatedButton.icon(
                  icon: const Icon(Icons.arrow_forward),
                  label: Text(_activeStep == 0
                      ? 'Continue to handover'
                      : 'Review handover'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.bank,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () {
                    if (_validateStep(_activeStep)) {
                      setState(() {
                        _activeStep++;
                        _formError = '';
                      });
                    }
                  },
                )
              : ElevatedButton.icon(
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(_isSubmitting
                      ? 'Saving handover...'
                      : 'Save cash handover'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.bank,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: _isSubmitting ? null : _submitDeposit,
                ),
        ),
      ],
    );
  }
}
