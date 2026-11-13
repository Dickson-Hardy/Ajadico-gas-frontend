// Local visual review only. Never use this entrypoint in a production build.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/features/admin/admin_cash_and_salary_screen.dart';
import 'package:ajadico_gas/features/admin/company_overview_screen.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

Future<void> main() async {
  if (kReleaseMode)
    throw StateError('Example data is not a release entrypoint');
  WidgetsFlutterBinding.ensureInitialized();
  SemanticsBinding.instance.ensureSemantics();
  final state = StationAppState.instance;
  await state.initializeLocalPersistence();
  OfflineSyncService.instance.stopPeriodicCheckForTesting();
  OfflineSyncService.instance.setConnectivityForTesting(false);
  state.switchStation(
      const Station(
          id: 'example-station', code: 'EXAMPLE', name: 'Main Station'),
      refresh: false);
  final role = Uri.base.queryParameters['role'] == 'cashier'
      ? UserRole.cashier
      : UserRole.director;
  state.setCurrentUser(UserProfile(
      id: 'example-admin',
      displayName: 'Amina Bello',
      fullName: 'Amina Bello',
      role: role,
      stationName: 'Main Station'));
  runApp(MaterialApp(
      title: 'Ajadico role preview · example data',
      theme: AppTheme.lightTheme,
      home: const _Preview()));
}

class _Preview extends StatefulWidget {
  const _Preview();
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  String page = Uri.base.queryParameters['screen'] ?? 'overview';
  final data = <String, dynamic>{
    'admins': [
      {'id': 'example-admin', 'name': 'Amina Bello'},
      {'id': 'example-admin2', 'name': 'Tunde Okafor'}
    ],
    'staff': [
      {
        'id': 'example-staff',
        'name': 'Chika Eze',
        'role': 'attendant',
        'amount': 69000
      }
    ],
    'handovers': [
      {
        'id': 'example-cash',
        'stations': {'name': 'Main Station'},
        'sender_name': 'Bola Adeyemi · Cashier',
        'recipient_id': 'example-admin',
        'recipient_name': 'Amina Bello',
        'amount': 280000,
        'business_date': '2026-11-03',
        'created_at': '3 Nov 2026, 18:15',
        'status': 'pending',
        'notes': 'End-of-day cash · Receipt MAIN-103'
      },
      {
        'id': 'example-cash2',
        'stations': {'name': 'Ikeja Station'},
        'sender_name': 'David James · Manager',
        'recipient_id': 'example-admin2',
        'recipient_name': 'Tunde Okafor',
        'amount': 400000,
        'business_date': '2026-11-03',
        'created_at': '3 Nov 2026, 18:30',
        'status': 'pending',
        'notes': 'End-of-day cash · Receipt IKJ-087'
      },
    ],
    'salaries': [
      {
        'id': 'example-salary',
        'stations': {'name': 'Main Station'},
        'employee_name': 'Chika Eze',
        'amount': 69000,
        'period_start': '2026-11-01',
        'approved_by_name': 'Amina Bello',
        'approved_at': '3 Nov 2026, 10:00',
        'approval_note':
            'November salary. Approved shift differences included.',
        'status': 'approved'
      },
      {
        'id': 'example-salary2',
        'stations': {'name': 'Main Station'},
        'employee_name': 'Bola Adeyemi',
        'amount': 85000,
        'period_start': '2026-11-01',
        'approved_by_name': 'Tunde Okafor',
        'approved_at': '3 Nov 2026, 10:00',
        'approval_note': 'November salary',
        'status': 'paid',
        'paid_by_name': 'Amina Bello',
        'paid_at': '3 Nov 2026, 12:00',
        'payment_source': 'bank_transfer',
        'payment_reference': 'SAL-2026-11-002'
      },
    ],
  };
  @override
  Widget build(BuildContext context) {
    void go(String next) => setState(() => page = next);
    return Scaffold(
        bottomNavigationBar: Material(
            child: SafeArea(
                child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text('LOCAL PREVIEW · EXAMPLE DATA')),
                          TextButton(
                              onPressed: () => go('overview'),
                              child: const Text('All stations')),
                          TextButton(
                              onPressed: () => go('cash'),
                              child: const Text('Cash handovers')),
                          TextButton(
                              onPressed: () => go('salary'),
                              child: const Text('Salary payments')),
                        ])))),
        body: page == 'overview'
            ? CompanyOverviewScreen(
                onSetup: () {},
                onPeople: () {},
                onStation: (_) {},
                onHandovers: () => go('cash'),
                onSalaries: () => go('salary'),
                loader: () async => {
                      'business_date': '2026-11-03',
                      'stations': [
                        {
                          'id': 'example-station',
                          'code': 'MAIN',
                          'name': 'Main Station',
                          'is_active': true,
                          'today_sales': 420000,
                          'reported_cash_today': 280000,
                          'stock_litres': 18000,
                          'pending_handovers': 2,
                          'pending_deposits': 250000,
                          'pending_admin_handovers': 1,
                          'salary_payments_due': 1,
                          'customer_credit': 30000,
                          'last_safe_count': {
                            'amount': 350000,
                            'business_date': '2026-11-02'
                          },
                          'active_shifts': 2,
                          'pumps': 4,
                          'dips_missing': 2
                        },
                        {
                          'id': 'example-station2',
                          'code': 'IKEJA',
                          'name': 'Ikeja Station',
                          'is_active': true,
                          'today_sales': 650000,
                          'reported_cash_today': 400000,
                          'stock_litres': 26000,
                          'pending_handovers': 1,
                          'pending_deposits': 0,
                          'pending_admin_handovers': 1,
                          'salary_payments_due': 0,
                          'customer_credit': 45000,
                          'last_safe_count': null,
                          'active_shifts': 3,
                          'pumps': 6,
                          'dips_missing': 0
                        },
                      ]
                    })
            : AdminCashAndSalaryScreen(
                key: ValueKey(page),
                salaries: page == 'salary',
                onBack: () => go('overview'),
                loader: (_, __, ___) async => data,
                action: (operation, entry) async {
                  if (operation == 'review') {
                    final row = (data['handovers'] as List)
                        .cast<Map>()
                        .firstWhere((r) => r['id'] == entry['id']);
                    row.addAll(entry);
                  }
                  if (operation == 'pay') {
                    final row = (data['salaries'] as List)
                        .cast<Map>()
                        .firstWhere((r) => r['id'] == entry['id']);
                    row.addAll({
                      ...entry,
                      'status': 'paid',
                      'paid_by_name': 'Amina Bello',
                      'paid_at': '3 Nov 2026'
                    });
                  }
                }));
  }
}
