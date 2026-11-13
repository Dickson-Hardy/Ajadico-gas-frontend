import '../admin/company_overview_screen.dart';
import '../admin/admin_cash_and_salary_screen.dart';
import '../../core/widgets/restricted_access_view.dart';
import '../staff/staff_records_screen.dart';
import '../manager/pump_assignments_screen.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/network/supabase_repository.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/notifications/forecourt_notification.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/offline/offline_sync_service.dart';
import '../../core/security/kiosk_security_manager.dart';
import '../../core/widgets/kiosk_security_guard.dart';
import '../../core/widgets/notification_bell.dart';
import '../../core/widgets/operations_workspace.dart';
import '../../core/widgets/morning_dip_reminder.dart';
import '../../core/widgets/page_transition_switcher.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../admin/attendant_salary_ledger_screen.dart';
import '../admin/bank_deposit_verification_screen.dart';
import '../admin/company_reports_screen.dart';
import '../admin/price_change_screen.dart';
import '../admin/staff_management_screen.dart';
import '../admin/station_setup_screen.dart';
import '../attendant/attendant_home_screen.dart';
import '../attendant/closing_readings_screen.dart';
import '../attendant/credit_sale_screen.dart';
import '../attendant/fuel_return_screen.dart';
import '../attendant/pump_expense_screen.dart';
import '../attendant/remittance_screen.dart';
import '../auth/login_screen.dart';
import '../onboarding/company_setup_screen.dart';
import '../cashier/daily_cash_count_screen.dart';
import '../cashier/verify_submission_screen.dart';
import '../credit/credit_customers_screen.dart';
import '../manager/expense_entry_screen.dart';
import '../manager/fuel_delivery_screen.dart';
import '../manager/manager_dashboard_screen.dart';
import '../manager/tank_dip_screen.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';

enum AppView {
  login,
  attendantHome,
  closingReadings,
  remittance,
  creditSale,
  fuelReturn,
  verifySubmission,
  dailyCashCount,
  expenseEntry,
  tankDip,
  fuelDelivery,
  managerDashboard,
  priceChange,
  salaryLedger,
  bankDeposits,
  creditCustomers,
  companyReports,
  stationSetup,
  staffManagement,
  companySetup,
  companyOverview,
  adminCashHandovers,
  salaryPayments,
  staffRecords,
  pumpAssignments,
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final state = StationAppState.instance;
  final syncService = OfflineSyncService.instance;
  final securityManager = KioskSecurityManager.instance;
  final notifService = NotificationService.instance;
  AppView _currentView = AppView.login;
  Timer? _responsibilityTimer;
  bool _wasSyncing = false;
  bool _cashierWorkspace = false;
  bool _closingSession = false;
  bool _closeSessionFailed = false;
  StreamSubscription<String?>? _authSubscription;
  String? _sessionAuthId;

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
    syncService.addListener(_onSyncStatusChanged);
    _responsibilityTimer = Timer.periodic(const Duration(minutes: 1),
        (_) => state.refreshManagerResponsibilities());
    notifService.addListener(_onStateChanged);
    // Initialize Forecourt 60-second inactivity watchdog
    securityManager.initialize(onAutoLogout: _logout);
    final repo = SupabaseRepository.instance;
    if (repo.isConnected) {
      _authSubscription = repo.authIdentityChanges.listen((authId) {
        if (mounted &&
            state.currentUser.isActive &&
            (authId == null || authId != _sessionAuthId)) _logout();
      });
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _responsibilityTimer?.cancel();
    syncService.removeListener(_onSyncStatusChanged);
    state.removeListener(_onStateChanged);
    notifService.removeListener(_onStateChanged);
    securityManager.setSessionContext(actorId: '', stationId: '');
    securityManager.resetInactivityTimer();
    super.dispose();
  }

  void _onSyncStatusChanged() {
    final completed = _wasSyncing && !syncService.isSyncing;
    _wasSyncing = syncService.isSyncing;
    if (completed) unawaited(state.refreshManagerResponsibilities());
  }

  void _onStateChanged() {
    if (mounted)
      setState(() {
        if (state.currentUser.role == UserRole.manager &&
            !state.currentUser.canActAsCashier &&
            (_cashierWorkspace ||
                _currentView == AppView.dailyCashCount ||
                _currentView == AppView.verifySubmission)) {
          _cashierWorkspace = false;
          if (state.currentUser.role == UserRole.manager)
            _currentView = AppView.managerDashboard;
        }
      });
  }

