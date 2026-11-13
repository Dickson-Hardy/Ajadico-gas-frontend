import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/nozzle.dart';
import '../../state/station_app_state.dart';
import '../network/supabase_repository.dart';
import 'discard_changes_dialog.dart';
import '../theme/app_spacing.dart';

/// Configure actual station equipment. Never fabricates an offline saved pump.
class PumpEditorDialog extends StatefulWidget {
  const PumpEditorDialog({super.key, this.pump});
  final NozzleItem? pump;
  @override
  State<PumpEditorDialog> createState() => _PumpEditorDialogState();
}

class _PumpEditorDialogState extends State<PumpEditorDialog> {
  final state = StationAppState.instance;
  final form = GlobalKey<FormState>();
  late final TextEditingController name;
  final meter = TextEditingController();
  final meterReason = TextEditingController();
  bool get meterChanged =>
      editing &&
      double.tryParse(meter.text.trim().replaceAll(',', '')) !=
          widget.pump!.openingReading;
  late final String requestId, stationId;
  String? product, tank, error;
  bool saving = false, dirty = false;
  bool get editing => widget.pump != null;
  @override
  void initState() {
    super.initState();
    requestId = SupabaseRepository.instance.generateUuid();
    stationId = state.currentStationId;
    name = TextEditingController(text: widget.pump?.label ?? '');
    if (editing) meter.text = widget.pump!.openingReading.toString();
  }

  @override
  void dispose() {
    name.dispose();
    meter.dispose();
    meterReason.dispose();
    super.dispose();
  }

