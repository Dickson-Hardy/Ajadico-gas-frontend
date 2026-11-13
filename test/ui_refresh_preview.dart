import 'package:ajadico_gas/features/shell/app_shell.dart';
import 'package:ajadico_gas/features/auth/login_screen.dart';
import 'package:ajadico_gas/models/credit_customer.dart';
import 'package:ajadico_gas/models/bank_deposit.dart';
import 'package:ajadico_gas/features/cashier/bank_deposit_dialog.dart';
import 'package:ajadico_gas/features/attendant/pump_expense_screen.dart';
import 'package:ajadico_gas/features/attendant/fuel_return_screen.dart';
import 'package:ajadico_gas/features/attendant/credit_sale_screen.dart';
import 'package:ajadico_gas/features/credit/credit_customers_screen.dart';
import 'package:ajadico_gas/features/admin/attendant_salary_ledger_screen.dart';
import 'package:ajadico_gas/features/admin/company_reports_screen.dart';
import 'package:ajadico_gas/features/admin/bank_deposit_verification_screen.dart';
import 'package:ajadico_gas/features/admin/staff_management_screen.dart';
import 'package:ajadico_gas/features/manager/tank_dip_screen.dart';
import 'package:ajadico_gas/features/manager/fuel_delivery_screen.dart';
import 'package:ajadico_gas/features/manager/expense_entry_screen.dart';
import 'package:ajadico_gas/features/admin/price_change_screen.dart';
import 'package:ajadico_gas/features/cashier/daily_cash_count_screen.dart';
import 'package:ajadico_gas/features/manager/tank_connections_dialog.dart';
import 'package:ajadico_gas/features/manager/tank_changeover_dialog.dart';
// Local visual QA only. Uses the real screens with isolated example data.
// Never build this entrypoint for release or publish its example data.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/features/onboarding/company_setup_screen.dart';
import 'package:ajadico_gas/features/attendant/attendant_home_screen.dart';
import 'package:ajadico_gas/features/attendant/closing_readings_screen.dart';
import 'package:ajadico_gas/features/attendant/remittance_screen.dart';
import 'package:ajadico_gas/features/cashier/verify_submission_screen.dart';
import 'package:ajadico_gas/features/manager/manager_dashboard_screen.dart';
import 'package:ajadico_gas/models/company_onboarding.dart';
import 'package:ajadico_gas/models/operations_policy.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