  void _onLogin(UserProfile user) {
    _cashierWorkspace = false;
    _sessionAuthId = SupabaseRepository.instance.authUserId;
    securityManager.useManagementIdlePolicy(
        user.role == UserRole.manager || user.role == UserRole.director);
    state.setCurrentUser(user);
    state.refreshAuthenticatedPolicy();
    securityManager.resetInactivityTimer();
    securityManager.setSessionContext(
      stationId: state.currentStationCode,
      actorId: user.id,
    );
    setState(() {
      if (user.role == UserRole.attendant) {
        _currentView = AppView.attendantHome;
      } else if (user.role == UserRole.cashier) {
        _currentView = AppView.verifySubmission;
      } else if (user.role == UserRole.manager) {
        _currentView = AppView.managerDashboard;
      } else {
        _currentView = AppView.companyOverview;
      }
    });
    state.syncWithSupabase();
  }

  void _logout() async {
    if (_closingSession) return;
    setState(() {
      _closingSession = true;
      _closeSessionFailed = false;
    });
    state.clearSession();
    // Close setup editors immediately when their authenticated session ends.
    Navigator.of(context).popUntil((route) => route.isFirst);
    _sessionAuthId = null;
    securityManager.setSessionContext(stationId: '', actorId: '');
    securityManager.useManagementIdlePolicy(false);
    // Keep the workspace closed until the previous JWT is removed.
    try {
      await SupabaseRepository.instance.endAuthenticatedSession();
    } catch (_) {
      // State/outbox remain signed out even if local auth cleanup fails.
      if (mounted)
        setState(() {
          _closingSession = false;
          _closeSessionFailed = true;
        });
      return;
    }
    if (!mounted) return;
    setState(() {
      _closingSession = false;
      _currentView = AppView.login;
    });
  }

  /// Screens each role is allowed to open (shared-tablet role gating).
  List<AppView> _allowedViews() {
    switch (state.currentUser.role) {
      case UserRole.attendant:
        return [
          AppView.attendantHome,
          AppView.staffRecords,
          if (state.hasAssignedShift) AppView.closingReadings,
          if (state.hasAssignedShift) AppView.remittance,
          if (state.hasAssignedShift) AppView.creditSale,
          if (state.hasAssignedShift) AppView.fuelReturn,
        ];
      case UserRole.cashier:
        return [
          AppView.adminCashHandovers,
          AppView.salaryPayments,
          AppView.staffRecords,
          AppView.verifySubmission,
          AppView.dailyCashCount,
          AppView.expenseEntry,
          AppView.creditCustomers,
        ];
      case UserRole.manager:
        if (_cashierWorkspace && state.currentUser.canActAsCashier) {
          return [
            AppView.staffRecords,
            AppView.verifySubmission,
            AppView.dailyCashCount,
            AppView.expenseEntry,
            AppView.creditCustomers,
            AppView.adminCashHandovers
          ];
        }
        return [
          AppView.managerDashboard,
          AppView.adminCashHandovers,
          AppView.staffRecords,
          AppView.pumpAssignments,
          if (state.currentUser.canActAsCashier) AppView.verifySubmission,
          if (state.currentUser.canActAsCashier) AppView.dailyCashCount,
          AppView.expenseEntry,
          AppView.tankDip,
          AppView.fuelDelivery,
          AppView.creditCustomers,
          AppView.staffManagement,
        ];
      case UserRole.director:
        return [
          AppView.companyOverview,
          AppView.companyReports,
          AppView.adminCashHandovers,
          AppView.salaryPayments,
          AppView.managerDashboard,
          AppView.fuelDelivery,
          AppView.priceChange,
          AppView.salaryLedger,
          AppView.bankDeposits,
          AppView.creditCustomers,
          AppView.stationSetup,
          AppView.staffManagement,
          AppView.companySetup,
          AppView.staffRecords,
        ];
    }
  }

