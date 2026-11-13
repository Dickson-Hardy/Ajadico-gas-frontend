import 'tank_connections_dialog.dart';
import '../../models/user_profile.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/status_chip.dart';
import '../../state/station_app_state.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/network/supabase_repository.dart';

/// Responsive workflow for recording an Interlocked Manifold Tank Switchover (BRD §3.1, §7)
/// Accessible by: Branch Manager & Director / Central Admin
class TankChangeoverDialog extends StatefulWidget {
  final StationAppState state;

  const TankChangeoverDialog({
    super.key,
    required this.state,
  });

  static Future<bool?> show(BuildContext context, StationAppState state) {
    final isDesktop = MediaQuery.of(context).size.width >= 650;
    final surface = Theme.of(context).colorScheme.surface;
    if (isDesktop) {
      return showDialog<bool>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680, maxHeight: 850),
            child: TankChangeoverDialog(state: state),
          ),
        ),
      );
    }
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => TankChangeoverDialog(state: state),
    );
  }

  @override
  State<TankChangeoverDialog> createState() => _TankChangeoverDialogState();
}

class _TankChangeoverDialogState extends State<TankChangeoverDialog> {
  final _requestId = SupabaseRepository.instance.generateUuid();
  String _selectedProduct = '';
  String? _selectedGroup;
  List<String> get _groups => widget.state.tanks
      .where((t) => t.isInterlocked && t.product == _selectedProduct)
      .map((t) => t.connectionName)
      .toSet()
      .toList()
    ..sort();
  String? _fromTank;
  String? _toTank;

  List<String> get _availableProducts => widget.state.tanks
      .where((t) => t.isInterlocked)
      .map((t) => t.product)
      .toSet()
      .toList();

  final Map<int, TextEditingController> _meterControllers = {};
  final TextEditingController _fromTankDipController = TextEditingController();
  final TextEditingController _toTankDipController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  bool _isSubmitting = false;
  String? _errorMessage;

  final List<String> _quickJustifications = [
    'Low stock on active tank',
    'Scheduled tank rotation',
    'Tank cleaning / maintenance',
    'Calibration / dip verification',
  ];

  @override
  void initState() {
    super.initState();
    _initSelection();
  }

  void _switchProduct(String product) {
    if (_isSubmitting || product == _selectedProduct) return;
    setState(() {
      for (final c in _meterControllers.values) {
        c.dispose();
      }
      _meterControllers.clear();
      _selectedProduct = product;
      _selectedGroup = null;
      _errorMessage = null;
      _initSelection();
    });
  }

