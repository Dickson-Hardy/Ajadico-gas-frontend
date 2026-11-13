import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/interim_cash_drop.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_time_formatter.dart';

String _cash(double value) =>
    CurrencyFormatter.formatNaira(value, includeDecimals: true);

Future<bool?> reviewCashSubmissionDialog(
        BuildContext context, InterimCashDrop drop,
        {bool correction = false}) =>
    showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CashCountDialog(drop: drop, correction: correction));

class CashSubmissionCard extends StatelessWidget {
  const CashSubmissionCard(
      {super.key,
      required this.drop,
      this.allowReview = false,
      this.allowCorrection = false,
      this.onSaved});
  final InterimCashDrop drop;
  final bool allowReview, allowCorrection;
  final Future<void> Function()? onSaved;
  @override
  Widget build(BuildContext context) {
    final state = StationAppState.instance;
    final flagged = drop.needsCorrection;
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(drop.attendantName,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(drop.pumpNames.isEmpty
                      ? 'Assigned pumps: not recorded'
                      : 'Assigned pumps: ${drop.pumpNames.join(', ')}'),
                  const SizedBox(height: 8),
                  Text('Claimed cash: ${_cash(drop.amount)}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Submitted at ${formatClockTime(drop.createdAt)}'),
                  if (drop.originalAmount != null &&
                      drop.originalAmount != drop.amount)
                    Text('Original claim: ${_cash(drop.originalAmount!)}'),
                  if (drop.countedAmount != null)
                    Text('Last cashier count: ${_cash(drop.countedAmount!)}'),
                  if (flagged) ...[
                    const SizedBox(height: 8),
                    const Text('Flagged - waiting for attendant correction',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    if (drop.countedAmount != null)
                      Text(
                          'Difference: ${_cash(drop.countedAmount! - drop.amount)}'),
                    const Text(
                        'Still pending. This cash has not been added to confirmed safe cash.'),
                  ] else
                    Text(drop.isAcknowledged
                        ? 'Cash receipt confirmed'
                        : 'Awaiting cashier count and confirmation'),
                  if (drop.reviewNote?.isNotEmpty ?? false)
                    Text('Cashier note: ${drop.reviewNote}'),
                  if (drop.correctionNote?.isNotEmpty ?? false)
                    Text('Attendant correction: ${drop.correctionNote}'),
                  if (drop.notes?.isNotEmpty ?? false)
                    Text('Submission note: ${drop.notes}'),
                  if (allowReview &&
                      state.currentUser.canActAsCashier &&
                      !drop.isAcknowledged &&
                      !flagged)
                    FilledButton.icon(
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Count and review cash'),
                        onPressed: () async {
                          if (await reviewCashSubmissionDialog(context, drop) ==
                              true) await onSaved?.call();
                        }),
                  if (allowCorrection &&
                      state.currentUser.role == UserRole.attendant &&
                      state.currentUser.id == drop.attendantId &&
                      flagged)
                    FilledButton.icon(
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Correct and resubmit'),
                        onPressed: () async {
                          if (await reviewCashSubmissionDialog(context, drop,
                                  correction: true) ==
                              true) await onSaved?.call();
                        }),
                  if (drop.reviewHistory.isNotEmpty)
                    ExpansionTile(
                        title: const Text('Review history'),
                        children: [
                          for (final event in drop.reviewHistory)
                            ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${switch (event['operation']) {
                                  'CASH_FLAG' => 'Flagged for correction',
                                  'CASH_CORRECT' => 'Corrected by attendant',
                                  'CASH_ACCEPT' => 'Cash receipt confirmed',
                                  _ => 'Reviewed'
                                }} - ${event['actor_name'] ?? 'Staff'}'),
                                subtitle: Text(
                                    '${_historyTime(event['recorded_at'])}\n${_history(event['details'] as Map? ?? {})}'))
                        ])
                ])));
  }

  String _historyTime(dynamic value) {
    final time = DateTime.tryParse(value?.toString() ?? '');
    return time == null ? 'Date unavailable' : formatDateAndTime(time);
  }

  String _history(Map d) => [
        if (d['claimed'] is num)
          'Claimed ${_cash((d['claimed'] as num).toDouble())}',
        if (d['counted'] is num)
          'Counted ${_cash((d['counted'] as num).toDouble())}',
        if (d['previous_claim'] is num)
          'Previous claim ${_cash((d['previous_claim'] as num).toDouble())}',
        if (d['corrected_claim'] is num)
          'Corrected claim ${_cash((d['corrected_claim'] as num).toDouble())}',
        if (d['difference'] is num)
          'Difference ${_cash((d['difference'] as num).toDouble())}',
        if (d['note']?.toString().isNotEmpty ?? false) d['note'].toString(),
        if (d['reason']?.toString().isNotEmpty ?? false) d['reason'].toString(),
      ].join(' · ');
}