  void _navigateTo(AppView view) {
    if (!_allowedViews().contains(view)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '${_viewName(view)} is not available to ${state.currentUser.role.name} accounts.'),
          backgroundColor: AppColors.bad,
        ),
      );
      return;
    }
    if (view == _currentView) return;
    _afterDiscardCheck(() => setState(() => _currentView = view));
  }

  void _afterDiscardCheck(VoidCallback action) {
    if (!ShellBackGuard.hasUnsavedWork) {
      action();
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave this page?'),
        content: const Text(
            'Your unsubmitted entries will be discarded. Submit them first or continue to the other page.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Keep editing')),
          ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                action();
              },
              child: const Text('Discard and continue')),
        ],
      ),
    );
  }

  String _workspaceLabel(AppView view) => switch (view) {
        AppView.companyOverview => 'All stations',
        AppView.adminCashHandovers => 'Cash handovers',
        AppView.salaryPayments => 'Salary payments',
        AppView.staffRecords => 'My records',
        AppView.pumpAssignments => 'Assign shift pumps',
        AppView.login => 'Sign in',
        AppView.attendantHome => 'My shift',
        AppView.closingReadings => 'Meter readings',
        AppView.remittance => 'Shift remittance',
        AppView.creditSale => 'Credit sale',
        AppView.fuelReturn => 'Non-sale fuel',
        AppView.verifySubmission => 'Shift verification',
        AppView.dailyCashCount => 'Cash reconciliation',
        AppView.expenseEntry => 'Record expense',
        AppView.tankDip => 'Tank readings',
        AppView.fuelDelivery => 'Receive delivery',
        AppView.managerDashboard => 'Station overview',
        AppView.priceChange => 'Fuel prices',
        AppView.salaryLedger => 'Payroll & differences',
        AppView.bankDeposits => 'Deposit approvals',
        AppView.creditCustomers => 'Customer accounts',
        AppView.companyReports => 'Financial overview',
        AppView.stationSetup => 'Station configuration',
        AppView.staffManagement => 'People & access',
        AppView.companySetup => 'Company onboarding',
      };

  String _workspaceGroup(AppView view) {
    if (state.currentUser.role == UserRole.director) {
      return switch (view) {
        AppView.companyOverview ||
        AppView.companyReports ||
        AppView.managerDashboard =>
          'Overview',
        AppView.adminCashHandovers ||
        AppView.salaryPayments ||
        AppView.bankDeposits ||
        AppView.salaryLedger =>
          'Decisions & payments',
        AppView.fuelDelivery ||
        AppView.priceChange ||
        AppView.creditCustomers =>
          'Branch records',
        _ => 'Administration',
      };
    }
    return switch (view) {
      AppView.adminCashHandovers || AppView.salaryPayments => 'Accounts',
      AppView.companyOverview ||
      AppView.companyReports ||
      AppView.managerDashboard =>
        'Overview',
      AppView.staffRecords => 'My account',
      AppView.pumpAssignments => 'Daily operations',
      AppView.attendantHome ||
      AppView.closingReadings ||
      AppView.remittance ||
      AppView.verifySubmission ||
      AppView.dailyCashCount =>
        'Daily operations',
      AppView.creditSale ||
      AppView.creditCustomers ||
      AppView.expenseEntry ||
      AppView.salaryLedger ||
      AppView.bankDeposits =>
        'Accounts',
      AppView.tankDip ||
      AppView.fuelDelivery ||
      AppView.fuelReturn ||
      AppView.priceChange =>
        'Fuel & stock',
      _ => 'Administration',
    };
  }

  Widget _buildWorkspace() {
    final roleOrder = _allowedViews();
    final views = roleOrder
        .where((view) =>
            state.currentUser.role != UserRole.attendant ||
            view == AppView.attendantHome)
        .toList()
      ..sort((a, b) {
        const groups = [
          'Overview',
          'Decisions & payments',
          'Branch records',
          'My account',
          'Daily operations',
          'Accounts',
          'Fuel & stock',
          'Administration'
        ];
        final groupOrder = groups
            .indexOf(_workspaceGroup(a))
            .compareTo(groups.indexOf(_workspaceGroup(b)));
        return groupOrder == 0
            ? (state.currentUser.role == UserRole.director
                ? roleOrder.indexOf(a).compareTo(roleOrder.indexOf(b))
                : a.index.compareTo(b.index))
            : groupOrder;
      });
    final role = switch (state.currentUser.role) {
      UserRole.attendant => 'Pump attendant',
      UserRole.cashier => 'Cashier',
      UserRole.manager =>
        _cashierWorkspace ? 'Manager · Cashier workspace' : 'Branch manager',
      UserRole.director => 'Admin / Director',
    };
    return OperationsWorkspace(
      selectedId: _currentView.name,
      destinations: views
          .map((v) => WorkspaceDestination(
                id: v.name,
                label: _workspaceLabel(v),
                icon: _viewIcon(v),
                group: _workspaceGroup(v),
                count: v == AppView.verifySubmission
                    ? state.submissions
                        .where((s) => s.status == 'Pending Verification')
                        .length
                    : v == AppView.bankDeposits
                        ? state.deposits.where((d) => !d.isConfirmed).length
                        : 0,
              ))
          .toList(),
      onSelect: (id) => _navigateTo(AppView.values.byName(id)),
      userName: state.currentUser.displayName,
      roleLabel: role,
      stationName: state.currentStationName,
      onSignOut: _confirmSignOut,
      onToggleTheme: state.toggleTheme,
      stationPicker: _currentView == AppView.companyOverview
          ? const Text('All stations')
          : state.currentUser.role == UserRole.director &&
                  state.stations.isNotEmpty
              ? DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                  isExpanded: true,
                  value: state.stations
                          .any((s) => s.code == state.currentStationCode)
                      ? state.currentStationCode
                      : null,
                  hint: const Text('Select station'),
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                  items: state.stations
                      .map((s) => DropdownMenuItem(
                          value: s.code,
                          child: Text(s.name, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (code) {
                    if (code == null || code == state.currentStationCode)
                      return;
                    final target =
                        state.stations.where((s) => s.code == code).firstOrNull;
                    if (target == null) return;
                    _afterDiscardCheck(() => state.switchStation(target));
                  },
                ))
              : state.currentUser.role == UserRole.manager &&
                      state.currentUser.canActAsCashier
                  ? DropdownButtonHideUnderline(
                      child: DropdownButton<bool>(
                      isExpanded: true,
                      value: _cashierWorkspace,
                      items: const [
                        DropdownMenuItem(
                            value: false, child: Text('Manager workspace')),
                        DropdownMenuItem(
                            value: true, child: Text('Cashier workspace'))
                      ],
                      onChanged: (value) {
                        if (value == null || value == _cashierWorkspace) return;
                        _afterDiscardCheck(() => setState(() {
                              _cashierWorkspace = value;
                              _currentView = value
                                  ? AppView.verifySubmission
                                  : AppView.managerDashboard;
                            }));
                      },
                    ))
                  : null,
      notifications: NotificationBell(
          currentRole: state.currentUser.role,
          onNavigateToScreen: _navigateToNamedRoute),
      status: AnimatedBuilder(
        animation: syncService,
        builder: (context, _) {
          final queued = syncService.pendingCount;
          final failed = syncService.failedCount;
          final dead = syncService.deadCount;
          final label = syncService.isSyncing
              ? 'Syncing records'
              : dead > 0
                  ? '$dead rejected'
                  : failed > 0
                      ? '$failed need retry'
                      : queued > 0
                          ? '$queued queued'
                          : syncService.isOnline
                              ? 'No queued records'
                              : 'Offline';
          return Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
                syncService.isSyncing
                    ? Icons.sync
                    : (failed > 0 || dead > 0)
                        ? Icons.sync_problem
                        : syncService.isOnline
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_off_outlined,
                size: 16,
                color: (failed > 0 || dead > 0)
                    ? AppColors.warn
                    : AppColors.muted),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 11)),
            if (failed > 0 || dead > 0) ...[
              TextButton(
                  onPressed: syncService.retryFailedItems,
                  child: const Text('Retry')),
              TextButton(
                  onPressed: syncService.clearQueue,
                  child: const Text('Clear', style: TextStyle(color: AppColors.cherry))),
            ],
          ]);
        },
      ),
      child: Column(children: [
        if (_currentView == AppView.managerDashboard &&
            state.currentUser.role == UserRole.manager)
          Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                  onPressed: () => _navigateTo(AppView.pumpAssignments),
                  icon: const Icon(Icons.assignment_ind_outlined),
                  label: const Text('Assign shift pumps'))),
        if (state.currentUser.role == UserRole.manager)
          MorningDipReminder(
              state: state,
              onRecord: () => _afterDiscardCheck(() => setState(() {
                    _cashierWorkspace = false;
                    _currentView = AppView.tankDip;
                  }))),
        Expanded(
            child: PageTransitionSwitcher(
                child: KeyedSubtree(
                    key: ValueKey(_currentView),
                    child: _buildCurrentScreen()))),
        if (state.currentUser.role == UserRole.attendant)
          NavigationBar(
              selectedIndex: _currentView == AppView.staffRecords ? 1 : 0,
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.local_gas_station_outlined),
                    label: 'My shift'),
                NavigationDestination(
                    icon: Icon(Icons.person_outline), label: 'My records')
              ],
              onDestinationSelected: (index) => _navigateTo(
                  index == 0 ? AppView.attendantHome : AppView.staffRecords)),
      ]),
    );
  }

  AppView? _resolveRoute(String routeName) {
    final key = routeName.trim().toLowerCase();
    const aliases = <String, AppView>{
      '19 salary ledger': AppView.salaryLedger,
      '16 cashier verification': AppView.verifySubmission,
      'attendant home': AppView.attendantHome,
      'cashier verification': AppView.verifySubmission,
      'credit ledgers': AppView.creditCustomers,
      'credit customers': AppView.creditCustomers,
    };
    final alias = aliases[key];
    if (alias != null) return alias;
    for (final v in AppView.values) {
      if (_viewName(v).toLowerCase() == key) return v;
    }
    return null;
  }

  void _navigateToNamedRoute(String routeName) {
    final view = _resolveRoute(routeName);
    if (view == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'This alert does not map to an openable screen ($routeName).'),
          backgroundColor: AppColors.warn,
        ),
      );
      return;
    }
    _navigateTo(view);
  }

  @override
  Widget build(BuildContext context) {
    if (_closingSession || _closeSessionFailed) {
      return Scaffold(
          body: Center(
              child: _closeSessionFailed
                  ? FilledButton(
                      onPressed: _logout,
                      child: const Text('Retry secure sign-out'))
                  : const CircularProgressIndicator()));
    }
    final headsUp = notifService.latestHeadsUpForRole(state.currentUser.role);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    return KioskSecurityGuard(
      onLockedOutLogout: _logout,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          _handleSystemBack();
        },
        child: Stack(
          children: [
            Scaffold(
              body: _currentView == AppView.login ||
                      _currentView == AppView.companySetup
                  ? _buildCurrentScreen()
                  : _buildWorkspace(),
            ),

            // In-App Heads-Up Alert Popup Toast
            if (headsUp != null)
              Positioned(
                top: 16,
                left: 20,
                right: 20,
                child: Material(
                  elevation: 12,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: headsUp.type == NotificationType.critical
                          ? (dark
                              ? AppColors.darkBadSurface
                              : AppColors.badSurface)
                          : (headsUp.type == NotificationType.warning
                              ? (dark
                                  ? AppColors.darkWarnSurface
                                  : AppColors.warnSurface)
                              : (dark
                                  ? AppColors.darkOkSurface
                                  : AppColors.okSurface)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: headsUp.type == NotificationType.critical
                            ? (dark ? AppColors.darkBadInk : AppColors.bad)
                            : (headsUp.type == NotificationType.warning
                                ? (dark
                                    ? AppColors.darkWarnInk
                                    : AppColors.warn)
                                : (dark ? AppColors.darkOkInk : AppColors.ok)),
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          headsUp.type == NotificationType.critical
                              ? Icons.error_outline
                              : (headsUp.type == NotificationType.warning
                                  ? Icons.warning_amber_rounded
                                  : Icons.check_circle_outline),
                          color: headsUp.type == NotificationType.critical
                              ? (dark ? AppColors.darkBadInk : AppColors.bad)
                              : (headsUp.type == NotificationType.warning
                                  ? (dark
                                      ? AppColors.darkWarnInk
                                      : AppColors.warnInk)
                                  : (dark
                                      ? AppColors.darkOkInk
                                      : AppColors.ok)),
                          size: 24,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                headsUp.title,
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: dark
                                        ? AppColors.darkInk
                                        : AppColors.ink),
                              ),
                              Text(
                                headsUp.message,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: dark
                                        ? AppColors.darkMuted
                                        : AppColors.slate),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (headsUp.actionRouteName != null) ...[
                          const SizedBox(width: AppSpacing.xs),
                          ElevatedButton(
                            onPressed: () {
                              final route = headsUp.actionRouteName!;
                              notifService.dismissHeadsUp();
                              _navigateToNamedRoute(route);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: dark
                                  ? const Color(0xFF24534C)
                                  : AppColors.ink,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(64, 44),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            child: const Text('View',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.bold)),
                          ),
                        ],
                        IconButton(
                          icon: Icon(Icons.close,
                              size: 18,
                              color:
                                  dark ? AppColors.darkMuted : AppColors.slate),
                          onPressed: () => notifService.dismissHeadsUp(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  AppView _homeViewForRole() {
    switch (state.currentUser.role) {
      case UserRole.attendant:
        return AppView.attendantHome;
      case UserRole.cashier:
        return AppView.verifySubmission;
      case UserRole.manager:
        return _cashierWorkspace && state.currentUser.canActAsCashier
            ? AppView.verifySubmission
            : AppView.managerDashboard;
      case UserRole.director:
        return AppView.companyOverview;
    }
  }

  void _handleSystemBack() {
    if (_currentView == AppView.login) {
      SystemNavigator.pop();
      return;
    }
    if (ShellBackGuard.hasUnsavedWork) {
      _confirmDiscardWork();
      return;
    }
    final home = _homeViewForRole();
    if (_currentView == home) {
      _confirmSignOut();
      return;
    }
    _navigateTo(home);
  }

  Future<void> _confirmDiscardWork() async {
    final discard = await confirmDiscardChanges(
      context,
      title: 'Discard unsaved changes?',
      message:
          'This screen still has entries that have not been submitted. Leaving now discards them.',
    );
    if (discard && mounted) setState(() => _currentView = _homeViewForRole());
  }

  void _confirmSignOut() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End shift session?'),
        content: const Text('Sign out of this shared forecourt tablet?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _logout();
            },
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  Future<void> _openShiftEntry(Widget Function(VoidCallback close) page) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (entryContext) {
        void close() => Navigator.of(entryContext).pop();
        return Dialog.fullscreen(
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) _afterDiscardCheck(close);
            },
            child: page(close),
          ),
        );
      },
    );
  }

  Widget _buildCurrentScreen() {
    if (_currentView != AppView.login &&
        !_allowedViews().contains(_currentView)) {
      return RestrictedAccessView(
          title: _workspaceLabel(_currentView),
          onBack: () => _navigateTo(_homeViewForRole()));
    }
    switch (_currentView) {
      case AppView.adminCashHandovers:
        return AdminCashAndSalaryScreen(
            onBack: () => _navigateTo(_homeViewForRole()));
      case AppView.salaryPayments:
        return AdminCashAndSalaryScreen(
            salaries: true, onBack: () => _navigateTo(_homeViewForRole()));
      case AppView.companyOverview:
        return CompanyOverviewScreen(
            onHandovers: () => _navigateTo(AppView.adminCashHandovers),
            onSalaries: () => _navigateTo(AppView.salaryPayments),
            onSetup: () => _navigateTo(AppView.companySetup),
            onPeople: () => _navigateTo(AppView.staffManagement),
            onStation: (station) => _afterDiscardCheck(() {
                  state.switchStation(station);
                  if (state.currentStationId != station.id) return;
                  setState(() => _currentView = AppView.companyReports);
                }));
      case AppView.staffRecords:
        return StaffRecordsScreen(
            onBack: () => _navigateTo(_homeViewForRole()));
      case AppView.pumpAssignments:
        return PumpAssignmentsScreen(
            onBack: () => _navigateTo(_homeViewForRole()));

      case AppView.companySetup:
        return CompanySetupScreen(
            onSignOut: _logout,
            onContinue: () =>
                setState(() => _currentView = AppView.companyOverview));
      case AppView.login:
        return LoginScreen(onLoginSuccess: _onLogin);

      case AppView.attendantHome:
        return AttendantHomeScreen(
          user: state.currentUser,
          onLogout: _logout,
          onOpenClosingReadings: () =>
              _openShiftEntry((close) => ClosingReadingsScreen(
                  onBack: close,
                  onSubmitSuccess: () {
                    close();
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted)
                        _openShiftEntry((finish) => RemittanceScreen(
                            onBack: finish, onSubmitSuccess: finish));
                    });
                  })),
          onOpenRemittance: () => _openShiftEntry((close) =>
              RemittanceScreen(onBack: close, onSubmitSuccess: close)),
          onOpenCreditSale: () => _openShiftEntry(
              (close) => CreditSaleScreen(onBack: close, onSuccess: close)),
          onOpenFuelReturn: () => _openShiftEntry(
              (close) => FuelReturnScreen(onBack: close, onSuccess: close)),
          onOpenPumpExpense: () => _openShiftEntry(
              (close) => PumpExpenseScreen(onBack: close, onSuccess: close)),
        );

      case AppView.closingReadings:
        return ClosingReadingsScreen(
          onBack: () => setState(() => _currentView = AppView.attendantHome),
          onSubmitSuccess: () =>
              setState(() => _currentView = AppView.remittance),
        );

      case AppView.remittance:
        return RemittanceScreen(
          onBack: () => setState(() => _currentView = AppView.attendantHome),
          onSubmitSuccess: () =>
              setState(() => _currentView = AppView.attendantHome),
        );

      case AppView.creditSale:
        return CreditSaleScreen(
          onBack: () => setState(() => _currentView = AppView.attendantHome),
          onSuccess: () => setState(() => _currentView = AppView.attendantHome),
        );

      case AppView.fuelReturn:
        return FuelReturnScreen(
          onBack: () => setState(() => _currentView = AppView.attendantHome),
          onSuccess: () => setState(() => _currentView = AppView.attendantHome),
        );

      case AppView.verifySubmission:
        return VerifySubmissionScreen(
          showBackButton: _currentView != _homeViewForRole(),
          onBack: () => setState(() {
            _currentView = (state.currentUser.role == UserRole.cashier ||
                    _cashierWorkspace)
                ? AppView.dailyCashCount
                : AppView.managerDashboard;
          }),
          onVerified: () =>
              setState(() => _currentView = AppView.dailyCashCount),
          onOpenExpenseEntry: null,
        );

      case AppView.dailyCashCount:
        return DailyCashCountScreen(
          onBack: () => setState(() {
            _currentView = (state.currentUser.role == UserRole.cashier ||
                    _cashierWorkspace)
                ? AppView.verifySubmission
                : AppView.managerDashboard;
          }),
          onOpenExpenseEntry: null,
        );

      case AppView.expenseEntry:
        return ExpenseEntryScreen(
          onBack: () => setState(() {
            _currentView = (state.currentUser.role == UserRole.cashier ||
                    _cashierWorkspace)
                ? AppView.dailyCashCount
                : (state.currentUser.role == UserRole.director
                    ? AppView.companyReports
                    : AppView.managerDashboard);
          }),
          onSuccess: () => setState(() {
            _currentView = (state.currentUser.role == UserRole.cashier ||
                    _cashierWorkspace)
                ? AppView.dailyCashCount
                : (state.currentUser.role == UserRole.director
                    ? AppView.companyReports
                    : AppView.managerDashboard);
          }),
        );

      case AppView.tankDip:
        return TankDipScreen(
          onBack: () => setState(() => _currentView = _homeViewForRole()),
          onSuccess: () =>
              setState(() => _currentView = AppView.managerDashboard),
        );

      case AppView.fuelDelivery:
        return FuelDeliveryScreen(
          onBack: () => setState(() => _currentView = _homeViewForRole()),
          onSuccess: () =>
              setState(() => _currentView = AppView.managerDashboard),
        );

      case AppView.managerDashboard:
        return ManagerDashboardScreen(
          onOpenVerificationQueue: () => _navigateTo(AppView.verifySubmission),
          onOpenCashCount: () => _navigateTo(AppView.dailyCashCount),
          onOpenCreditCustomers: () =>
              setState(() => _currentView = AppView.creditCustomers),
          onOpenTankDip: state.currentUser.canRecordDailyDip
              ? () => _navigateTo(AppView.tankDip)
              : null,
          onOpenFuelDelivery: () =>
              setState(() => _currentView = AppView.fuelDelivery),
          onOpenStaffManagement: () =>
              setState(() => _currentView = AppView.staffManagement),
          onOpenExpenseEntry: state.currentUser.role == UserRole.director
              ? null
              : () => _navigateTo(AppView.expenseEntry),
          onLogout: _logout,
        );

      case AppView.priceChange:
        return PriceChangeScreen(
          onBack: () => setState(() => _currentView = _homeViewForRole()),
          onSuccess: () =>
              setState(() => _currentView = AppView.managerDashboard),
        );

      case AppView.salaryLedger:
        return AttendantSalaryLedgerScreen(
          onBack: () => setState(() => _currentView = _homeViewForRole()),
        );

      case AppView.bankDeposits:
        return BankDepositVerificationScreen(
          onBack: () => setState(() => _currentView = _homeViewForRole()),
        );

      case AppView.creditCustomers:
        return CreditCustomersScreen(
          onBack: () => setState(() => _currentView = _homeViewForRole()),
        );

      case AppView.companyReports:
        return CompanyReportsScreen(
          onBack: () => setState(() => _currentView = _homeViewForRole()),
          onOpenStationSetup: () =>
              setState(() => _currentView = AppView.stationSetup),
          onOpenStaffManagement: () =>
              setState(() => _currentView = AppView.staffManagement),
          onOpenExpenseEntry: null,
          onOpenCompanySetup: () =>
              setState(() => _currentView = AppView.companySetup),
        );

      case AppView.stationSetup:
        return StationSetupScreen(
          onBack: () => setState(() => _currentView = AppView.companyReports),
        );

      case AppView.staffManagement:
        return StaffManagementScreen(
          onBack: () => setState(() {
            _currentView = state.currentUser.role == UserRole.director
                ? AppView.companyReports
                : AppView.managerDashboard;
          }),
        );
    }
  }

  String _viewName(AppView view) {
    switch (view) {
      case AppView.adminCashHandovers:
        return 'Cash handovers';
      case AppView.salaryPayments:
        return 'Salary payments';
      case AppView.companyOverview:
        return 'All stations';
      case AppView.staffRecords:
        return 'My records';
      case AppView.pumpAssignments:
        return 'Assign shift pumps';
      case AppView.login:
        return '01 Login';
      case AppView.attendantHome:
        return '02 Attendant Home';
      case AppView.closingReadings:
        return '04 Closing Readings';
      case AppView.remittance:
        return '05 Remittance';
      case AppView.creditSale:
        return '06 Credit Sale (Pump)';
      case AppView.fuelReturn:
        return '07 Fuel Return / Calibration';
      case AppView.verifySubmission:
        return '09 Verify Submission';
      case AppView.dailyCashCount:
        return '10 Cash Count';
      case AppView.expenseEntry:
        return '11 Record Expense';
      case AppView.tankDip:
        return '12 Tank Dip Audit';
      case AppView.fuelDelivery:
        return '13 Fuel Delivery (Waybill)';
      case AppView.managerDashboard:
        return '17 Manager Dashboard';
      case AppView.priceChange:
        return '18 Fuel prices';
      case AppView.salaryLedger:
        return '19 Salary Deductions';
      case AppView.bankDeposits:
        return '20 Bank Deposits';
      case AppView.creditCustomers:
        return '21 Credit Ledgers';
      case AppView.companyReports:
        return '22 Station Financial Overview';
      case AppView.stationSetup:
        return '23 Forecourt & Station Setup';
      case AppView.staffManagement:
        return '24 Staff & Attendants';
      case AppView.companySetup:
        return 'Company onboarding';
    }
  }

  IconData _viewIcon(AppView view) {
    switch (view) {
      case AppView.adminCashHandovers:
        return Icons.move_to_inbox_outlined;
      case AppView.salaryPayments:
        return Icons.payments_outlined;
      case AppView.companyOverview:
        return Icons.domain;
      case AppView.staffRecords:
        return Icons.person_outline;
      case AppView.pumpAssignments:
        return Icons.assignment_ind_outlined;
      case AppView.login:
        return Icons.pin_drop;
      case AppView.attendantHome:
        return Icons.local_gas_station;
      case AppView.closingReadings:
        return Icons.speed;
      case AppView.remittance:
        return Icons.receipt_long;
      case AppView.creditSale:
        return Icons.credit_card;
      case AppView.fuelReturn:
        return Icons.replay;
      case AppView.verifySubmission:
        return Icons.fact_check;
      case AppView.dailyCashCount:
        return Icons.point_of_sale;
      case AppView.expenseEntry:
        return Icons.money_off;
      case AppView.tankDip:
        return Icons.straighten;
      case AppView.fuelDelivery:
        return Icons.local_shipping;
      case AppView.managerDashboard:
        return Icons.dashboard;
      case AppView.priceChange:
        return Icons.price_change;
      case AppView.salaryLedger:
        return Icons.badge;
      case AppView.bankDeposits:
        return Icons.account_balance;
      case AppView.creditCustomers:
        return Icons.groups;
      case AppView.companyReports:
        return Icons.insert_chart;
      case AppView.stationSetup:
        return Icons.settings_suggest;
      case AppView.staffManagement:
        return Icons.badge_outlined;
      case AppView.companySetup:
        return Icons.domain_add_outlined;
    }
  }
}
