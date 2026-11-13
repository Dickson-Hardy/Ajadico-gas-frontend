import 'package:flutter/material.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';

class TankConnectionsDialog extends StatefulWidget {
  const TankConnectionsDialog({super.key, required this.state});
  final StationAppState state;
  static Future<bool?> show(BuildContext context, StationAppState state) {
    if (!state.currentUser.isActive ||
        !{UserRole.manager, UserRole.director}.contains(state.currentUser.role))
      return Future.value(false);
    return showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => Dialog(
            insetPadding: const EdgeInsets.all(16),
            child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 640, maxHeight: 820),
                child: TankConnectionsDialog(state: state))));
  }

  @override
  State<TankConnectionsDialog> createState() => _TankConnectionsDialogState();
}

class _TankConnectionsDialogState extends State<TankConnectionsDialog> {
  final name = TextEditingController();
  String? product, existingGroup, activeTank, error;
  final selectedTanks = <String>{}, selectedMeters = <String>{};
  bool saving = false, dirty = false;
  List<String> get products =>
      widget.state.tanks.map((t) => t.product).toSet().toList()..sort();
  List<LiveTankStock> get tanks =>
      widget.state.tanks.where((t) => t.product == product).toList();
  @override
  void initState() {
    super.initState();
    product = products.firstOrNull;
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void chooseGroup(String? group) {
    existingGroup = group;
    name.text = group ?? '';
    selectedTanks.clear();
    selectedMeters.clear();
    activeTank = null;
    if (group != null) {
      selectedTanks.addAll(tanks
          .where((t) => t.isInterlocked && t.connectionName == group)
          .map((t) => t.code));
      final meters = widget.state.nozzles.where((n) =>
          n.productName == product && selectedTanks.contains(n.tankCode));
      selectedMeters.addAll(meters.map((n) => n.id));
      final sources = meters.map((n) => n.tankCode).toSet();
      activeTank = sources.length == 1 ? sources.single : null;
    }
    dirty = false;
    error = null;
  }

  Future<void> close() async {
    if (saving) return;
    if (dirty) {
      final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Discard connection changes?'),
                  content: const Text('These changes have not been saved.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Keep editing')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Discard')),
                  ]));
      if (discard != true) return;
    }
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> save() async {
    if (saving) return;
    if (name.text.trim().isEmpty ||
        name.text.trim().length > 80 ||
        selectedTanks.length < 2 ||
        selectedMeters.isEmpty ||
        activeTank == null ||
        !selectedTanks.contains(activeTank)) {
      setState(() => error =
          'Name the connection, choose at least two tanks, select pumps and choose one supplying tank.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final saved = await widget.state.configureTankConnection(
        product: product!,
        name: name.text,
        tankCodes: selectedTanks.toList(),
        nozzleIds: selectedMeters.toList(),
        activeTank: activeTank!);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      saving = false;
      error =
          'Not saved. Connect to the server, include every pump using these tanks, and configure connections between shifts. During a shift, use Switch supplying tank.';
    });
  }

  Future<void> release() async {
    if (saving || dirty || existingGroup == null) return;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Remove this tank connection?'),
                content: const Text(
                    'Pumps will stay mapped to their current supplying tank. You can then configure a different connection. Do this between shifts.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Back')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Remove connection'))
                ]));
    if (confirmed != true || !mounted) return;
    setState(() {
      saving = true;
      error = null;
    });
    final saved =
        await widget.state.releaseTankConnection(product!, existingGroup!);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      saving = false;
      error =
          'Not removed. Connect to the server and finish any open shift first.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.state.currentUser.isActive ||
        !{UserRole.manager, UserRole.director}
            .contains(widget.state.currentUser.role)) {
      return const Padding(
          padding: EdgeInsets.all(24),
          child: Text(
              'Only authorised managers and directors can configure tank connections.'));
    }
    final groups = tanks
        .where((t) => t.isInterlocked)
        .map((t) => t.connectionName)
        .toSet()
        .toList()
      ..sort();
    final meters =
        widget.state.nozzles.where((n) => n.productName == product).toList();
    return PopScope(
        canPop: !saving && !dirty,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) close();
        },
        child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Tank connections',
                      style:
                          TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  const Text(
                      'Connect tanks of the same product to one or more pumps. Only one tank supplies the pumps at a time. Configure connections between shifts.'),
                  if (existingGroup != null && activeTank != null && !dirty)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                            'Currently supplying: tank $activeTank · ${selectedMeters.length} pump(s)',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w700))),
                  const SizedBox(height: 16),
                  Expanded(
                      child: ListView(children: [
                    DropdownButtonFormField<String>(
                        key: ValueKey('connection-product-$product'),
                        initialValue: product,
                        decoration: const InputDecoration(labelText: 'Product'),
                        isExpanded: true,
                        items: products
                            .map((p) =>
                                DropdownMenuItem(value: p, child: Text(p)))
                            .toList(),
                        onChanged: saving || dirty
                            ? null
                            : (value) => setState(() {
                                  product = value;
                                  chooseGroup(null);
                                })),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                        key: ValueKey(
                            'connection-existing-$product-$existingGroup'),
                        initialValue: existingGroup ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Connection to configure'),
                        items: [
                          const DropdownMenuItem(
                              value: '', child: Text('New connection')),
                          ...groups.map(
                              (g) => DropdownMenuItem(value: g, child: Text(g)))
                        ],
                        onChanged: saving || dirty
                            ? null
                            : (g) => setState(
                                () => chooseGroup(g == '' ? null : g))),
                    const SizedBox(height: 16),
                    TextField(
                        controller: name,
                        enabled: !saving,
                        maxLength: 80,
                        decoration: const InputDecoration(
                            labelText: 'Connection name',
                            hintText: 'e.g. AGO north pumps'),
                        onChanged: (_) => setState(() {
                              dirty = true;
                              error = null;
                            })),
                    const Text('Connected tanks',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w600)),
                    if (tanks.length < 2)
                      const Text(
                          'Add at least two tanks for this product in station setup.'),
                    ...tanks.map((t) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Tank ${t.code} · ${t.product}'),
                        subtitle: Text(t.isInterlocked
                            ? t.connectionName
                            : 'Independent tank'),
                        value: selectedTanks.contains(t.code),
                        onChanged: saving
                            ? null
                            : (checked) => setState(() {
                                  dirty = true;
                                  final ids = meters
                                      .where((n) => n.tankCode == t.code)
                                      .map((n) => n.id);
                                  if (checked == true) {
                                    selectedTanks.add(t.code);
                                    selectedMeters.addAll(ids);
                                  } else {
                                    selectedTanks.remove(t.code);
                                    selectedMeters.removeAll(ids);
                                    if (activeTank == t.code) activeTank = null;
                                  }
                                }))),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                        key: ValueKey(
                            'connection-active-${selectedTanks.join(',')}-$activeTank'),
                        initialValue: activeTank,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Supplying tank (one at a time)'),
                        items: selectedTanks
                            .map((c) => DropdownMenuItem(
                                value: c, child: Text('Tank $c')))
                            .toList(),
                        onChanged: saving
                            ? null
                            : (v) => setState(() {
                                  activeTank = v;
                                  dirty = true;
                                })),
                    const SizedBox(height: 20),
                    const Text('Pumps / meters using this connection',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w600)),
                    ...meters.map((n) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(n.label),
                        subtitle:
                            Text('Currently supplied by tank ${n.tankCode}'),
                        value: selectedMeters.contains(n.id),
                        onChanged: saving || n.id.isEmpty
                            ? null
                            : (v) => setState(() {
                                  dirty = true;
                                  if (v == true) {
                                    selectedMeters.add(n.id);
                                  } else {
                                    selectedMeters.remove(n.id);
                                  }
                                }))),
                    if (meters.isEmpty)
                      const Text(
                          'Add pumps for this product in station setup.'),
                    if (error != null)
                      Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error))),
                    if (dirty)
                      const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                              'Save or discard your changes before choosing another product or connection.')),
                  ])),
                  const SizedBox(height: 16),
                  if (existingGroup != null)
                    TextButton(
                        onPressed: saving || dirty ? null : release,
                        child: const Text('Remove connection')),
                  FilledButton(
                      onPressed: saving ? null : save,
                      child: Text(saving ? 'Saving…' : 'Save tank connection')),
                  TextButton(
                      onPressed: saving ? null : close,
                      child: const Text('Back')),
                ])));
  }
}