Future<void> main() async {
  if (kReleaseMode) throw StateError('Visual QA is not a release entrypoint');
  WidgetsFlutterBinding.ensureInitialized();
  SemanticsBinding.instance.ensureSemantics();
  final page = Uri.base.queryParameters['screen'] ?? Uri.base.fragment;
  final state = StationAppState.instance;
  await state.initializeLocalPersistence();
  OfflineSyncService.instance.stopPeriodicCheckForTesting();
  OfflineSyncService.instance.setConnectivityForTesting(false);

  final role = switch (page) {
    'attendant' || 'closing' => UserRole.attendant,
    'cashier' || 'cash-count' => UserRole.cashier,
    'responsibilities' ||
    'manager' ||
    'dips' ||
    'delivery' ||
    'expense' =>
      UserRole.manager,
    'connections' => UserRole.manager,
    'switch' => UserRole.manager,
    _ => UserRole.director,
  };
  state.switchStation(
      const Station(id: 'qa-station', code: 'QA', name: 'Main Station'),
      refresh: false);
  final user = UserProfile(
      id: 'qa-${role.name}',
      displayName: 'Design preview',
      fullName: 'Design preview',
      role: role,
      cashierEnabled: role == UserRole.manager,
      stationId: 'qa-station',
      stationName: 'Main Station');
  state.setCurrentUser(user);
  state.applyOperationsPolicy(OperationsPolicy(
    revision: 1,
    cashierApprovalLimit: 10000,
    managerApprovalLimit: 50000,
    expenseCategories: ['Maintenance', 'Stationery', 'Security', 'Fuel'],
  ));
  state.tanks.addAll([
    LiveTankStock(
        code: 'T1',
        product: 'PMS',
        capacity: 45000,
        bookStock: 8420,
        physicalDip: 8180,
        lastDipTime: DateTime(2026, 10, 26)),
    LiveTankStock(
        code: 'T2',
        product: 'AGO',
        capacity: 30000,
        bookStock: 5100,
        physicalDip: 5100,
        lastDipTime: DateTime(2026, 10, 26)),
  ]);
  if (page == 'connections' || page == 'switch') {
    state.tanks[0].isInterlocked = true;
    state.tanks[0].supplyGroup = 'PMS connection';
    state.tanks[1].isInterlocked = true;
    state.tanks[1].supplyGroup = 'AGO connection';
    state.tanks.addAll([
      LiveTankStock(
          code: 'T3',
          product: 'PMS',
          capacity: 45000,
          bookStock: 8000,
          physicalDip: 8000,
          lastDipTime: DateTime(2026, 10, 26),
          isInterlocked: true,
          supplyGroup: 'PMS connection',
          isActiveSupply: false),
      LiveTankStock(
          code: 'T4',
          product: 'AGO',
          capacity: 30000,
          bookStock: 6000,
          physicalDip: 6000,
          lastDipTime: DateTime(2026, 10, 26),
          isInterlocked: true,
          supplyGroup: 'AGO connection',
          isActiveSupply: false),
    ]);
  }
  state.nozzles.addAll([
    NozzleItem(
        id: 'qa-nozzle-1',
        displayName: 'Nozzle 01',
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 48210,
        pricePerLitre: 1000,
        isOpeningConfirmed: true),
    NozzleItem(
        id: 'qa-nozzle-2',
        displayName: 'Nozzle 02',
        nozzleNumber: 2,
        productName: 'AGO',
        tankCode: 'T2',
        openingReading: 25450,
        pricePerLitre: 1200,
        isOpeningConfirmed: true),
  ]);
  if (page == 'cashier' || page == 'manager') {
    for (var i = 0; i < 3; i++) {
      state.addSubmissionForTesting(ShiftSubmission(
          id: 'qa-handover-$i',
          attendantName: ['Adewale O.', 'Bola A.', 'Chika E.'][i],
          attendantId: 'qa-attendant-$i',
          shiftType: 'Morning',
          submittedAt: DateTime(2026, 10, 26, 10 - i),
          nozzles: state.nozzles,
          expectedSalesValue: 420000,
          cashDeclared: 250000,
          posCardDeclared: 100000,
          posTransferDeclared: 20000,
          bankTransferDeclared: 0,
          creditSalesDeclared: 50000,
          evidencePhotos: const []));
    }
  }
  if (page == 'connections' || page == 'switch')
    state.nozzles.addAll([
      NozzleItem(
          id: 'qa-nozzle-3',
          displayName: 'PMS Pump 2',
          nozzleNumber: 3,
          productName: 'PMS',
          tankCode: 'T1',
          openingReading: 10000,
          pricePerLitre: 1000),
      NozzleItem(
          id: 'qa-nozzle-4',
          displayName: 'AGO Pump 2',
          nozzleNumber: 4,
          productName: 'AGO',
          tankCode: 'T2',
          openingReading: 12000,
          pricePerLitre: 1200),
    ]);
  if (page == 'remaining') {
    state.creditCustomers.add(const CreditCustomer(
        id: 'qa-credit',
        name: 'Example fleet account',
        outstanding: 125000,
        lastRepayment: '20 Oct 2026',
        dueDate: '31 Oct 2026',
        status: CustomerCreditStatus.current));
    state.addDepositForTesting(BankDepositRecord(
        id: 'qa-deposit',
        stationId: 'qa-station',
        stationName: 'Main Station',
        amount: 250000,
        cashierName: 'Example cashier',
        bankName: 'Example bank',
        handedOverAt: DateTime(2026, 10, 27, 10),
        tellerNumber: 'EXAMPLE-001'));
  }
  if (page == 'access')
    state.setStaffForTesting([
      const UserProfile(
          id: 'qa-existing-manager',
          displayName: 'Example manager',
          fullName: 'Example manager',
          role: UserRole.manager,
          stationId: 'qa-station',
          stationName: 'Main Station',
          cashierEnabled: true)
    ]);
  runApp(MaterialApp(
      title: 'Ajadico UI preview — example data',
      theme: AppTheme.lightTheme,
      home: Builder(builder: (context) {
        void back() => Navigator.of(context).maybePop();
        void open(Widget screen) => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));
        switch (page) {
          case 'responsibilities':
            return _SignedInPreview(user: user);
          case 'access':
            return StaffManagementScreen(onBack: back);
          case 'remaining':
            return Scaffold(
              appBar:
                  AppBar(title: const Text('Remaining screens · example data')),
              body: ListView(padding: const EdgeInsets.all(24), children: [
                for (final entry in <String, Widget>{
                  'People and access': StaffManagementScreen(onBack: back),
                  'Customer credit': CreditCustomersScreen(onBack: back),
                  'Confirm bank deposits':
                      BankDepositVerificationScreen(onBack: back),
                  'Company reports': CompanyReportsScreen(onBack: back),
                  'Pay and shift differences':
                      AttendantSalaryLedgerScreen(onBack: back),
                  'Credit sale':
                      CreditSaleScreen(onBack: back, onSuccess: back),
                  'Fuel returns':
                      FuelReturnScreen(onBack: back, onSuccess: back),
                  'Shift expenses':
                      PumpExpenseScreen(onBack: back, onSuccess: back),
                  'Shift handover':
                      RemittanceScreen(onBack: back, onSubmitSuccess: back),
                }.entries)
                  ListTile(
                      title: Text(entry.key),
                      trailing: const Icon(Icons.arrow_forward),
                      onTap: () => open(entry.value)),
                ListTile(
                    title: const Text('Cash for bank deposit'),
                    trailing: const Icon(Icons.arrow_forward),
                    onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => BankDepositDialog(
                            availableCash: 250000, onDepositRecorded: () {}))),
              ]),
            );
          case 'forms':
            return Scaffold(
              appBar:
                  AppBar(title: const Text('Updated screens · example data')),
              body: ListView(padding: const EdgeInsets.all(24), children: [
                for (final entry in <String, Widget>{
                  'Tank dips': TankDipScreen(onBack: back, onSuccess: back),
                  'Fuel delivery':
                      FuelDeliveryScreen(onBack: back, onSuccess: back),
                  'Station expense':
                      ExpenseEntryScreen(onBack: back, onSuccess: back),
                  'Fuel prices':
                      PriceChangeScreen(onBack: back, onSuccess: back),
                  'Cash count': DailyCashCountScreen(onBack: back),
                  'Closing readings': ClosingReadingsScreen(
                      onBack: back, onSubmitSuccess: back),
                }.entries)
                  ListTile(
                      title: Text(entry.key),
                      trailing: const Icon(Icons.arrow_forward),
                      onTap: () => open(entry.value)),
              ]),
            );
          case 'attendant':
            return AttendantHomeScreen(
                user: user,
                onLogout: back,
                onOpenClosingReadings: () => open(
                    ClosingReadingsScreen(onBack: back, onSubmitSuccess: back)),
                onOpenRemittance: () => open(
                    RemittanceScreen(onBack: back, onSubmitSuccess: back)));
          case 'dips':
            return TankDipScreen(onBack: back, onSuccess: back);
          case 'delivery':
            return FuelDeliveryScreen(onBack: back, onSuccess: back);
          case 'expense':
            return ExpenseEntryScreen(onBack: back, onSuccess: back);
          case 'prices':
            return PriceChangeScreen(onBack: back, onSuccess: back);
          case 'cash-count':
            return DailyCashCountScreen(onBack: back);
          case 'closing':
            return ClosingReadingsScreen(onBack: back, onSubmitSuccess: back);
          case 'cashier':
            return VerifySubmissionScreen(onBack: back, onVerified: back);
          case 'connections':
            return Scaffold(
                body: Center(
                    child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 640, maxHeight: 820),
                        child: TankConnectionsDialog(state: state))));
          case 'switch':
            return Scaffold(
                body: Center(
                    child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 680, maxHeight: 850),
                        child: TankChangeoverDialog(state: state))));
          case 'manager':
            return ManagerDashboardScreen(
                onLogout: back,
                onOpenVerificationQueue: () => open(
                    VerifySubmissionScreen(onBack: back, onVerified: back)),
                onOpenCashCount: back,
                onOpenCreditCustomers: back);
          default:
            return CompanySetupScreen.forTesting(
                onContinue: back,
                onSignOut: back,
                statusLoader: () async => CompanyOnboarding.fromJson({
                      'workspace': {'company_name': 'Ajadico Energy'},
                      'policy_configured': true
                    }));
        }
      })));
}

// Exercise the actual production shell using the same login callback as widget tests.
// This entrypoint is debug-only and never initializes Supabase.
class _SignedInPreview extends StatefulWidget {
  const _SignedInPreview({required this.user});
  final UserProfile user;
  @override
  State<_SignedInPreview> createState() => _SignedInPreviewState();
}

class _SignedInPreviewState extends State<_SignedInPreview> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void login(Element element) {
        if (element.widget case LoginScreen screen) {
          screen.onLoginSuccess(widget.user);
          return;
        }
        element.visitChildElements(login);
      }

      (context as Element).visitChildElements(login);
    });
  }

  @override
  Widget build(BuildContext context) => const AppShell();
}
