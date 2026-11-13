import '../../core/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/network/supabase_repository.dart';
import '../../core/utils/business_day.dart';
import '../../state/station_app_state.dart';

class PumpAssignmentsScreen extends StatefulWidget {
  const PumpAssignmentsScreen(
      {super.key, required this.onBack, this.loader, this.saver});
  final Future<Map<String, dynamic>?> Function(String, String, String)? loader;
  final Future<bool> Function(String, String, List<String>, String, String)?
      saver;
  final VoidCallback onBack;
  @override
  State<PumpAssignmentsScreen> createState() => _PumpAssignmentsScreenState();
}

class _PumpAssignmentsScreenState extends State<PumpAssignmentsScreen> {
  final state = StationAppState.instance;
  Map<String, dynamic>? data;
  String? staff, error;
  String slot = BusinessDay.lagos(DateTime.now()).hour < 14
      ? 'morning'
      : 'afternoon_evening';
  DateTime day = BusinessDay.lagos(DateTime.now());
  final Set<String> selected = {};
  bool loading = true, saving = false;
  int generation = 0;
  String get dayKey =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
  List<Map> get assignments =>
      (data?['assignments'] as List? ?? []).cast<Map>();
  bool get isCurrentSlot =>
      dayKey == BusinessDay.key(DateTime.now()) &&
      slot ==
          (BusinessDay.lagos(DateTime.now()).hour < 14
              ? 'morning'
              : 'afternoon_evening');
  bool get started => assignments.any((a) =>
      a['attendant_id'] == staff &&
      a['business_date'] == dayKey &&
      a['shift_type'] == slot &&
      a['status'] != 'assigned');
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final request = ++generation,
        actor = state.currentUser.id,
        station = state.currentStationId;
    setState(() {
      loading = true;
      error = null;
    });
    final result = await (widget.loader?.call(station, dayKey, slot) ??
        SupabaseRepository.instance
            .fetchShiftAssignmentOptions(station, dayKey, slot));
    if (!mounted ||
        request != generation ||
        actor != state.currentUser.id ||
        station != state.currentStationId) return;
    setState(() {
      data = result;
      loading = false;
      if (result == null)
        error = 'Could not load assignments. Connect and retry.';
      if (!(data?['staff'] as List? ?? []).any((p) => p['id'] == staff))
        staff = null;
      selectExisting();
    });
  }

  void selectExisting() {
    selected
      ..clear()
      ..addAll(assignments
          .where((a) =>
              a['attendant_id'] == staff &&
              a['business_date'] == dayKey &&
              a['shift_type'] == slot)
          .map((a) => a['pump_id'] as String));
  }

  Future<void> save() async {
    if (staff == null || selected.isEmpty || started) return;
    setState(() {
      saving = true;
      error = null;
    });
    final station = state.currentStationId, actor = state.currentUser.id;
    try {
      final ok = await (widget.saver
              ?.call(station, staff!, selected.toList(), dayKey, slot) ??
          SupabaseRepository.instance.assignShiftPumps(
              stationId: station,
              attendantId: staff!,
              pumpIds: selected.toList(),
              day: dayKey,
              shiftType: slot));
      if (!mounted ||
          station != state.currentStationId ||
          actor != state.currentUser.id) return;
      if (!ok) {
        setState(() => error =
            'Connect to save this assignment. No change has been confirmed.');
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Pumps assigned. The attendant can start this shift from My shift.')));
      await load();
    } on PostgrestException catch (e) {
      if (mounted)
        setState(() => error = e.code == 'P0001'
            ? e.message
            : 'You cannot save this assignment. Check the station and your access.');
    } catch (_) {
      if (mounted) setState(() => error = 'Could not save. Connect and retry.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> cancel() async {
    final allocation = assignments
        .where((a) =>
            a['attendant_id'] == staff &&
            a['business_date'] == dayKey &&
            a['shift_type'] == slot &&
            a['status'] == 'assigned')
        .firstOrNull;
    if (allocation == null) return;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Remove this planned assignment?'),
                content: const Text(
                    'The attendant will wait for a new pump assignment. This does not change a shift that has already started.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Keep assignment')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Remove assignment'))
                ]));
    if (confirmed != true || !mounted) return;
    setState(() => saving = true);
    try {
      final ok = await SupabaseRepository.instance
          .cancelShiftAssignment(allocation['shift_id'] as String);
      if (mounted) {
        if (ok) {
          await load();
        } else {
          setState(() =>
              error = 'Could not remove this assignment. Connect and retry.');
        }
      }
    } catch (_) {
      if (mounted)
        setState(() => error =
            'Could not remove this assignment. Check whether the shift has started.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffList = (data?['staff'] as List? ?? []).cast<Map>();
    final pumps = (data?['pumps'] as List? ?? []).cast<Map>();
    return Scaffold(
        appBar: WorkspaceAppBar(
            context: context,
            leading: IconButton(
                tooltip: 'Back',
                onPressed: saving ? null : widget.onBack,
                icon: const Icon(Icons.arrow_back)),
            title: const Text('Assign shift pumps')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text(state.currentStationName,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('Choose who will use each pump',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text(
              'Assign one or more pumps before the attendant starts. A pump becomes available after the previous attendant submits closing readings and handover. Cashier verification can follow later.'),
          const SizedBox(height: 20),
          OutlinedButton.icon(
              onPressed: saving || loading
                  ? null
                  : () async {
                      final now = BusinessDay.lagos(DateTime.now());
                      final first = DateTime(now.year, now.month, now.day);
                      final value = await showDatePicker(
                          context: context,
                          initialDate: day.isBefore(first)
                              ? first
                              : DateTime(day.year, day.month, day.day),
                          firstDate: first,
                          lastDate: first.add(const Duration(days: 7)));
                      if (value != null && mounted) {
                        setState(() => day = value);
                        load();
                      }
                    },
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(dayKey)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
              initialValue: slot,
              decoration: const InputDecoration(labelText: 'Shift'),
              items: const [
                DropdownMenuItem(value: 'morning', child: Text('Morning')),
                DropdownMenuItem(
                    value: 'afternoon_evening',
                    child: Text('Afternoon / evening'))
              ],
              onChanged: saving || loading
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => slot = value);
                        load();
                      }
                    }),
          const SizedBox(height: 16),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (data != null) ...[
            DropdownButtonFormField<String>(
                key: ValueKey(
                    'attendant-$staff-${staffList.map((p) => p['id']).join(',')}'),
                initialValue:
                    staffList.any((p) => p['id'] == staff) ? staff : null,
                decoration: const InputDecoration(labelText: 'Attendant'),
                items: staffList
                    .map((p) => DropdownMenuItem(
                        value: p['id'] as String,
                        child: Text(p['name'] as String)))
                    .toList(),
                onChanged: saving
                    ? null
                    : (value) => setState(() {
                          staff = value;
                          selectExisting();
                        })),
            if (staffList.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                      'Add an active attendant to this station before assigning pumps.')),
            const SizedBox(height: 16),
            if (started)
              const Text(
                  'This shift has started. Its pump assignment is locked to protect the meter records.'),
            if (pumps.isEmpty)
              const Text(
                  'Add pumps and their starting meter readings in station setup first.'),
            for (final pump in pumps)
              Builder(builder: (context) {
                final other = assignments
                    .where((a) =>
                        a['pump_id'] == pump['id'] &&
                        a['attendant_id'] != staff &&
                        ((a['business_date'] == dayKey &&
                                a['shift_type'] == slot) ||
                            (a['status'] == 'open' && isCurrentSlot)))
                    .firstOrNull;
                return Card(
                    child: CheckboxListTile(
                        title: Text('${pump['name']} · ${pump['product']}'),
                        subtitle: Text(other != null
                            ? 'Assigned to ${other['attendant_name']}'
                            : 'Latest meter: ${pump['meter']} L'),
                        value: selected.contains(pump['id']),
                        onChanged:
                            saving || started || staff == null || other != null
                                ? null
                                : (value) => setState(() {
                                      value == true
                                          ? selected.add(pump['id'] as String)
                                          : selected.remove(pump['id']);
                                    })));
              }),
            const SizedBox(height: 16),
            if (!started &&
                assignments.any((a) =>
                    a['attendant_id'] == staff &&
                    a['business_date'] == dayKey &&
                    a['shift_type'] == slot &&
                    a['status'] == 'assigned'))
              TextButton(
                  onPressed: saving ? null : cancel,
                  child: const Text('Remove planned assignment')),
            FilledButton.icon(
                onPressed:
                    saving || staff == null || selected.isEmpty || started
                        ? null
                        : save,
                icon: const Icon(Icons.assignment_ind_outlined),
                label: Text(saving
                    ? 'Saving…'
                    : 'Assign ${selected.length} pump${selected.length == 1 ? '' : 's'}')),
          ],
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            TextButton(
                onPressed: loading || saving ? null : load,
                child: const Text('Retry'))
          ],
        ]));
  }
}
