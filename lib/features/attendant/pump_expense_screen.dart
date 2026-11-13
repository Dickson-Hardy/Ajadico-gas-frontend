import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import '../../core/offline/offline_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/services/camera_compression_service.dart';
import '../../core/widgets/evidence_photo_picker.dart';
import '../../models/shift_adjustment.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/step_card.dart';
import '../../core/theme/app_spacing.dart';

class PumpExpenseScreen extends StatefulWidget {
  final VoidCallback onBack, onSuccess;
  const PumpExpenseScreen(
      {super.key, required this.onBack, required this.onSuccess});
  @override
  State<PumpExpenseScreen> createState() => _PumpExpenseScreenState();
}

class _PumpExpenseScreenState extends State<PumpExpenseScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;
  bool _evidenceCommitted = false;
  final _evidenceOwner = OfflineSyncService.instance.captureOwner;
  final amount = TextEditingController(), reason = TextEditingController();
  String? category;
  String? submitError;
  String? _categoryError;
  String? _amountError;
  String? _reasonError;
  String? _photoError;
  bool dirty = false;
  List<CompressedImageResult> photos = [];

  @override
  bool get hasUnsavedWork => dirty;

  @override
  void initState() {
    super.initState();
    ShellBackGuard.register(this);
  }

  @override
  void dispose() {
    if (!_evidenceCommitted) {
      CameraCompressionService.instance
          .discardDraftEvidence(photos, _evidenceOwner);
    }
    ShellBackGuard.unregister(this);
    amount.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> leave() async {
    if (!dirty) {
      widget.onBack();
      return;
    }
    final discard = await confirmDiscardChanges(
      context,
      title: 'Discard expense entry?',
      message:
          'This expense entry has not been submitted. Leaving now discards it.',
    );
    if (discard && mounted) widget.onBack();
  }

  void submit() {
    setState(() {
      _categoryError = null;
      _amountError = null;
      _reasonError = null;
      _photoError = null;
      submitError = null;
    });
    final value = double.tryParse(amount.text.replaceAll(',', '').trim());
    final evidence =
        photos.map((p) => p.remoteStorageUrl).whereType<String>().toList();
    if (category == null) {
      setState(() => _categoryError = 'Choose an expense category.');
    }
    if (value == null || !value.isFinite || value <= 0) {
      setState(() => _amountError = 'Enter a valid amount greater than zero.');
    }
    if (reason.text.trim().isEmpty) {
      setState(() => _reasonError = 'Describe what was paid for and why.');
    }
    if (evidence.isEmpty) {
      setState(() => _photoError = 'Attach receipt evidence.');
    }
    if (category == null ||
        value == null ||
        !value.isFinite ||
        value <= 0 ||
        reason.text.trim().isEmpty ||
        evidence.isEmpty) {
      return;
    }
    try {
      state.recordShiftAdjustment(
          kind: ShiftAdjustmentKind.expense,
          category: category!,
          amount: value,
          reason: reason.text,
          evidence: evidence);
      dirty = false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.ok,
          behavior: SnackBarBehavior.floating,
          content: Text('Expense saved locally; awaiting approval.'),
        ),
      );
      _evidenceCommitted = true;
      widget.onSuccess();
    } catch (e) {
      setState(() => submitError =
          'Could not save expense: $e — check your shift and operational policy.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final categories = state.operationsPolicy?.expenseCategories ?? <String>[];
    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'Shift expenses',
      guidance: const [
        'Choose what you spent the money on.',
        'Enter the amount and attach the receipt.',
        'The expense needs review before it counts in your final handover.'
      ],
      appBar: WorkspaceAppBar(
          context: context,
          title: const Text('Pump expense'),
          leading: IconButton(
              tooltip: 'Back',
              onPressed: leave,
              icon: const Icon(Icons.arrow_back))),
      body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const OperationalPageHeader(
                        eyebrow: 'YOUR SHIFT',
                        title: 'Record a shift expense',
                        description:
                            'Record money spent from your shift cash. Only approved expenses count in your handover.'),

                    // Approval Status Guidance Banner
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: AppRadii.cardRadius,
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.shield_outlined,
                              size: 18, color: colors.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'A cashier or manager must review shift expenses. Finish that review before submitting your final handover.',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.onSurfaceVariant,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Step 1: Category
                    StepCard(
                      stepNumber: 1,
                      title: 'Select Expense Category',
                      subtitle:
                          'Choose an authorized category configured in the operational policy.',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (categories.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              decoration: BoxDecoration(
                                color: colors.brightness == Brightness.dark
                                    ? AppColors.darkWarnSurface
                                    : AppColors.warnSurface,
                                borderRadius: AppRadii.controlRadius,
                              ),
                              child: Text(
                                'Expense categories are unavailable. Ask your administrator to configure the operational policy.',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: colors.brightness == Brightness.dark
                                        ? AppColors.darkWarnInk
                                        : AppColors.warnInk),
                              ),
                            )
                          else
                            DropdownButtonFormField<String>(
                              initialValue: category,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'Expense category *',
                                border: const OutlineInputBorder(),
                                errorText: _categoryError,
                              ),
                              items: categories
                                  .map((c) => DropdownMenuItem(
                                      value: c,
                                      child: Text(c,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis)))
                                  .toList(),
                              onChanged: (v) => setState(() {
                                category = v;
                                dirty = true;
                                _categoryError = null;
                                submitError = null;
                              }),
                            ),
                        ],
                      ),
                    ),

                    // Step 2: Amount & Reason
                    StepCard(
                      stepNumber: 2,
                      title: 'Amount & Authorized Purpose',
                      subtitle:
                          'Enter the exact amount paid from pouch and what was purchased.',
                      child: Column(
                        children: [
                          TextField(
                            controller: amount,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.,]'))
                            ],
                            decoration: InputDecoration(
                              labelText: 'Amount spent *',
                              prefixText: CurrencyFormatter.nairaSymbol,
                              hintText: 'e.g. 5,000',
                              border: const OutlineInputBorder(),
                              errorText: _amountError,
                            ),
                            onChanged: (_) => setState(() {
                              dirty = true;
                              _amountError = null;
                              submitError = null;
                            }),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextField(
                            controller: reason,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: 'What was paid for and why? *',
                              hintText:
                                  'e.g. Generator lube oil 1L purchased during evening shift',
                              border: const OutlineInputBorder(),
                              errorText: _reasonError,
                            ),
                            onChanged: (_) => setState(() {
                              dirty = true;
                              _reasonError = null;
                              submitError = null;
                            }),
                          ),
                        ],
                      ),
                    ),

                    // Step 3: Receipt Evidence
                    StepCard(
                      stepNumber: 3,
                      title: 'Receipt / Evidence Photo',
                      subtitle:
                          'Photograph the vendor payment receipt or proof of purchase.',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          EvidencePhotoPicker(
                            title: 'Receipt / expense evidence *',
                            photoType: 'expense',
                            stationName: state.currentStationName,
                            staffName: state.currentUser.displayName,
                            bucketName: 'expense-receipts',
                            onPhotosChanged: (p) => setState(() {
                              photos = p;
                              dirty = true;
                              _photoError = null;
                              submitError = null;
                            }),
                          ),
                          if (_photoError != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _photoError!,
                              style: TextStyle(
                                color: colors.brightness == Brightness.dark
                                    ? AppColors.darkBadInk
                                    : Theme.of(context).colorScheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    if (submitError != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          submitError!,
                          style: TextStyle(
                            color: colors.brightness == Brightness.dark
                                ? AppColors.darkBadInk
                                : Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.sm),
                    FilledButton(
                      onPressed: categories.isEmpty ? null : submit,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Submit expense for approval'),
                    ),
                  ]),
            ),
          )),
    );
  }
}
