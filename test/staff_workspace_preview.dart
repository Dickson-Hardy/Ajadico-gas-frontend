import 'package:ajadico_gas/features/cashier/verify_submission_screen.dart';
import 'package:ajadico_gas/models/interim_cash_drop.dart';
// Local visual QA only. Example data is never connected to production.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/features/admin/company_overview_screen.dart';
import 'package:ajadico_gas/features/staff/staff_records_screen.dart';
import 'package:ajadico_gas/features/manager/pump_assignments_screen.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

Future<void> main() async {
  if (kReleaseMode) throw StateError('Visual QA is not a release entrypoint');
  WidgetsFlutterBinding.ensureInitialized();
  SemanticsBinding.instance.ensureSemantics();
  final state = StationAppState.instance;
  await state.initializeLocalPersistence();
  OfflineSyncService.instance.stopPeriodicCheckForTesting();
  OfflineSyncService.instance.setConnectivityForTesting(false);
  state.switchStation(
      const Station(id: 'qa', code: 'MAIN', name: 'Main Station'),
      refresh: false);
  final page = Uri.base.queryParameters['screen'] ?? 'overview';
  state.setCurrentUser(UserProfile(
      id: 'qa-user',
      displayName: 'Design preview',
      fullName: 'Design preview',
      role: page == 'records' || page == 'cash-correction'
          ? UserRole.attendant
          : page == 'assignments'
              ? UserRole.manager
              : page == 'cash-review'
                  ? UserRole.cashier
                  : UserRole.director,
      stationId: 'qa',
      stationName: 'Main Station'));
  if (page == 'cash-review') {
    state.clearSubmissionsForTesting();
    state.clearCashDropsForTesting();
    state.addCashDropForTesting(InterimCashDrop(
        id: 'qa-cash',
        stationId: 'qa',
        attendantId: 'qa-staff',
        attendantName: 'Amina Bello (example)',
        amount: 50000,
        pumpNames: const ['PMS Pump 1 · PMS', 'PMS Pump 2 · PMS'],
        createdAt: DateTime.now(),
        shiftId: 'qa-shift'));
  }
  runApp(MaterialApp(
      title: 'Ajadico staff workspace QA — example data',
      theme: AppTheme.lightTheme,
      home: Builder(builder: (context) {
        void back() => Navigator.of(context).maybePop();
        if (page == 'cash-correction')
          return StaffRecordsScreen(
              onBack: back,
              loader: (_, __) async => {
                    'profile': {
                      'full_name': 'Amina Bello (example)',
                      'base_salary': 70000
                    },
                    'sales_total': 0,
                    'shifts': [],
                    'adjustments': [],
                    'payroll': [],
                    'cash_submissions': [
                      {
                        'id': 'qa-cash',
                        'station_id': 'qa',
                        'attendant_id': 'qa-user',
                        'attendant_name': 'Amina Bello (example)',
                        'pump_names': ['PMS Pump 1 · PMS', 'PMS Pump 2 · PMS'],
                        'shift_id': 'qa-shift',
                        'amount': 50000,
                        'original_amount': 50000,
                        'counted_amount': 48000,
                        'needs_correction': true,
                        'revision': 1,
                        'status': 'pending',
                        'created_at': DateTime.now().toIso8601String(),
                        'review_note':
                            'Only 48,000 was counted. Please check the submission.',
                        'review_history': [
                          {
                            'operation': 'CASH_FLAG',
                            'actor_name': 'Cashier (example)',
                            'recorded_at': DateTime.now().toIso8601String(),
                            'details': {
                              'claimed': 50000,
                              'counted': 48000,
                              'difference': -2000,
                              'note': 'Only 48,000 was counted.'
                            }
                          }
                        ]
                      }
                    ]
                  });
        if (page == 'cash-review')
          return VerifySubmissionScreen(
              onBack: back, onVerified: () {}, showBackButton: false);
        if (page == 'records')
          return StaffRecordsScreen(
              onBack: back,
              loader: (_, __) async => {
                    'profile': {
                      'id': 'qa-user',
                      'full_name': 'Adewale O.',
                      'base_salary': 70000
                    },
                    'sales_total': 1460000,
                    'shifts': [
                      {
                        'id': 'qa-shift',
                        'created_at': '2026-10-28T11:30:00Z',
                        'status': 'submitted',
                        'expected_sales_value': 420000,
                        'variance': -1000,
                        'cash_declared': 280000,
                        'pos_card_declared': 100000,
                        'pos_transfer_declared': 0,
                        'bank_transfer_declared': 10000,
                        'credit_sales_declared': 30000,
                        'pumps': [
                          {
                            'name': 'PMS Pump 1',
                            'opening': 48210,
                            'closing': 48630,
                            'litres': 420
                          }
                        ]
                      }
                    ],
                    'adjustments': [
                      {
                        'id': 'qa-shortage',
                        'adjustment_type': 'shortage',
                        'status': 'Pending Review',
                        'amount': 1000,
                        'created_at': '2026-10-28T11:30:00Z'
                      }
                    ],
                    'payroll': []
                  });
        if (page == 'assignments')
          return PumpAssignmentsScreen(
              onBack: back,
              loader: (_, __, ___) async => {
                    'staff': [
                      {'id': 'qa-staff', 'name': 'Adewale O.'},
                      {'id': 'qa-staff2', 'name': 'Bola A.'}
                    ],
                    'pumps': [
                      {
                        'id': 'qa-p1',
                        'name': 'PMS Pump 1',
                        'product': 'PMS',
                        'meter': 48210
                      },
                      {
                        'id': 'qa-p2',
                        'name': 'AGO Pump 1',
                        'product': 'AGO',
                        'meter': 25450
                      }
                    ],
                    'assignments': []
                  },
              saver: (_, __, ___, ____, _____) async => true);
        return CompanyOverviewScreen(
            onSetup: back,
            onPeople: back,
            onStation: (_) {},
            loader: () async => {
                  'business_date': '2026-10-28',
                  'stations': [
                    {
                      'id': 'qa',
                      'code': 'MAIN',
                      'name': 'Main Station',
                      'is_active': true,
                      'today_sales': 420000,
                      'reported_cash_today': 280000,
                      'stock_litres': 18000,
                      'pending_handovers': 2,
                      'pending_deposits': 250000,
                      'customer_credit': 30000,
                      'last_safe_count': {
                        'amount': 350000,
                        'business_date': '2026-10-27'
                      },
                      'active_staff': 8,
                      'active_shifts': 2,
                      'pumps': 4,
                      'dips_missing': 2
                    },
                    {
                      'id': 'qa2',
                      'code': 'IKEJA',
                      'name': 'Ikeja Station',
                      'is_active': true,
                      'today_sales': 650000,
                      'reported_cash_today': 400000,
                      'stock_litres': 26000,
                      'pending_handovers': 1,
                      'pending_deposits': 0,
                      'customer_credit': 45000,
                      'last_safe_count': null,
                      'active_staff': 10,
                      'active_shifts': 3,
                      'pumps': 6,
                      'dips_missing': 0
                    }
                  ]
                });
      })));
}