  void _initSelection() {
    if (!_availableProducts.contains(_selectedProduct))
      _selectedProduct = _availableProducts.firstOrNull ?? '';
    if (!_groups.contains(_selectedGroup)) _selectedGroup = _groups.firstOrNull;
    final interlocked = widget.state.tanks
        .where((t) =>
            t.isInterlocked &&
            t.product == _selectedProduct &&
            t.connectionName == _selectedGroup)
        .toList();
    final activeCodes = widget.state.nozzles
        .where((n) =>
            n.productName == _selectedProduct &&
            interlocked.any((t) => t.code == n.tankCode))
        .map((n) => n.tankCode)
        .toSet();
    _fromTank = activeCodes.length == 1
        ? activeCodes.single
        : interlocked.where((t) => t.isActiveSupply).firstOrNull?.code;
    _toTank = interlocked.where((t) => t.code != _fromTank).firstOrNull?.code;

    if (widget.state.tanks.isNotEmpty) {
      _fromTankDipController.text = (widget.state.tanks
              .firstWhere((t) => t.code == _fromTank,
                  orElse: () => widget.state.tanks[0])
              .physicalDip)
          .toStringAsFixed(0);
      _toTankDipController.text = (widget.state.tanks
              .firstWhere((t) => t.code == _toTank,
                  orElse: () => widget.state.tanks[0])
              .physicalDip)
          .toStringAsFixed(0);
    }

    final affected = widget.state.nozzles
        .where(
            (n) => n.productName == _selectedProduct && n.tankCode == _fromTank)
        .toList();
    for (final n in affected) {
      _meterControllers[n.nozzleNumber] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final c in _meterControllers.values) {
      c.dispose();
    }
    _fromTankDipController.dispose();
    _toTankDipController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _handleConfirm() async {
    if (_isSubmitting) return;
    if (_fromTank == null || _toTank == null || _fromTank == _toTank) {
      setState(() =>
          _errorMessage = 'Choose two different tanks in the same connection.');
      return;
    }

    final affected = widget.state.nozzles
        .where(
            (n) => n.productName == _selectedProduct && n.tankCode == _fromTank)
        .toList();
    if (affected.isEmpty) {
      setState(() => _errorMessage =
          'No pumps use this supplying tank. Configure the tank connection first.');
      return;
    }
    final Map<String, double> switchReadings = {};

    for (final n in affected) {
      final text = _meterControllers[n.nozzleNumber]?.text.trim() ?? '';
      final reading = double.tryParse(text.replaceAll(',', ''));
      if (reading == null || !reading.isFinite) {
        setState(() => _errorMessage =
            '${n.label}: enter a valid meter reading for the transition point.');
        return;
      }
      if (reading < n.openingReading) {
        setState(() => _errorMessage =
            '${n.label} meter reading cannot be less than opening (${n.openingReading.toStringAsFixed(1)} L).');
        return;
      }
      if (n.id.isEmpty) {
        setState(() => _errorMessage =
            'Pump identity is unavailable. Refresh station equipment.');
        return;
      }
      switchReadings[n.id] = reading;
    }

    if (_fromTankDipController.text.trim().isEmpty ||
        _toTankDipController.text.trim().isEmpty) {
      setState(() => _errorMessage =
          'Record the physical dip rod readings for both tanks before authorizing the switch.');
      return;
    }
    final fromDip =
        double.tryParse(_fromTankDipController.text.replaceAll(',', '').trim());
    final toDip =
        double.tryParse(_toTankDipController.text.replaceAll(',', '').trim());
    if (fromDip == null ||
        toDip == null ||
        !fromDip.isFinite ||
        !toDip.isFinite ||
        fromDip < 0 ||
        toDip < 0) {
      setState(() =>
          _errorMessage = 'Enter valid numeric dip readings for both tanks.');
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.alt_route, color: AppColors.warn),
            SizedBox(width: AppSpacing.xs),
            Expanded(child: Text('Confirm Manifold Switch')),
          ],
        ),
        content: Text(
          'Switching manifold supply from Tank $_fromTank to Tank $_toTank for ${affected.length} pump(s).\n\nAll fuel dispensed up to the switch meter readings will be charged to Tank $_fromTank. Subsequent dispensing will immediately draw from Tank $_toTank.\n\nDo you want to proceed?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Review Again'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(0, 48),
            ),
            child: const Text('Authorize Switch'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final success = await widget.state.executeTankChangeover(
      requestId: _requestId,
      productCode: _selectedProduct,
      fromTankCode: _fromTank!,
      toTankCode: _toTank!,
      switchReadings: switchReadings,
      fromTankDip: fromDip,
      toTankDip: toDip,
      notes: _notesController.text.trim().isEmpty
          ? 'Operational manifold switchover'
          : _notesController.text.trim(),
    );

    if (mounted) {
      setState(() => _isSubmitting = false);
      if (success) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.ok,
            content: Text(
                'Manifold Changeover Applied: Pumps now drawing from Tank $_toTank.'),
          ),
        );
      } else {
        setState(() => _errorMessage =
            'Changeover was not confirmed. Keep this form open and retry to confirm the same operation.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.state.currentUser.isActive ||
        !{UserRole.manager, UserRole.director}
            .contains(widget.state.currentUser.role)) {
      return const Padding(
          padding: EdgeInsets.all(24),
          child: Text(
              'Only authorised managers and directors can switch supplying tanks.'));
    }
    final affected = widget.state.nozzles
        .where(
            (n) => n.productName == _selectedProduct && n.tankCode == _fromTank)
        .toList();
    final mediaQuery = MediaQuery.of(context);

    final fromTankObj =
        widget.state.tanks.where((t) => t.code == _fromTank).firstOrNull;
    final toTankObj =
        widget.state.tanks.where((t) => t.code == _toTank).firstOrNull;

    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final neutralSurface = dark ? AppColors.darkInput : AppColors.background;
    final neutralLine = dark ? AppColors.darkLine : AppColors.line;
    final tileSurface = dark ? AppColors.darkCard : AppColors.card;
    final mutedColor = scheme.onSurfaceVariant;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: mediaQuery.viewInsets.bottom + 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.xs),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: AppRadii.cardRadius,
                ),
                child: Icon(Icons.alt_route,
                    color: Theme.of(context).colorScheme.onPrimary, size: 20),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Switch supplying tank',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Interlocked UST Operation · ${widget.state.currentUser.displayName}',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Close changeover',
                onPressed: _isSubmitting ? null : () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          if (_errorMessage != null)
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: dark ? AppColors.darkBadSurface : AppColors.badSurface,
                borderRadius: AppRadii.cardRadius,
                border: Border.all(
                    color: dark ? AppColors.darkBadInk : AppColors.bad),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline,
                      color: dark ? AppColors.darkBadInk : AppColors.bad,
                      size: 20),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                          color: dark ? AppColors.darkBadInk : AppColors.bad,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          if (_fromTank != null && _fromTank == _toTank)
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: dark ? AppColors.darkWarnSurface : AppColors.warnSurface,
                borderRadius: AppRadii.cardRadius,
                border: Border.all(
                    color: dark ? AppColors.darkWarnInk : AppColors.warn),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      color: dark ? AppColors.darkWarnInk : AppColors.warn,
                      size: 20),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Choose a connection with at least two tanks of the same product.',
                      style: TextStyle(
                          color:
                              dark ? AppColors.darkWarnInk : AppColors.warnInk,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: ListView(
              children: [
                OutlinedButton.icon(
                    onPressed: _isSubmitting
                        ? null
                        : () async {
                            final saved = await TankConnectionsDialog.show(
                                context, widget.state);
                            if (mounted && saved == true)
                              setState(() {
                                for (final c in _meterControllers.values) {
                                  c.dispose();
                                }
                                _meterControllers.clear();
                                _initSelection();
                              });
                          },
                    icon: const Icon(Icons.account_tree_outlined),
                    label: const Text('Tank connections')),
                const SizedBox(height: 16),
                if (_groups.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                      key: ValueKey(
                          'switch-group-$_selectedProduct-$_selectedGroup'),
                      initialValue: _selectedGroup,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Connection group'),
                      items: _groups
                          .map(
                              (g) => DropdownMenuItem(value: g, child: Text(g)))
                          .toList(),
                      onChanged: _isSubmitting
                          ? null
                          : (g) => setState(() {
                                for (final c in _meterControllers.values) {
                                  c.dispose();
                                }
                                _meterControllers.clear();
                                _selectedGroup = g;
                                _initSelection();
                              })),
                  const SizedBox(height: 16),
                ],
                if (_toTank != null) ...[
                  DropdownButtonFormField<String>(
                      key: ValueKey('switch-target-$_selectedGroup-$_toTank'),
                      initialValue: _toTank,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Switch supply to'),
                      items: widget.state.tanks
                          .where((t) =>
                              t.isInterlocked &&
                              t.product == _selectedProduct &&
                              t.connectionName == _selectedGroup &&
                              t.code != _fromTank)
                          .map((t) => DropdownMenuItem(
                              value: t.code, child: Text('Tank ${t.code}')))
                          .toList(),
                      onChanged: _isSubmitting
                          ? null
                          : (code) => setState(() {
                                _toTank = code;
                                _toTankDipController.text = widget.state.tanks
                                    .where((t) => t.code == code)
                                    .first
                                    .physicalDip
                                    .toStringAsFixed(0);
                              })),
                  const SizedBox(height: 16),
                ],
                // 1. Manifold Direction Card
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: neutralSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: neutralLine),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Product:',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: mutedColor),
                          ),
                          StatusChip(
                            label: _selectedProduct.isEmpty
                                ? 'Choose a product'
                                : _selectedProduct,
                            type: ChipType.warn,
                          ),
                        ],
                      ),
                      if (_availableProducts.length > 1) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _availableProducts.map((p) {
                            final selected = p == _selectedProduct;
                            return ChoiceChip(
                              label: Text(p),
                              selected: selected,
                              onSelected: _isSubmitting
                                  ? null
                                  : (_) => _switchProduct(p),
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isNarrow = constraints.maxWidth < 450;
                          final fromCard = Container(
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: tileSurface,
                              borderRadius: AppRadii.cardRadius,
                              border: Border.all(
                                  color:
                                      dark ? AppColors.darkOkInk : AppColors.ok,
                                  width: 2),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.check_circle,
                                        color: dark
                                            ? AppColors.darkOkInk
                                            : AppColors.ok,
                                        size: 16),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Tank $_fromTank (Outgoing)',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: scheme.onSurface),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Current Dip: ${CurrencyFormatter.formatLitres(fromTankObj?.physicalDip ?? 0)}',
                                  style: TextStyle(
                                      fontSize: 12, color: mutedColor),
                                ),
                              ],
                            ),
                          );

                          final toCard = Container(
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: tileSurface,
                              borderRadius: AppRadii.cardRadius,
                              border:
                                  Border.all(color: scheme.primary, width: 2),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.swap_horiz,
                                        color: scheme.primary, size: 16),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Tank $_toTank (Incoming)',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: scheme.onSurface),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Current Dip: ${CurrencyFormatter.formatLitres(toTankObj?.physicalDip ?? 0)}',
                                  style: TextStyle(
                                      fontSize: 12, color: mutedColor),
                                ),
                              ],
                            ),
                          );

                          if (isNarrow) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                fromCard,
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  child: Center(
                                    child: Icon(Icons.arrow_downward,
                                        color: mutedColor),
                                  ),
                                ),
                                toCard,
                              ],
                            );
                          }

                          return Row(
                            children: [
                              Expanded(child: fromCard),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                child: Icon(Icons.arrow_forward,
                                    color: mutedColor),
                              ),
                              Expanded(child: toCard),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),

                // 2. Affected Nozzle Transition Meter Readings
                Text(
                  '1. Transition Meter Readings',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface),
                ),
                const SizedBox(height: 4),
                Text(
                  'Record pump meter readings at the physical valve changeover moment. Dispensed litres up to this reading are booked to the outgoing tank.',
                  style: TextStyle(fontSize: 12, color: mutedColor),
                ),
                const SizedBox(height: AppSpacing.sm),

                if (affected.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: neutralSurface,
                      borderRadius: AppRadii.cardRadius,
                    ),
                    child: Text(
                        'No pumps are currently mapped to the active source tank.',
                        style: TextStyle(color: mutedColor)),
                  )
                else
                  ...affected.map((n) {
                    final controller = _meterControllers[n.nozzleNumber];
                    final currentVal =
                        double.tryParse(controller?.text.trim() ?? '') ??
                            n.openingReading;
                    final drawn = (currentVal >= n.openingReading)
                        ? (currentVal - n.openingReading)
                        : 0.0;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: tileSurface,
                        borderRadius: AppRadii.cardRadius,
                        border: Border.all(color: neutralLine),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: AppRadii.controlRadius,
                                ),
                                child: Text(
                                  n.label,
                                  style: TextStyle(
                                      color: scheme.onPrimary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12),
                                ),
                              ),
                              Text(
                                'Shift Opening: ${CurrencyFormatter.formatLitres(n.openingReading)}',
                                style:
                                    TextStyle(fontSize: 12, color: mutedColor),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: controller,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: 'Transition Switch Meter Reading',
                              suffixText: 'Litres',
                              border: const OutlineInputBorder(),
                              helperText:
                                  'Drawn from Tank $_fromTank: ${CurrencyFormatter.formatLitres(drawn)}',
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                const SizedBox(height: AppSpacing.md),

                // 3. Physical Dip Rod Verification
                Text(
                  '2. Physical Dip Rod Verification (Litres)',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface),
                ),
                const SizedBox(height: 4),
                Text(
                  'Dip both tanks immediately before and after operating manifold valves to verify inventory levels.',
                  style: TextStyle(fontSize: 12, color: mutedColor),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 450;
                    final fromField = TextField(
                      controller: _fromTankDipController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Tank $_fromTank Closing Dip',
                        suffixText: 'L',
                        border: const OutlineInputBorder(),
                      ),
                    );
                    final toField = TextField(
                      controller: _toTankDipController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Tank $_toTank Opening Dip',
                        suffixText: 'L',
                        border: const OutlineInputBorder(),
                      ),
                    );
                    if (isNarrow) {
                      return Column(
                        children: [
                          fromField,
                          const SizedBox(height: AppSpacing.sm),
                          toField,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: fromField),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: toField),
                      ],
                    );
                  },
                ),

                const SizedBox(height: AppSpacing.md),

                // 4. Operational Justification / Reason
                Text(
                  '3. Operational Justification / Reason',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _quickJustifications.map((reason) {
                    final isSelected = _notesController.text.trim() == reason;
                    return ActionChip(
                      label: Text(reason),
                      backgroundColor: dark ? AppColors.darkInput : null,
                      side: BorderSide(
                        color: isSelected ? scheme.primary : neutralLine,
                      ),
                      onPressed: () {
                        setState(() {
                          final current = _notesController.text.trim();
                          if (current.isEmpty) {
                            _notesController.text = reason;
                          } else if (current == reason) {
                            return;
                          } else if (_quickJustifications.contains(current)) {
                            _notesController.text = reason;
                          } else {
                            _notesController.text = '$current, $reason';
                          }
                          _notesController.selection = TextSelection.collapsed(
                              offset: _notesController.text.length);
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    hintText:
                        'Describe the operational reason for switching supply tanks.',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),

                const SizedBox(height: AppSpacing.md),

                // 5. Audit & Compliance Notice
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color:
                        dark ? AppColors.darkInput : AppColors.lightBackground,
                    borderRadius: AppRadii.cardRadius,
                    border: Border.all(color: neutralLine),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.verified_user_outlined,
                          size: 18,
                          color: dark ? AppColors.darkBankInk : AppColors.bank),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          'Authorized by ${widget.state.currentUser.displayName} (${widget.state.currentUser.role.name}). This switch will re-route active forecourt dispensing and log an immutable audit event.',
                          style: TextStyle(
                              fontSize: 12,
                              color:
                                  dark ? AppColors.darkMuted : AppColors.slate),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.xl),

                // Submit Button
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: scheme.primary,
                    foregroundColor: scheme.onPrimary,
                    disabledForegroundColor:
                        scheme.onPrimary.withValues(alpha: 0.6),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.cardRadius),
                  ),
                  onPressed: _isSubmitting || _fromTank == _toTank
                      ? null
                      : _handleConfirm,
                  child: _isSubmitting
                      ? SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              color: scheme.onPrimary, strokeWidth: 2),
                        )
                      : Text(
                          'Authorize & Apply Switch to Tank $_toTank',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: _fromTank == _toTank
                                ? scheme.onPrimary.withValues(alpha: 0.6)
                                : scheme.onPrimary,
                          ),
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
