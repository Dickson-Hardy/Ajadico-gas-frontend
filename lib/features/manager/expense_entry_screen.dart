import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/offline/offline_sync_service.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/services/camera_compression_service.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/evidence_photo_picker.dart';
import '../../core/widgets/status_chip.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

enum ExpensePaymentSource { salesCash, bankTransfer }

class ExpenseEntryScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSuccess;

  const ExpenseEntryScreen({
    super.key,
    required this.onBack,
    required this.onSuccess,
  });

  @override
  State<ExpenseEntryScreen> createState() => _ExpenseEntryScreenState();
}

class _ExpenseEntryScreenState extends State<ExpenseEntryScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;
  bool _evidenceCommitted = false;
  final _evidenceOwner = OfflineSyncService.instance.captureOwner;
  String? _category;
  ExpensePaymentSource _paymentSource = ExpensePaymentSource.salesCash;
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _isSubmitting = false;
  List<CompressedImageResult> _receiptPhotos = [];

  List<String> get _categories =>
      state.operationsPolicy?.expenseCategories ?? const [];

  @override
  bool get hasUnsavedWork =>
      _amountController.text.trim().isNotEmpty ||
      _descriptionController.text.trim().isNotEmpty ||
      _receiptPhotos.isNotEmpty;

  @override
  void initState() {
    super.initState();
    ShellBackGuard.register(this);
  }

  @override
  void dispose() {
    if (!_evidenceCommitted) {
      CameraCompressionService.instance
          .discardDraftEvidence(_receiptPhotos, _evidenceOwner);
    }
    ShellBackGuard.unregister(this);
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _confirmDiscard(VoidCallback onDiscard) async {
    if (!hasUnsavedWork) {
      onDiscard();
      return;
    }
    final discard = await confirmDiscardChanges(
      context,
      title: 'Discard expense entry?',
      message:
          'This expense has not been saved yet. Leaving now discards what you typed.',
    );
    if (discard) onDiscard();
  }

  void _submit() {
    final policy = state.operationsPolicy;
    if (policy == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Operational policy is unavailable. Contact your administrator.')));
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final amount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
            0.0;

    final isCashier = state.currentUser.role == UserRole.cashier;
    final needsApproval = isCashier
        ? (amount > policy.cashierApprovalLimit)
        : (amount > policy.managerApprovalLimit);

    setState(() => _isSubmitting = true);
    try {
      state.recordExpense(
        category: _category!,
        amount: amount,
        paymentSource: _paymentSource == ExpensePaymentSource.salesCash
            ? 'Cash Drawer'
            : 'Bank transfer',
        description: _descriptionController.text.trim(),
        receiptUrl: _receiptPhotos.isNotEmpty
            ? _receiptPhotos.first.remoteStorageUrl
            : null,
        requiresApproval: needsApproval,
      );

      final statusMsg = needsApproval
          ? 'Expense of ${CurrencyFormatter.formatNaira(amount)} queued for Manager / Admin approval. Saved locally.'
          : 'Expense of ${CurrencyFormatter.formatNaira(amount)} recorded and approved. Check sync indicator for remote status.';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: needsApproval ? AppColors.warn : AppColors.ok,
          behavior: SnackBarBehavior.floating,
          content: Text(statusMsg),
        ),
      );
      _evidenceCommitted = true;
      widget.onSuccess();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.bad,
            behavior: SnackBarBehavior.floating,
            content: Text(
                'Could not save this expense. Please review the entries and retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Station expense',
      guidance: const [
        'Enter the category, amount and what you paid for.',
        'Choose sales cash or bank transfer to keep the cash account correct.',
        'Attach the receipt and check the approval requirement before saving.'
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
            Text(
              state.currentUser.role == UserRole.cashier
                  ? 'Record Expense'
                  : 'Record Branch Expense',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Text(
              state.currentUser.role == UserRole.cashier
                  ? '${state.currentUser.displayName} · Station Cash Safe'
                  : '${state.currentUser.displayName} · Manager / Admin Entry',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OperationalPageHeader(
                    eyebrow: 'STATION OPERATIONS',
                    title: 'Record an expense',
                    description:
                        'Choose what the payment was for, where the money came from, and attach the receipt.'),

                // 1. Education Card: Branch Expense vs Attendant Expense
                _buildEducationCard(),
                const SizedBox(height: AppSpacing.md),

                if (state.operationsPolicy == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Operational policy is unavailable. Contact your administrator before recording expenses.',
                      style: TextStyle(
                          color: dark ? AppColors.darkBadInk : AppColors.bad),
                    ),
                  ),

                // 2. Real-Time Approval Authority Preview
                _buildApprovalAuthorityPreview(),
                const SizedBox(height: AppSpacing.md),

                const SizedBox(height: AppSpacing.md),

                // 3. Main Form
                Card(
                  elevation: 1,
                  shape:
                      RoundedRectangleBorder(borderRadius: AppRadii.cardRadius),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Form(
                      key: _formKey,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Expense category',
                              style: TextStyle(
                                  fontSize: 14,
                                  color: scheme.onSurfaceVariant)),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _categories.contains(_category)
                                ? _category
                                : null,
                            validator: (value) => value == null
                                ? 'Select an expense category.'
                                : null,
                            items: _categories
                                .map((c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c,
                                        overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) => setState(() => _category = v!),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text('Amount (₦)',
                              style: TextStyle(
                                  fontSize: 14,
                                  color: scheme.onSurfaceVariant)),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _amountController,
                            keyboardType: TextInputType.number,
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            onChanged: (_) => setState(() {}),
                            validator: (v) {
                              final amount = double.tryParse(
                                      (v ?? '').replaceAll(',', '').trim()) ??
                                  0.0;
                              if (amount <= 0) {
                                return 'Enter a valid expense amount greater than ₦0.';
                              }
                              return null;
                            },
                            decoration: const InputDecoration(
                              prefixText: CurrencyFormatter.nairaSymbol,
                              hintText: 'e.g. 15,000',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text('Paid from',
                              style: TextStyle(
                                  fontSize: 14,
                                  color: scheme.onSurfaceVariant)),
                          const SizedBox(height: 6),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              Widget tileA =
                                  const RadioListTile<ExpensePaymentSource>(
                                value: ExpensePaymentSource.salesCash,
                                title: Text('Sales cash (taken from the safe)'),
                              );
                              Widget tileB =
                                  const RadioListTile<ExpensePaymentSource>(
                                value: ExpensePaymentSource.bankTransfer,
                                title: Text('Bank transfer'),
                              );
                              final Widget group = constraints.maxWidth < 520
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [tileA, tileB],
                                    )
                                  : Row(
                                      children: [
                                        Expanded(child: tileA),
                                        Expanded(child: tileB),
                                      ],
                                    );
                              return RadioGroup<ExpensePaymentSource>(
                                groupValue: _paymentSource,
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _paymentSource = val);
                                  }
                                },
                                child: group,
                              );
                            },
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text('What did you pay for?',
                              style: TextStyle(
                                  fontSize: 14,
                                  color: scheme.onSurfaceVariant)),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _descriptionController,
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Enter a description for the expense.'
                                : null,
                            decoration: const InputDecoration(
                                hintText:
                                    'Describe the purchase and who you paid'),
                            maxLines: 2,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          EvidencePhotoPicker(
                            title: 'Receipt or invoice photo',
                            photoType: 'expense_receipt',
                            stationName: state.currentStationName,
                            staffName: state.currentUser.displayName,
                            bucketName: 'expense-receipts',
                            maxPhotos: 1,
                            onPhotosChanged: (photos) {
                              setState(() {
                                _receiptPhotos = photos;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // 4. Post-save persistence status guidance
                _buildPersistenceStatusNotice(),
                const SizedBox(height: AppSpacing.lg),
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
              final isNarrow = constraints.maxWidth < 500;
              final saveBtn = ElevatedButton(
                onPressed: _isSubmitting || state.operationsPolicy == null
                    ? null
                    : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: scheme.onPrimary,
                  disabledForegroundColor:
                      scheme.onPrimary.withValues(alpha: 0.6),
                  minimumSize: const Size(0, 48),
                ),
                child: _isSubmitting
                    ? SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: scheme.onPrimary),
                      )
                    : const Text('Save Expense Entry',
                        style: TextStyle(fontWeight: FontWeight.bold)),
              );

              final cancelBtn = OutlinedButton(
                onPressed: () => _confirmDiscard(widget.onBack),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('Cancel'),
              );

              if (isNarrow) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    saveBtn,
                    const SizedBox(height: AppSpacing.xs),
                    cancelBtn,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(flex: 2, child: saveBtn),
                  const SizedBox(width: 10),
                  Expanded(child: cancelBtn),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildEducationCard() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: AppRadii.dialogRadius,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.school_outlined,
                  size: 18,
                  color: dark ? AppColors.darkBankInk : AppColors.bank),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Which expense belongs here?',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildEducationPoint(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Station expenses:',
            description:
                'Use this form for station bills and purchases paid from the safe or by bank transfer.',
          ),
          const SizedBox(height: AppSpacing.xs),
          _buildEducationPoint(
            icon: Icons.local_gas_station_outlined,
            title: 'Attendant expenses:',
            description:
                'An attendant records shift expenses in their own workspace for the cashier to review.',
          ),
        ],
      ),
    );
  }

  Widget _buildEducationPoint({
    required IconData icon,
    required String title,
    required String description,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              children: [
                TextSpan(
                  text: '$title ',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                TextSpan(text: description),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildApprovalAuthorityPreview() {
    final policy = state.operationsPolicy;
    final amount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
            0.0;
    final isCashier = state.currentUser.role == UserRole.cashier;
    final cashierLimit = policy?.cashierApprovalLimit ?? 10000.0;
    final managerLimit = policy?.managerApprovalLimit ?? 50000.0;

    final dark = Theme.of(context).brightness == Brightness.dark;
    final bool requiresManagerApproval = isCashier && amount > cashierLimit;
    final bool requiresDirectorApproval =
        (!isCashier && amount > managerLimit) ||
            (isCashier && amount > managerLimit);

    String statusTitle;
    String statusExplanation;
    ChipType chipType;
    String chipLabel;
    IconData icon;
    Color statusColor;

    if (amount <= 0) {
      statusTitle = 'Who needs to approve this?';
      statusExplanation = isCashier
          ? 'Cashier limit: ${CurrencyFormatter.formatNaira(cashierLimit)}. Larger payments need manager approval.'
          : 'Manager spending limit: ${CurrencyFormatter.formatNaira(managerLimit)}. Amounts above require Director sign-off.';
      chipType = ChipType.draft;
      chipLabel = 'Enter amount';
      icon = Icons.info_outline;
      statusColor = dark ? AppColors.darkMuted : AppColors.muted;
    } else if (requiresDirectorApproval) {
      statusTitle = 'Director approval needed';
      statusExplanation =
          'Amount of ${CurrencyFormatter.formatNaira(amount)} exceeds the Manager spending limit (${CurrencyFormatter.formatNaira(managerLimit)}). The expense will be held in pending approval queue until authorized by Director.';
      chipType = ChipType.bad;
      chipLabel = 'Director review';
      icon = Icons.admin_panel_settings_outlined;
      statusColor = dark ? AppColors.darkBadInk : AppColors.bad;
    } else if (requiresManagerApproval) {
      statusTitle = 'Manager approval needed';
      statusExplanation =
          'Amount of ${CurrencyFormatter.formatNaira(amount)} exceeds your Cashier self-approval threshold (${CurrencyFormatter.formatNaira(cashierLimit)}). It will be queued in the Manager Dashboard for review.';
      chipType = ChipType.warn;
      chipLabel = 'Manager review';
      icon = Icons.supervisor_account_outlined;
      statusColor = dark ? AppColors.darkWarnInk : AppColors.warn;
    } else {
      statusTitle = isCashier
          ? 'Within your spending limit'
          : 'Within your spending limit';
      statusExplanation =
          'Amount of ${CurrencyFormatter.formatNaira(amount)} is within your authorized limit (${CurrencyFormatter.formatNaira(isCashier ? cashierLimit : managerLimit)}). It will be approved immediately upon submission.';
      chipType = ChipType.ok;
      chipLabel = 'Within limit';
      icon = Icons.verified_outlined;
      statusColor = dark ? AppColors.darkOkInk : AppColors.ok;
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.08),
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: statusColor.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final titleRow = Row(
                children: [
                  Icon(icon, size: 20, color: statusColor),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      statusTitle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              );
              if (constraints.maxWidth < 300) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleRow,
                    const SizedBox(height: 6),
                    StatusChip(label: chipLabel, type: chipType),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: titleRow),
                  const SizedBox(width: AppSpacing.xs),
                  StatusChip(label: chipLabel, type: chipType),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          Text(
            statusExplanation,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersistenceStatusNotice() {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.sync_alt,
              size: 18,
              color: Theme.of(context).brightness == Brightness.dark
                  ? AppColors.darkBankInk
                  : AppColors.bank),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'After you save',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _paymentSource == ExpensePaymentSource.salesCash
                      ? 'Sales-cash expenses affect the safe balance when paid and approved. Offline records stay on this device until they sync.'
                      : 'Bank-transfer expenses are recorded separately and do not reduce the cash in the safe.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
