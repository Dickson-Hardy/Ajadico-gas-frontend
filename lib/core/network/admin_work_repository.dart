import '../../models/user_profile.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_repository.dart';

/// Custody confirmations and salary payments require a server acknowledgement.
/// They are never optimistically marked complete or replayed under another user.
class AdminWorkRepository {
  AdminWorkRepository({SupabaseRepository? repository})
      : repository = repository ?? SupabaseRepository.instance;
  final SupabaseRepository repository;

  void _requireConnection() {
    if (!repository.isConnected) {
      throw StateError(
          'Connect to load and save cash handovers and salary payments.');
    }
  }

  Future<Map<String, dynamic>> load(
      String stationId, DateTime period, UserRole role) async {
    _requireConnection();
    final session = repository.snapshotForAuthenticatedSession();
    if (session == null)
      throw StateError('Sign in again to load these records.');
    final options = await session.client.rpc('app_admin_work_options', params: {
      'p_station_id': stationId,
      'p_period': DateFormat('yyyy-MM-dd').format(period),
    });
    var pendingHandovers = session.client
        .from('branch_cash_handovers')
        .select('*, stations(name)')
        .neq('status', 'confirmed');
    var completedHandovers = session.client
        .from('branch_cash_handovers')
        .select('*, stations(name)')
        .eq('status', 'confirmed');
    if (role != UserRole.director) {
      pendingHandovers = pendingHandovers.eq('station_id', stationId);
      completedHandovers = completedHandovers.eq('station_id', stationId);
    }
    final cash = [
      ...await pendingHandovers.order('created_at', ascending: false),
      ...await completedHandovers
          .order('created_at', ascending: false)
          .limit(200),
    ];
    final salaries = role == UserRole.manager
        ? <dynamic>[]
        : await session.client
            .from('salary_payment_authorizations')
            .select('*, stations(name)')
            .eq('station_id', stationId)
            .eq('period_start', DateFormat('yyyy-MM-dd').format(period))
            .order('approved_at', ascending: false);
    return {
      ...Map<String, dynamic>.from(options as Map),
      'handovers': cash,
      'salaries': salaries
    };
  }

  Future<void> execute(String operation, Map<String, dynamic> entry) async {
    _requireConnection();
    const functions = {
      'handover': 'app_create_admin_cash_handover',
      'review': 'app_review_admin_cash_handover',
      'approve': 'app_approve_salary_payment',
      'pay': 'app_pay_approved_salary',
    };
    final function = functions[operation];
    if (function == null) throw ArgumentError('Unknown operation');
    final session = repository.snapshotForAuthenticatedSession();
    if (session == null) throw StateError('Sign in again before saving.');
    try {
      await session.client.rpc(function, params: {'p_entry': entry});
    } on PostgrestException catch (error) {
      throw StateError(['P0001', '42501'].contains(error.code)
          ? error.message
          : 'Could not save. Refresh the records and check your connection.');
    }
  }
}