  void changed(String _) => setState(() {
        dirty = true;
        error = null;
      });
  Future<void> close() async {
    if (saving) return;
    if (dirty) {
      final discard = await confirmDiscardChanges(
        context,
        title: 'Discard pump changes?',
        message: 'These changes have not been saved.',
      );
      if (discard != true || !mounted) return;
    }
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> save() async {
    if (saving || !(form.currentState?.validate() ?? false)) return;
    if (state.currentStationId != stationId) {
      setState(() => error =
          'Station changed. Close this form and reopen it at the intended station.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    bool success;
    bool queued = false;
    if (editing) {
      success = meterChanged
          ? await state.editStartingMeter(
              widget.pump!.id,
              name.text,
              double.parse(meter.text.trim().replaceAll(',', '')),
              meterReason.text)
          : await state.renamePump(widget.pump!.id, name.text);
    } else {
      final outcome = await state.createNozzle(
          displayName: name.text,
          productCode: product!,
          tankCode: tank!,
          latestMeterReading:
              double.parse(meter.text.trim().replaceAll(',', '')),
          requestId: requestId);
      // 'queued' means the pump was recorded locally and is waiting in the
      // offline outbox; the server assigns its number on replay.
      queued = outcome == 'queued';
      success = outcome == 'created' || queued;
    }
    if (!mounted) return;
    if (success) {
      dirty = false;
      Navigator.pop(context, true);
      if (queued) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.showSnackBar(const SnackBar(
          content: Text(
              'Pump saved locally. It is created on the server once the tablet reconnects.'),
        ));
      }
    } else
      setState(() {
        saving = false;
        error =
            'Could not save. Check your connection and pump name. Starting meters cannot change after a pump starts trading.';
      });
  }

  Widget _meterField() => TextFormField(
      controller: meter,
      enabled:
          !saving && (!editing || state.currentUser.role.name == 'director'),
      onChanged: changed,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      decoration:
          const InputDecoration(labelText: 'Actual opening meter reading (L)'),
      validator: (value) {
        final reading =
            double.tryParse((value ?? '').trim().replaceAll(',', ''));
        return reading == null ||
                !reading.isFinite ||
                reading < 0 ||
                reading >= 1000000000000
            ? 'Enter the actual non-negative opening meter reading.'
            : null;
      });

  @override
  Widget build(BuildContext context) {
    final products = state.tanks.map((t) => t.product).toSet().toList()..sort();
    final tanks = state.tanks.where((t) => t.product == product).toList();
    return PopScope(
        canPop: !dirty && !saving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) close();
        },
        child: AlertDialog(
            title: Text(editing ? 'Edit pump and starting meter' : 'Add pump'),
            content: SizedBox(
                width: MediaQuery.sizeOf(context).width < 520
                    ? double.infinity
                    : 440,
                child: SingleChildScrollView(
                    child: Form(
                        key: form,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Station: ${state.currentStationName}'),
                              const SizedBox(height: AppSpacing.sm),
                              const Text(
                                  'Use your station’s equipment name. Names are unique within this station; the permanent ID is assigned automatically and does not change when renamed.'),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                  controller: name,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  enabled: !saving,
                                  maxLength: 80,
                                  onChanged: changed,
                                  decoration: const InputDecoration(
                                      labelText: 'Pump name',
                                      hintText:
                                          'Pump1a, Pump1b or Diesel Left'),
                                  validator: (value) {
                                    try {
                                      final label =
                                          NozzleItem.validateName(value ?? '');
                                      if (state.nozzles.any((n) =>
                                          n.id != widget.pump?.id &&
                                          n.label.toLowerCase() ==
                                              label.toLowerCase())) {
                                        return 'This pump name is already used in this station.';
                                      }
                                    } on FormatException {
                                      return 'Enter a name of 1–80 characters without control characters.';
                                    }
                                    return null;
                                  }),
                              if (editing) ...[
                                Text('Equipment ID: ${widget.pump!.id}'),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                    '${widget.pump!.productName} · Tank ${widget.pump!.tankCode}'),
                                const SizedBox(height: 16),
                                _meterField(),
                                const SizedBox(height: 8),
                                const Text(
                                    'Starting readings can be corrected before the pump starts trading. Each change is logged. Readings with trading history stay locked.'),
                                if (meterChanged)
                                  TextFormField(
                                      controller: meterReason,
                                      enabled: !saving,
                                      onChanged: changed,
                                      decoration: const InputDecoration(
                                          labelText:
                                              'Reason for the starting meter change'),
                                      validator: (value) => (value ?? '')
                                                  .trim()
                                                  .length <
                                              3
                                          ? 'Enter a short reason for this correction.'
                                          : null),
                              ] else ...[
                                if (products.isEmpty)
                                  const Text(
                                      'Register a storage tank before adding a pump.'),
                                const SizedBox(height: AppSpacing.sm),
                                DropdownButtonFormField<String>(
                                    initialValue: product,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                        labelText: 'Fuel product'),
                                    items: products
                                        .map((p) => DropdownMenuItem(
                                            value: p, child: Text(p)))
                                        .toList(),
                                    onChanged: saving
                                        ? null
                                        : (value) => setState(() {
                                              product = value;
                                              tank = null;
                                              dirty = true;
                                            }),
                                    validator: (value) => value == null
                                        ? 'Select the fuel product.'
                                        : null),
                                const SizedBox(height: AppSpacing.sm),
                                DropdownButtonFormField<String>(
                                    key: ValueKey(product),
                                    initialValue: tank,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                        labelText: 'Supplying tank'),
                                    items: tanks
                                        .map((t) => DropdownMenuItem(
                                            value: t.code,
                                            child: Text(
                                                'Tank ${t.code} · ${t.product}')))
                                        .toList(),
                                    onChanged: saving
                                        ? null
                                        : (value) => setState(() {
                                              tank = value;
                                              dirty = true;
                                            }),
                                    validator: (value) => value == null
                                        ? 'Select the supplying tank.'
                                        : null),
                                const SizedBox(height: AppSpacing.sm),
                                _meterField(),
                              ],
                              if (error != null) ...[
                                const SizedBox(height: AppSpacing.sm),
                                Text(error!,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error))
                              ],
                            ])))),
            actions: [
              TextButton(
                  onPressed: saving ? null : close,
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: saving ? null : save,
                  child: Text(saving
                      ? 'Saving…'
                      : editing
                          ? 'Save pump'
                          : 'Save pump')),
            ]));
  }
}
