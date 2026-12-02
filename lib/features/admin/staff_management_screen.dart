import '../../core/widgets/workspace_app_bar.dart';
import '../../core/widgets/operational_layout.dart';
import '../../core/widgets/operational_form_scaffold.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/widgets/status_chip.dart';
import '../../core/widgets/operations_workspace.dart';
import '../../models/station.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

/// Staff & Attendant Management Screen (BRD v3 §2.1, §2.2, §2.3, §4.7)
///
/// Features:
/// Staff records are loaded from the configured database.
/// - Full Onboarding Fields: Name, Display Name, Role, Station, Phone,
///   Residential Address, Shortee / Guarantor Name, Shortee Phone & Address, and 4-digit PIN.
/// - Role Boundaries:
///   * Branch Manager & Director: Can onboard staff, reset tablet login PINs, and toggle active status.
///   * Director / Admin ONLY: Can view and set monthly base salary (`base_salary`).
///     Branch Managers see "Confidential (Corporate HQ)" with a padlock icon.
class StaffManagementScreen extends StatefulWidget {
  final VoidCallback onBack;

  const StaffManagementScreen({
    super.key,
    required this.onBack,
  });

  @override
  State<StaffManagementScreen> createState() => _StaffManagementScreenState();
}

class _StaffManagementScreenState extends State<StaffManagementScreen>
    with UnsavedWorkAware {
  final state = StationAppState.instance;

  String _searchQuery = '';
  final _searchController = TextEditingController();
  UserRole? _filterRole;
  String _filterStation = 'All';
  bool _isProcessing = false;
  bool _onboardDirty = false;

  @override
  bool get hasUnsavedWork => _onboardDirty || _isProcessing;

  List<Station> get _activeStations {
    if (state.stations.isNotEmpty) {
      return state.stations;
    }
    return [
      Station(
        id: 'current',
        code: state.currentStationCode,
        name: state.currentStationName,
      ),
    ];
  }

  @override
  void initState() {
    super.initState();
    ShellBackGuard.register(this);
    state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _searchController.dispose();
    ShellBackGuard.unregister(this);
    state.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  bool get _isDirector => state.currentUser.role == UserRole.director;

  List<UserProfile> get _filteredStaff {
    return state.staff.where((s) {
      if (_filterRole != null && s.role != _filterRole) return false;
      if (_filterStation != 'All' && !s.stationName.contains(_filterStation))
        return false;
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final matchesName = s.fullName.toLowerCase().contains(query);
        final matchesDisplay = s.displayName.toLowerCase().contains(query);
        final matchesPhone = s.phone?.toLowerCase().contains(query) ?? false;
        final matchesAddress =
            s.address?.toLowerCase().contains(query) ?? false;
        final matchesSurety =
            s.suretyName?.toLowerCase().contains(query) ?? false;
        final matchesSuretyPhone =
            s.suretyPhone?.toLowerCase().contains(query) ?? false;
        if (!matchesName &&
            !matchesDisplay &&
            !matchesPhone &&
            !matchesAddress &&
            !matchesSurety &&
            !matchesSuretyPhone) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  void _openStaffDetails(UserProfile staff) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Expanded(
                      child: Text('Staff profile',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w600))),
                  IconButton(
                      tooltip: 'Close profile',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close)),
                ]),
                const SizedBox(height: AppSpacing.sm),
                _buildStaffCard(staff),
              ]),
        ),
      ),
    );
  }

  Widget _staffActions(UserProfile staff) => PopupMenuButton<String>(
        tooltip: 'Actions for ${staff.fullName}',
        onSelected: (action) {
          switch (action) {
            case 'details':
              _openStaffDetails(staff);
              break;
            case 'cashier_access':
              _editCashierAccess(staff);
              break;
            case 'salary':
              _openEditSalaryDialog(staff);
              break;
            case 'pin':
              _openResetPinDialog(staff);
              break;
            case 'status':
              _toggleStaffStatus(staff);
              break;
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(value: 'details', child: Text('View profile')),
          if (_isDirector && staff.role == UserRole.manager)
            PopupMenuItem(
                value: 'cashier_access',
                enabled: !staff.isPendingSync && !_isProcessing,
                child: const Text('Cashier access')),
          if (_isDirector)
            const PopupMenuItem(
                value: 'salary', child: Text('Edit base salary')),
          // Access changes (PIN + activation) are a Corporate/Director duty.
          if (_isDirector)
            const PopupMenuItem(value: 'pin', child: Text('Reset PIN')),
          if (_isDirector)
            PopupMenuItem(
                value: 'status',
                child: Text(staff.isActive
                    ? 'Deactivate access'
                    : 'Reactivate access')),
        ],
        icon: const Icon(Icons.more_horiz, size: 20),
      );

  @override
  Widget build(BuildContext context) {
    final staffList = _filteredStaff;
    final colors = Theme.of(context).colorScheme;
    final activeCount = state.staff.where((s) => s.isActive).length;
    final attendantCount =
        state.staff.where((s) => s.role == UserRole.attendant).length;
    return OperationalFormScaffold(
      stationName: state.currentStationName,
      taskTitle: 'People and access',
      guidance: const [
        'Find a staff member or add someone to your team.',
        'Check their role and assigned station before granting access.',
        'Keep personal details, guarantor details and sign-in access up to date.'
      ],
      appBar: WorkspaceAppBar(
        context: context,
        automaticallyImplyLeading: false,
        leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onBack),
        title: const Text('People & access'),
        actions: [
          IconButton(
              tooltip: 'Add staff member',
              onPressed: _isProcessing ? null : _openOnboardStaffDialog,
              icon: const Icon(Icons.person_add_outlined)),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SingleChildScrollView(
        padding:
            EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 28),
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const OperationalPageHeader(
                        eyebrow: 'PEOPLE AND ACCESS',
                        title: 'Manage your team',
                        description:
                            'Manage staff details, station assignments and sign-in access.'),
                    LayoutBuilder(builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 800
                          ? 4
                          : constraints.maxWidth >= 300
                              ? 2
                              : 1;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 12) / columns;
                      final metrics = [
                        WorkspaceMetric(
                            label: 'Registered staff',
                            value: '${state.staff.length}',
                            detail: 'Profiles in the loaded directory'),
                        WorkspaceMetric(
                            label: 'Active access',
                            value: '$activeCount',
                            detail: 'Enabled staff accounts'),
                        WorkspaceMetric(
                            label: 'Pump attendants',
                            value: '$attendantCount',
                            detail: 'Forecourt staff'),
                        WorkspaceMetric(
                            label: 'Inactive access',
                            value: '${state.staff.length - activeCount}',
                            detail: 'Disabled staff accounts'),
                      ];
                      return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: metrics
                              .map((m) => SizedBox(width: width, child: m))
                              .toList());
                    }),
                    const SizedBox(height: AppSpacing.xl),
                    _buildArchitectureGuidanceCard(context, colors),
                    const SizedBox(height: AppSpacing.xl),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                          color: colors.surface,
                          border: Border.all(color: colors.outlineVariant),
                          borderRadius: AppRadii.cardRadius),
                      child: LayoutBuilder(builder: (context, constraints) {
                        final controls = [
                          SizedBox(
                              width: constraints.maxWidth < 700
                                  ? constraints.maxWidth
                                  : 320,
                              child: TextField(
                                controller: _searchController,
                                decoration: InputDecoration(
                                  prefixIcon:
                                      const Icon(Icons.search, size: 19),
                                  hintText: 'Search name, phone or guarantor',
                                  suffixIcon: _searchQuery.isEmpty
                                      ? null
                                      : IconButton(
                                          tooltip: 'Clear search',
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() => _searchQuery = '');
                                          },
                                          icon:
                                              const Icon(Icons.close, size: 17),
                                        ),
                                ),
                                onChanged: (value) =>
                                    setState(() => _searchQuery = value.trim()),
                              )),
                          SizedBox(
                              width: constraints.maxWidth < 460
                                  ? constraints.maxWidth
                                  : 180,
                              child: DropdownButtonFormField<UserRole?>(
                                isExpanded: true,
                                key: ValueKey(_filterRole),
                                initialValue: _filterRole,
                                decoration:
                                    const InputDecoration(labelText: 'Role'),
                                items: [
                                  const DropdownMenuItem<UserRole?>(
                                      value: null, child: Text('All roles')),
                                  ...UserRole.values.map((role) =>
                                      DropdownMenuItem<UserRole?>(
                                          value: role,
                                          child: Text(_roleLabel(role)))),
                                ],
                                onChanged: (role) =>
                                    setState(() => _filterRole = role),
                              )),
                          if (_isDirector)
                            SizedBox(
                                width: constraints.maxWidth < 460
                                    ? constraints.maxWidth
                                    : 210,
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey(_filterStation),
                                  initialValue: _activeStations
                                          .any((s) => s.name == _filterStation)
                                      ? _filterStation
                                      : 'All',
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Station'),
                                  items: [
                                    const DropdownMenuItem(
                                        value: 'All',
                                        child: Text('All stations')),
                                    ..._activeStations.map((s) =>
                                        DropdownMenuItem(
                                            value: s.name,
                                            child: Text(s.name,
                                                overflow:
                                                    TextOverflow.ellipsis))),
                                  ],
                                  onChanged: (value) => setState(
                                      () => _filterStation = value ?? 'All'),
                                )),
                          ElevatedButton.icon(
                              onPressed: _isProcessing
                                  ? null
                                  : _openOnboardStaffDialog,
                              icon: const Icon(Icons.add, size: 17),
                              label: const Text('Add staff member')),
                        ];
                        return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: controls);
                      }),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    WorkspaceSection(
                      title: 'Staff records',
                      subtitle: '${staffList.length} matching profiles',
                      child: staffList.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(36),
                              child: Column(children: [
                                Icon(Icons.people_outline,
                                    size: 32, color: colors.onSurfaceVariant),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                    state.staff.isEmpty
                                        ? 'Add your first staff member'
                                        : 'No matching staff',
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600)),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                    state.staff.isEmpty
                                        ? 'Create a profile with station assignment and sign-in access.'
                                        : 'Try another name, role or station.',
                                    textAlign: TextAlign.center,
                                    style:
                                        Theme.of(context).textTheme.bodySmall),
                                const SizedBox(height: AppSpacing.md),
                                if (state.staff.isEmpty)
                                  OutlinedButton(
                                      onPressed: _openOnboardStaffDialog,
                                      child: const Text('Add staff member'))
                                else
                                  TextButton(
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() {
                                          _searchQuery = '';
                                          _filterRole = null;
                                          _filterStation = 'All';
                                        });
                                      },
                                      child: const Text('Clear all filters')),
                              ]),
                            )
                          : LayoutBuilder(builder: (context, constraints) {
                              if (constraints.maxWidth < 700) {
                                return Column(children: [
                                  for (var i = 0;
                                      i < staffList.length;
                                      i++) ...[
                                    if (i > 0)
                                      Divider(
                                          height: 1,
                                          color: colors.outlineVariant),
                                    Material(
                                        type: MaterialType.transparency,
                                        child: ListTile(
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 18, vertical: 8),
                                          title: Text(staffList[i].fullName,
                                              style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600)),
                                          subtitle: Text(
                                              '${_roleLabel(staffList[i].role)} · ${staffList[i].isActive ? 'Active' : 'Inactive'}\n${staffList[i].stationName}',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      colors.onSurfaceVariant)),
                                          trailing: _staffActions(staffList[i]),
                                          onTap: () =>
                                              _openStaffDetails(staffList[i]),
                                        )),
                                  ],
                                ]);
                              }
                              return SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: DataTable(
                                    columns: [
                                      const DataColumn(label: Text('NAME')),
                                      const DataColumn(label: Text('ROLE')),
                                      const DataColumn(label: Text('STATION')),
                                      const DataColumn(label: Text('ACCESS')),
                                      if (_isDirector)
                                        const DataColumn(
                                            label: Text('BASE SALARY'),
                                            numeric: true),
                                      const DataColumn(label: Text('ACTIONS')),
                                    ],
                                    rows: staffList
                                        .map((staff) => DataRow(cells: [
                                              DataCell(
                                                  Text(staff.fullName,
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600)),
                                                  onTap: () =>
                                                      _openStaffDetails(staff)),
                                              DataCell(
                                                  Text(_roleLabel(staff.role))),
                                              DataCell(Text(staff.stationName)),
                                              DataCell(Wrap(
                                                  spacing: 6,
                                                  runSpacing: 4,
                                                  children: [
                                                    StatusChip(
                                                        label: staff.isActive
                                                            ? 'Active'
                                                            : 'Inactive',
                                                        type: staff.isActive
                                                            ? ChipType.ok
                                                            : ChipType.draft),
                                                    if (staff.isPendingSync)
                                                      const StatusChip(
                                                          label: 'Pending sync',
                                                          type: ChipType.warn),
                                                  ])),
                                              if (_isDirector)
                                                DataCell(Text(CurrencyFormatter
                                                    .formatNaira(
                                                        staff.baseSalary))),
                                              DataCell(_staffActions(staff)),
                                            ]))
                                        .toList(),
                                  ));
                            }),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ]),
            )),
      ),
    );
  }

  String _roleLabel(UserRole role) => switch (role) {
        UserRole.attendant => 'Attendant',
        UserRole.cashier => 'Cashier',
        UserRole.manager => 'Manager',
        UserRole.director => 'Director',
      };

  Widget _buildStaffCard(UserProfile staff) {
    final staffDark = Theme.of(context).brightness == Brightness.dark;
    final staffScheme = Theme.of(context).colorScheme;
    final roleColor = _getRoleColor(
        staff.role, Theme.of(context).brightness == Brightness.dark);

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: staff.isActive
              ? (staffDark ? AppColors.darkLine : AppColors.border)
              : (staffDark ? AppColors.darkLine : AppColors.border)
                  .withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 650;

            final infoSection = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Avatar with Role Indicator
                CircleAvatar(
                  radius: 26,
                  backgroundColor: roleColor.withValues(alpha: 0.15),
                  child: Text(
                    _getInitials(staff.fullName),
                    style: TextStyle(
                      color: roleColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                // Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              staff.fullName,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: staff.isActive
                                    ? staffScheme.onSurface
                                    : staffScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(
                              '(${staff.displayName})',
                              style: TextStyle(
                                  fontSize: 13,
                                  color: staffScheme.onSurfaceVariant),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          StatusChip(
                            label: staff.isActive ? 'Active' : 'Inactive',
                            type: staff.isActive ? ChipType.ok : ChipType.draft,
                          ),
                          if (staff.isPendingSync) ...[
                            const SizedBox(width: 6),
                            const StatusChip(
                                label: 'Pending sync', type: ChipType.warn),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: roleColor.withValues(alpha: 0.12),
                              borderRadius: AppRadii.controlRadius,
                            ),
                            child: Text(
                              staff.role.name.toUpperCase(),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: roleColor,
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.location_on_outlined,
                                  size: 14,
                                  color: staffScheme.onSurfaceVariant),
                              const SizedBox(width: 4),
                              Text(staff.stationName,
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: staffScheme.onSurfaceVariant)),
                            ],
                          ),
                          if (staff.phone != null && staff.phone!.isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.phone_outlined,
                                    size: 14,
                                    color: staffScheme.onSurfaceVariant),
                                const SizedBox(width: 4),
                                Text(staff.phone!,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: staffScheme.onSurfaceVariant)),
                              ],
                            ),
                        ],
                      ),

                      // Staff Residential Address
                      if (staff.address != null &&
                          staff.address!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.home_outlined,
                                size: 14, color: staffScheme.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                'Address: ${staff.address}',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: staffScheme.onSurfaceVariant),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],

                      // Assigned station & Forecourt Tablet PIN
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              borderRadius: AppRadii.badgeRadius,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.pin,
                                    size: 12,
                                    color: staffScheme.onSurfaceVariant),
                                SizedBox(width: 4),
                                Text(
                                  'Forecourt Tablet PIN: Configured',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: staffScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              borderRadius: AppRadii.badgeRadius,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.share_location,
                                    size: 12,
                                    color: staffScheme.onSurfaceVariant),
                                const SizedBox(width: 4),
                                Text(
                                  staff.role == UserRole.director
                                      ? 'Boundary: Enterprise HQ'
                                      : 'Station Boundary: Locked to ${staff.stationName}',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: staffScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      // Guarantor / Shortee Section
                      const SizedBox(height: AppSpacing.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: staffDark
                              ? AppColors.darkInput
                              : AppColors.lightBackground,
                          borderRadius: AppRadii.controlRadius,
                          border: Border.all(
                              color: staffDark
                                  ? AppColors.darkLine
                                  : AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.verified_user_outlined,
                                size: 15, color: staffScheme.onSurfaceVariant),
                            const SizedBox(width: 6),
                            Text(
                              'Shortee (Guarantor): ',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: staffScheme.onSurface),
                            ),
                            if (staff.suretyName != null &&
                                staff.suretyName!.isNotEmpty) ...[
                              Flexible(
                                child: Text(
                                  '${staff.suretyName} (${staff.suretyPhone ?? "No phone"})',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: staffScheme.onSurface,
                                      fontWeight: FontWeight.w500),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (staff.suretyAddress != null &&
                                  staff.suretyAddress!.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '· ${staff.suretyAddress}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: staffScheme.onSurfaceVariant),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ] else ...[
                              Text(
                                'Not recorded',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: staffScheme.onSurfaceVariant,
                                    fontStyle: FontStyle.italic),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // BASE SALARY ROW (Director vs Manager Strict Separation §4.7)
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _isDirector
                              ? (staffDark
                                  ? AppColors.darkOkSurface
                                  : AppColors.okSurface)
                              : (staffDark
                                  ? AppColors.darkInput
                                  : AppColors.lightBackground),
                          borderRadius: AppRadii.controlRadius,
                          border: Border.all(
                            color: _isDirector
                                ? (staffDark
                                    ? AppColors.darkLine
                                    : AppColors.okTintStrong)
                                : (staffDark
                                    ? AppColors.darkLine
                                    : AppColors.border),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isDirector
                                  ? Icons.payments_outlined
                                  : Icons.lock_outline,
                              size: 15,
                              color: _isDirector
                                  ? AppColors.ok
                                  : staffScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Base Salary: ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: staffScheme.onSurface,
                              ),
                            ),
                            if (_isDirector) ...[
                              Text(
                                '${CurrencyFormatter.formatNaira(staff.baseSalary)} / month',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: staffDark
                                      ? AppColors.darkOkInk
                                      : AppColors.ok,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              TextButton.icon(
                                onPressed: () => _openEditSalaryDialog(staff),
                                icon: const Icon(Icons.edit,
                                    size: 14, color: AppColors.primary),
                                label: const Text(
                                  'Edit',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  visualDensity: VisualDensity.standard,
                                ),
                              ),
                            ] else ...[
                              Text(
                                'Confidential (Corporate HQ)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: staffScheme.onSurfaceVariant,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final actionsSection = Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_isDirector && staff.role == UserRole.manager)
                  OutlinedButton.icon(
                    onPressed: _isProcessing || staff.isPendingSync
                        ? null
                        : () => _editCashierAccess(staff),
                    icon: Icon(
                        staff.cashierEnabled
                            ? Icons.check_box
                            : Icons.check_box_outline_blank,
                        size: 16),
                    label: const Text('Cashier access'),
                  ),
                // Reset PIN Button
                OutlinedButton.icon(
                  onPressed: () => _openResetPinDialog(staff),
                  icon: const Icon(Icons.pin, size: 16),
                  label: const Text('Reset PIN'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: staffScheme.onSurface,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                // Toggle Active Button
                OutlinedButton(
                  onPressed: () => _toggleStaffStatus(staff),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: staff.isActive
                        ? (staffDark ? AppColors.darkBadInk : AppColors.cherry)
                        : (staffDark ? AppColors.darkOkInk : AppColors.ok),
                    side: BorderSide(
                      color: staff.isActive
                          ? (staffDark
                              ? AppColors.darkBadInk
                              : AppColors.cherry)
                          : (staffDark ? AppColors.darkOkInk : AppColors.ok),
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: Text(staff.isActive ? 'Deactivate' : 'Activate'),
                ),
              ],
            );

            if (isMobile) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  infoSection,
                  const SizedBox(height: AppSpacing.sm),
                  const Divider(height: 1),
                  const SizedBox(height: AppSpacing.xs),
                  Align(
                      alignment: Alignment.centerRight,
                      child: _isDirector
                          ? actionsSection
                          : Text(
                              'Access changes are handled by Corporate (Director)',
                              style: TextStyle(
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                color: staffScheme.onSurfaceVariant,
                              ),
                            )),
                ],
              );
            }

            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: infoSection),
                const SizedBox(width: AppSpacing.md),
                if (_isDirector) actionsSection,
              ],
            );
          },
        ),
      ),
    );
  }

  Color _getRoleColor(UserRole role, bool isDark) {
    switch (role) {
      case UserRole.attendant:
        // Sky accent fails AA on light cards; bank blue is its AA twin.
        return isDark ? AppColors.accent : AppColors.bank;
      case UserRole.cashier:
        return AppColors.pos;
      case UserRole.manager:
        // Amber fails AA on light cards; warnInk is its AA twin.
        return isDark ? AppColors.amber : AppColors.warnInk;
      case UserRole.director:
        return AppColors.ok;
    }
  }

  String _getInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    } else if (parts.isNotEmpty && parts[0].isNotEmpty) {
      return parts[0][0].toUpperCase();
    }
    return 'ST';
  }

  // ---------------------------------------------------------------------------
  // DIALOGS & ACTIONS
  // ---------------------------------------------------------------------------

  Future<void> _editCashierAccess(UserProfile staff) async {
    if (!_isDirector) return;
    var enabled = staff.cashierEnabled;
    final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialogState) => AlertDialog(
                  title: Text('Cashier access for ${staff.displayName}'),
                  content: SizedBox(
                      width: 440,
                      child: CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Also works as cashier'),
                        subtitle: const Text(
                            'They keep their manager account and station. When enabled, they can switch to the Cashier workspace. Morning tank dips remain their responsibility.'),
                        value: enabled,
                        onChanged: (value) =>
                            setDialogState(() => enabled = value == true),
                      )),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Save access'))
                  ],
                )));
    if (saved != true || !mounted) return;
    setState(() => _isProcessing = true);
    final ok = await state.setManagerCashierEnabled(staff.id, enabled);
    if (!mounted) return;
    setState(() => _isProcessing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'Cashier access ${enabled ? 'enabled' : 'removed'}.'
            : 'Could not save access. Connect and try again.')));
  }

  void _openOnboardStaffDialog() {
    if (state.stations.isEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.storefront_outlined, color: AppColors.primary),
              SizedBox(width: 8),
              Text('Station Required First',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: const Text(
            'No fuel stations exist in the database yet. Before onboarding pump attendants, cashiers, or managers, please create at least one station.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onBack();
              },
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Back to Dashboard'),
            ),
          ],
        ),
      );
      return;
    }

    final fullNameCtrl = TextEditingController();
    final displayNameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final suretyNameCtrl = TextEditingController();
    final suretyPhoneCtrl = TextEditingController();
    final suretyAddressCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    final salaryCtrl = TextEditingController();

    UserRole selectedRole = UserRole.attendant;
    bool cashierEnabled = false;
    String selectedStationCode =
        _activeStations.any((s) => s.code == state.currentStationCode)
            ? state.currentStationCode
            : _activeStations.first.code;
    bool obscurePin = true;

    final controllers = [
      fullNameCtrl,
      displayNameCtrl,
      phoneCtrl,
      addressCtrl,
      suretyNameCtrl,
      suretyPhoneCtrl,
      suretyAddressCtrl,
      pinCtrl,
      salaryCtrl,
    ];
    void markDirty() {
      if (!_onboardDirty && mounted) {
        setState(() => _onboardDirty = true);
      }
    }

    for (final c in controllers) {
      c.addListener(markDirty);
    }
    _onboardDirty = false;

    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            final dlgScheme = Theme.of(dialogCtx).colorScheme;
            final dlgDark = Theme.of(dialogCtx).brightness == Brightness.dark;
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.person_add, color: AppColors.primary),
                  const SizedBox(width: 10),
                  const Text('Onboard New Staff Member',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: MediaQuery.sizeOf(dialogCtx).width < 620
                    ? double.infinity
                    : 560,
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Register a new forecourt staff profile with role credentials, address, shortee (guarantor), and kiosk PIN.',
                          style: TextStyle(
                              fontSize: 12, color: dlgScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // Full Name
                        TextFormField(
                          controller: fullNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Full Legal Name *',
                            hintText: 'e.g. Babatunde Lawal',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          validator: (val) => (val ?? '').trim().isEmpty
                              ? 'Full legal name is required.'
                              : null,
                          onChanged: (val) {
                            // Auto-suggest Display Name (e.g. Babatunde L.)
                            final parts = val.trim().split(' ');
                            if (parts.length >= 2 &&
                                displayNameCtrl.text.isEmpty) {
                              setDialogState(() {
                                displayNameCtrl.text =
                                    '${parts[0]} ${parts[1][0]}.';
                              });
                            }
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),

                        // Display Name & Role in Row
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: displayNameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Display Name *',
                                  hintText: 'e.g. Baba L.',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                validator: (val) => (val ?? '').trim().isEmpty
                                    ? 'Display name is required.'
                                    : null,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: DropdownButtonFormField<UserRole>(
                                initialValue: selectedRole,
                                decoration: const InputDecoration(
                                  labelText: 'Assigned Role *',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: UserRole.attendant,
                                    child: Text('Pump Attendant'),
                                  ),
                                  const DropdownMenuItem(
                                    value: UserRole.cashier,
                                    child: Text('Cashier'),
                                  ),
                                  const DropdownMenuItem(
                                    value: UserRole.manager,
                                    child: Text('Branch Manager'),
                                  ),
                                  if (_isDirector)
                                    const DropdownMenuItem(
                                      value: UserRole.director,
                                      child: Text('Director / HQ Admin'),
                                    ),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    markDirty();
                                    setDialogState(() {
                                      selectedRole = val;
                                      if (val != UserRole.manager)
                                        cashierEnabled = false;
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        if (_isDirector && selectedRole == UserRole.manager)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Also works as cashier'),
                            subtitle: const Text(
                                'Can switch between Manager and Cashier workspaces at this station using the same sign-in.'),
                            value: cashierEnabled,
                            onChanged: _isProcessing
                                ? null
                                : (value) {
                                    markDirty();
                                    setDialogState(
                                        () => cashierEnabled = value == true);
                                  },
                          ),
                        const SizedBox(height: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: AppRadii.controlRadius,
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline,
                                  size: 14, color: dlgScheme.onSurfaceVariant),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  switch (selectedRole) {
                                    UserRole.attendant =>
                                      'Role Scope: Pump dispensing, meter readings, interim cash drops & shift close.',
                                    UserRole.cashier =>
                                      'Role Scope: Shift reconciliation, safe balances, POS audit & bank deposit preparation.',
                                    UserRole.manager =>
                                      'Role Scope: Tank dips, fuel deliveries, operational exceptions & staff onboarding.',
                                    UserRole.director =>
                                      'Role Scope: Enterprise controls, price changes, salaries & cross-station analytics.',
                                  },
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: dlgScheme.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),

                        // Station & Phone in Row
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DropdownButtonFormField<String>(
                                    initialValue: selectedStationCode,
                                    decoration: const InputDecoration(
                                      labelText: 'Assigned Station *',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                    items: _activeStations.map((st) {
                                      return DropdownMenuItem(
                                        value: st.code,
                                        child: Text(st.name,
                                            overflow: TextOverflow.ellipsis),
                                      );
                                    }).toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        markDirty();
                                        setDialogState(
                                            () => selectedStationCode = val);
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Boundary: Attendants & Cashiers cannot operate outside this station.',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: dlgScheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: TextFormField(
                                controller: phoneCtrl,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                  labelText: 'Staff Phone Number *',
                                  hintText: 'Staff phone number',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                validator: (val) {
                                  final v = (val ?? '').trim();
                                  if (v.isEmpty)
                                    return 'Phone number is required.';
                                  if (RegExp(r'^\d{7,15}$').hasMatch(v))
                                    return null;
                                  return 'Enter a valid phone number.';
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),

                        // Staff Residential Home Address
                        TextFormField(
                          controller: addressCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Staff Residential Address *',
                            hintText: 'Full residential address',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          validator: (val) => (val ?? '').trim().isEmpty
                              ? 'Staff residential address is required.'
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // SHORTEE / GUARANTOR SECTION (§2.2)
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: dlgDark
                                ? AppColors.darkInput
                                : AppColors.lightBackground,
                            borderRadius: AppRadii.cardRadius,
                            border: Border.all(
                                color: dlgDark
                                    ? AppColors.darkLine
                                    : AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.verified_user_outlined,
                                      size: 16, color: AppColors.primary),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Shortee / Guarantor Information',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: dlgScheme.onSurface),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'The guarantor legally stands for pump shortages, cash discrepancies, or absconding.',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: dlgScheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: suretyNameCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'Shortee Full Name *',
                                        hintText: 'e.g. Chief Emeka Okafor',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                      validator: (val) =>
                                          (val ?? '').trim().isEmpty
                                              ? 'Shortee name is required.'
                                              : null,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: TextFormField(
                                      controller: suretyPhoneCtrl,
                                      keyboardType: TextInputType.phone,
                                      decoration: const InputDecoration(
                                        labelText: 'Shortee Phone Number *',
                                        hintText: 'Guarantor phone number',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                      validator: (val) {
                                        final v = (val ?? '').trim();
                                        if (v.isEmpty) {
                                          return 'Shortee phone is required.';
                                        }
                                        if (RegExp(r'^\d{7,15}$').hasMatch(v)) {
                                          return null;
                                        }
                                        return 'Enter a valid phone number.';
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: suretyAddressCtrl,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Shortee Residential / Office Address',
                                  hintText:
                                      'e.g. 22 Broad Street, Lagos Island',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 4-Digit Tablet PIN
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: dlgDark
                                ? AppColors.darkInput
                                : AppColors.lightBackground,
                            borderRadius: AppRadii.cardRadius,
                            border: Border.all(
                                color: dlgDark
                                    ? AppColors.darkLine
                                    : AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.pin,
                                      size: 15, color: AppColors.primary),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Forecourt Tablet Credentials (Kiosk PIN)',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: dlgScheme.onSurface),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Attendants, cashiers and branch managers can sign in with this PIN at their assigned station. Their account role determines access. Directors and managers sign in under Management with their email and password.',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: dlgScheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: pinCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 4,
                                obscureText: obscurePin,
                                decoration: InputDecoration(
                                  labelText: '4-Digit Tablet Login PIN *',
                                  hintText: '####',
                                  isDense: true,
                                  counterText: '',
                                  border: const OutlineInputBorder(),
                                  suffixIcon: IconButton(
                                    tooltip:
                                        obscurePin ? 'Show PIN' : 'Hide PIN',
                                    icon: Icon(obscurePin
                                        ? Icons.visibility
                                        : Icons.visibility_off),
                                    onPressed: () => setDialogState(
                                        () => obscurePin = !obscurePin),
                                  ),
                                ),
                                validator: (val) {
                                  final v = (val ?? '').trim();
                                  if (v.length != 4 ||
                                      int.tryParse(v) == null) {
                                    return 'PIN must be exactly 4 digits.';
                                  }
                                  return null;
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),

                        // BASE SALARY SECTION (Role Sensitive)
                        if (_isDirector) ...[
                          TextFormField(
                            controller: salaryCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText:
                                  'Monthly Base Salary (₦) [Director Only] *',
                              hintText: 'e.g. 75000',
                              isDense: true,
                              prefixText: CurrencyFormatter.nairaSymbol,
                              border: OutlineInputBorder(),
                            ),
                            validator: (val) {
                              final v = (val ?? '').trim();
                              if (v.isEmpty)
                                return 'Monthly base salary is required.';
                              final parsed = double.tryParse(v);
                              if (parsed == null || parsed <= 0) {
                                return 'Enter an amount greater than ₦0.';
                              }
                              return null;
                            },
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: dlgDark
                                  ? AppColors.darkInput
                                  : AppColors.tableHeaderSurface,
                              borderRadius: AppRadii.cardRadius,
                              border: Border.all(
                                  color: dlgDark
                                      ? AppColors.darkLine
                                      : AppColors.border),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.shield_outlined,
                                    size: 20,
                                    color: dlgScheme.onSurfaceVariant),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Base salary is strictly authorized by Corporate HQ (Managing Director). New staff profile will start with ₦0.00 until approved by Director.',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: dlgScheme.onSurfaceVariant),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    if (_onboardDirty) {
                      final discard = await confirmDiscardChanges(
                        context,
                        title: 'Discard onboarding form?',
                        message:
                            'This staff profile has unsaved entries. Closing now discards them.',
                      );
                      if (!discard) return;
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: _isProcessing
                      ? null
                      : () async {
                          if (formKey.currentState?.validate() != true) return;

                          final fullName = fullNameCtrl.text.trim();
                          final displayName = displayNameCtrl.text.trim();
                          final pin = pinCtrl.text.trim();
                          final phone = phoneCtrl.text.trim();
                          final address = addressCtrl.text.trim();
                          final suretyName = suretyNameCtrl.text.trim();
                          final suretyPhone = suretyPhoneCtrl.text.trim();
                          final suretyAddress = suretyAddressCtrl.text.trim();
                          final salary =
                              double.tryParse(salaryCtrl.text.trim()) ?? 0.0;

                          if (!mounted) return;
                          setState(() => _isProcessing = true);
                          setDialogState(() {});

                          try {
                            final created = await state.onboardStaff(
                              fullName: fullName,
                              displayName: displayName,
                              role: selectedRole,
                              cashierEnabled: cashierEnabled,
                              pin: pin,
                              stationCode: selectedStationCode,
                              phone: phone.isNotEmpty ? phone : null,
                              address: address,
                              suretyName: suretyName,
                              suretyPhone: suretyPhone,
                              suretyAddress: suretyAddress.isNotEmpty
                                  ? suretyAddress
                                  : null,
                              baseSalary: salary,
                            );

                            if (mounted) {
                              setState(() {
                                _isProcessing = false;
                                _onboardDirty = false;
                              });
                            }
                            if (ctx.mounted) Navigator.pop(ctx);

                            if (mounted) {
                              final pending = created?.isPendingSync == true;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: created == null
                                      ? AppColors.cherry
                                      : pending
                                          ? AppColors.warn
                                          : AppColors.ok,
                                  content: Text(
                                    created == null
                                        ? 'Failed to create staff profile. Please try again.'
                                        : pending
                                            ? 'Staff profile saved locally. It is created on the server once the tablet reconnects.'
                                            : 'Staff profile onboarded successfully for ${created.fullName}.',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              setState(() => _isProcessing = false);
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: AppColors.cherry,
                                  content: Text('Onboarding failed: $e'),
                                ),
                              );
                            }
                          }
                        },
                  child: _isProcessing
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: dlgScheme.onPrimary),
                        )
                      : const Text('Save & Register'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      for (final c in controllers) {
        c.removeListener(markDirty);
        c.dispose();
      }
      if (mounted && _onboardDirty) {
        setState(() => _onboardDirty = false);
      }
    });
  }

  void _openEditSalaryDialog(UserProfile staff) {
    if (!_isDirector) return;

    final salaryCtrl =
        TextEditingController(text: staff.baseSalary.toStringAsFixed(2));
    final salaryFormKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.payments_outlined, color: AppColors.ok),
              const SizedBox(width: AppSpacing.xs),
              const Text('Update Monthly Base Salary'),
            ],
          ),
          content: Form(
            key: salaryFormKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Staff: ${staff.fullName} (${staff.role.name.toUpperCase()})',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  'Station: ${staff.stationName}',
                  style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: salaryCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'New Monthly Base Salary (₦) *',
                    prefixText: CurrencyFormatter.nairaSymbol,
                    border: OutlineInputBorder(),
                  ),
                  validator: (val) {
                    final parsed =
                        double.tryParse((val ?? '').trim().replaceAll(',', ''));
                    if (parsed == null || parsed < 0) {
                      return 'Please enter a valid salary amount.';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (salaryFormKey.currentState?.validate() != true) return;
                final newSalary = double.tryParse(
                        salaryCtrl.text.trim().replaceAll(',', '')) ??
                    staff.baseSalary;

                Navigator.pop(ctx);
                final ok = await state.updateStaffSalary(
                    profileId: staff.id, baseSalary: newSalary);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: ok ? AppColors.ok : AppColors.cherry,
                      content: Text(
                        ok
                            ? 'Base salary updated to ${CurrencyFormatter.formatNaira(newSalary)} for ${staff.displayName}.'
                            : 'Failed to update salary.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Update Salary'),
            ),
          ],
        );
      },
    );
  }

  void _openResetPinDialog(UserProfile staff) {
    final pinCtrl = TextEditingController();
    bool obscure = true;
    final resetPinFormKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.pin, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.xs),
                  const Text('Reset Tablet PIN'),
                ],
              ),
              content: Form(
                key: resetPinFormKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Resetting shared tablet PIN for ${staff.fullName} (${staff.displayName})',
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              Theme.of(dialogCtx).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: pinCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      obscureText: obscure,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'New 4-Digit PIN *',
                        counterText: '',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: obscure ? 'Show PIN' : 'Hide PIN',
                          icon: Icon(obscure
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () =>
                              setDialogState(() => obscure = !obscure),
                        ),
                      ),
                      validator: (val) {
                        final v = (val ?? '').trim();
                        if (v.length != 4 || int.tryParse(v) == null) {
                          return 'PIN must be exactly 4 digits.';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (resetPinFormKey.currentState?.validate() != true) {
                      return;
                    }
                    final pin = pinCtrl.text.trim();

                    Navigator.pop(ctx);
                    final ok = await state.resetStaffPin(
                        profileId: staff.id, newPin: pin);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: ok ? AppColors.ok : AppColors.cherry,
                          content: Text(
                            ok
                                ? 'PIN reset successfully for ${staff.displayName}.'
                                : 'Failed to reset PIN.',
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text('Set New PIN'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _toggleStaffStatus(UserProfile staff) async {
    final nextStatus = !staff.isActive;
    final actionLabel = nextStatus ? 'Reactivate' : 'Deactivate';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$actionLabel Staff Member?'),
        content: Text(
          'Are you sure you want to $actionLabel ${staff.fullName} (${staff.displayName})? '
          '${nextStatus ? "They will regain access to tablet logins." : "They will be blocked from logging into station tablets."}',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: nextStatus ? AppColors.ok : AppColors.cherry,
              foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final ok = await state.toggleStaffStatus(
          profileId: staff.id, isActive: nextStatus);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: ok ? AppColors.ok : AppColors.cherry,
            content: Text(
              ok
                  ? '${staff.displayName} status changed to ${nextStatus ? "Active" : "Inactive"}.'
                  : 'Failed to update staff status.',
            ),
          ),
        );
      }
    }
  }

  Widget _buildArchitectureGuidanceCard(
      BuildContext context, ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, size: 20, color: colors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Staff access',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 650;
              final items = [
                _buildGuidanceItem(
                  colors,
                  icon: Icons.pin_outlined,
                  title: 'Staff accounts & PINs',
                  description:
                      'Keep each person’s details and guarantor information on their own profile. Staff use their PIN for station sign-in; access depends on their role.',
                ),
                _buildGuidanceItem(
                  colors,
                  icon: Icons.storefront_outlined,
                  title: 'Assigned station',
                  description:
                      'Each attendant and cashier works within their assigned station. Check the station before saving their profile.',
                ),
                _buildGuidanceItem(
                  colors,
                  icon: Icons.admin_panel_settings_outlined,
                  title: 'Roles & responsibilities',
                  description:
                      'Attendants handle dispensing and cash drops; Cashiers verify safe balances and deposits; Managers oversee dips and deliveries; Directors authorize prices and salaries.',
                ),
              ];

              if (isNarrow) {
                return Column(
                  children: items
                      .map((item) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: item,
                          ))
                      .toList(),
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: items
                    .map((item) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: item,
                          ),
                        ))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildGuidanceItem(
    ColorScheme colors, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: TextStyle(
              fontSize: 11,
              color: colors.onSurfaceVariant,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}