class _CashCountDialog extends StatefulWidget {
  const _CashCountDialog({required this.drop, required this.correction});
  final InterimCashDrop drop;
  final bool correction;
  @override
  State<_CashCountDialog> createState() => _CashCountDialogState();
}

class _CashCountDialogState extends State<_CashCountDialog> {
  final amount = TextEditingController(), note = TextEditingController();
  bool saving = false;
  String? error;
  double? get value => double.tryParse(amount.text.replaceAll(',', '').trim());
  bool get valid =>
      value != null &&
      value!.isFinite &&
      value! >= 0 &&
      value! < 1e12 &&
      (value! * 100 - (value! * 100).round()).abs() < 0.001;
  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!valid) return;
    final mismatch = value != widget.drop.amount;
    if ((widget.correction || mismatch) && note.text.trim().length < 3) {
      setState(() => error = 'Enter a short explanation.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final s = StationAppState.instance;
      final ok = widget.correction
          ? await s.correctCashSubmission(widget.drop, value!, note.text)
          : await s.reviewCashSubmission(widget.drop, value!, note.text);
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context, true);
        return;
      }
      setState(() => error =
          'Could not save. Connect, refresh the submission and try again.');
    } on PostgrestException catch (e) {
      if (mounted)
        setState(() => error = e.code == 'P0001'
            ? e.message
            : 'Could not save. Refresh and try again.');
    } catch (_) {
      if (mounted)
        setState(() => error = 'Could not save. Connect and try again.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mismatch = valid && value != widget.drop.amount;
    return PopScope(
        canPop: !saving,
        child: AlertDialog(
            title: Text(widget.correction
                ? 'Correct cash submission'
                : 'Count received cash'),
            content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      Text(widget.drop.attendantName,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                          'Assigned pumps: ${widget.drop.pumpNames.isEmpty ? 'not recorded' : widget.drop.pumpNames.join(', ')}'),
                      Text('Claimed: ${_cash(widget.drop.amount)}'),
                      if (widget.drop.countedAmount != null)
                        Text(
                            'Last cashier count: ${_cash(widget.drop.countedAmount!)}'),
                      if (widget.drop.reviewNote?.isNotEmpty ?? false)
                        Text('Cashier note: ${widget.drop.reviewNote}'),
                      const SizedBox(height: 16),
                      TextField(
                          controller: amount,
                          enabled: !saving,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                              labelText: widget.correction
                                  ? 'Correct cash amount (₦)'
                                  : 'Actual cash counted (₦)'),
                          onChanged: (_) => setState(() {})),
                      if (valid) ...[
                        const SizedBox(height: 8),
                        Text(
                            'Difference from claim: ${_cash(value! - widget.drop.amount)}'),
                        if (!widget.correction && mismatch)
                          const Text(
                              'This submission will stay pending until the attendant corrects it. Nothing will be added to confirmed safe cash.'),
                        if (widget.correction)
                          const Text(
                              'The cashier must recount and confirm this submission. Resubmitting does not accept it into the safe.'),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                          controller: note,
                          enabled: !saving,
                          maxLength: 2000,
                          minLines: 2,
                          maxLines: 4,
                          decoration: InputDecoration(
                              labelText: widget.correction
                                  ? 'Reason for correction'
                                  : mismatch
                                      ? 'Explain the difference'
                                      : 'Review note (optional)')),
                      if (error != null)
                        Text(error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                    ]))),
            actions: [
              TextButton(
                  onPressed:
                      saving ? null : () => Navigator.pop(context, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: saving || !valid ? null : save,
                  child: Text(saving
                      ? 'Saving…'
                      : widget.correction
                          ? 'Resubmit for review'
                          : mismatch
                              ? 'Flag for correction'
                              : 'Confirm cash received')),
            ]));
  }
}
