import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/bank_deposit.dart';
import '../../models/operations_policy.dart';
import '../../models/shift_adjustment.dart';
import '../../models/credit_customer.dart';
import '../../models/interim_cash_drop.dart';
import '../../models/monthly_payroll_settlement.dart';
import '../../models/nozzle.dart';
import '../../models/pos_transaction.dart';
import '../../models/station.dart';
import '../../models/user_profile.dart';
import '../config/supabase_config.dart';
import '../utils/business_day.dart';
import '../storage/evidence_reference.dart';
import '../notifications/forecourt_notification.dart';

class InvalidTabletPin implements Exception {}

class SupabaseRepository {
  static final SupabaseRepository instance = SupabaseRepository._internal();
  SupabaseRepository._internal();
  @visibleForTesting
  factory SupabaseRepository.forTesting(SupabaseClient client,
      {required String endpoint, required String publishableKey}) {
    if (kReleaseMode) throw StateError('Test repositories are disabled');
    return SupabaseRepository._internal()
      .._client = client
      .._isConnected = true
      .._baseUrl = endpoint
      .._publicKey = publishableKey;
  }
  String _baseUrl = SupabaseConfig.url;
  String _publicKey = SupabaseConfig.anonKey;

  SupabaseClient? _client;
  bool _isConnected = false;

  String? configurationError;
  bool get isConnected => _isConnected;
  SupabaseClient get client => _client ?? Supabase.instance.client;
  String? _snapshotAuthUserId;
  final Map<String, String> _directoryNames = {};
  Map<String, dynamic> _withDirectoryName(Map<String, dynamic> row) {
    if (row['profiles'] == null &&
        _directoryNames.containsKey(row['attendant_id'])) {
      row['profiles'] = {'display_name': _directoryNames[row['attendant_id']]};
    }
    return row;
  }

  String? get authUserId =>
      _snapshotAuthUserId ?? _client?.auth.currentUser?.id;
  Stream<String?> get authIdentityChanges =>
      client.auth.onAuthStateChange.map((event) => event.session?.user.id);

  /// The branch this tablet is acting for.
  ///
  /// Every role uses a verified staff session. These headers supply branch
  /// context only; authorization is resolved from profiles.auth_user_id. See
  /// supabase/migrations/20261022_branch_scoped_rls.sql.
  String? _requestStationCode;
  String? _requestStationId;

  /// Stamp (or clear) the active branch on every PostgREST request.
  void setRequestStation({String? code, String? id}) {
    _requestStationCode = (code ?? '').trim();
    _requestStationId = (id ?? '').trim();
    _applyRequestStationHeaders();
  }

  void _applyRequestStationHeaders() {
    final client = _client;
    if (client == null) return;
    final code = _requestStationCode ?? '';
    final id = _requestStationId ?? '';
    // Context is copied to both clients; RLS independently verifies membership.
    for (final headers in <Map<String, String>>{
      client.rest.headers,
      client.storage.headers,
    }) {
      if (code.isEmpty) {
        headers.remove('x-ajadico-station');
      } else {
        headers['x-ajadico-station'] = code;
      }
      if (id.isEmpty) {
        headers.remove('x-ajadico-station-id');
      } else {
        headers['x-ajadico-station-id'] = id;
      }
    }
  }

  /// Freeze the JWT for one replay batch; switching users cannot change its actor.
  SupabaseRepository? snapshotForAuthenticatedSession() {
    final session = _client?.auth.currentSession;
    if (!_isConnected || session == null || session.isExpired) return null;
    final snapshot = SupabaseRepository._internal();
    snapshot._client = SupabaseClient(_baseUrl, _publicKey,
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    snapshot._isConnected = true;
    snapshot._snapshotAuthUserId = session.user.id;
    // Carry the same branch context as the live client.
    snapshot._requestStationCode = _requestStationCode;
    snapshot._requestStationId = _requestStationId;
    snapshot._applyRequestStationHeaders();
    return snapshot;
  }

  Future<void> closeSessionSnapshot() async => _client?.dispose();

  static final RegExp _uuidRe = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

  /// Client-side RFC-4122 v4 id so offline-created rows carry an id the
  /// uuid/text primary keys of every write table accept (and so queue
  /// retries stay idempotent).
  String generateUuid() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Hash a shared-tablet PIN before it is written to the database or parked
  /// in the offline outbox. The stored value is a SHA-256 hex digest, which
  /// the `attendant_pin_login` RPC compares with
  /// `encode(digest(pin, 'sha256'), 'hex')`. The plaintext PIN is never
  /// persisted at rest.
  static String hashPin(String pin) =>
      sha256.convert(utf8.encode(pin.trim())).toString();

  /// Resolve a station code (or an existing UUID) to its uuid (ids pass through).
  Future<String?> _resolveStationUuid(String idOrCode) async {
    if (_uuidRe.hasMatch(idOrCode)) return idOrCode;
    try {
      final st = await client
          .from('stations')
          .select('id')
          .eq('code', idOrCode)
          .maybeSingle();
      return st?['id'] as String?;
    } catch (e) {
      return null;
    }
  }

  /// Drop nulls (columns may predate a field) so queued payloads never
  /// reference columns the table lacks with explicit nulls.
  Map<String, dynamic> _cleanPayload(Map<String, dynamic> p) {
    final row = Map<String, dynamic>.from(p);
    row.removeWhere((_, v) => v == null);
    return row;
  }

  /// `shifts.shift_type` is a database enum with exactly two values:
  /// 'morning' and 'afternoon_evening'. The app talks about "Morning" and
  /// "Evening" shifts, so every writer has to translate before inserting.
  ///
  /// Returns null for a value that cannot be mapped safely: the insert then
  /// fails loudly on the enum instead of silently recording the wrong shift.
  static String? normalizeShiftType(String? raw) {
    final value = raw?.trim().toLowerCase() ?? '';
    if (value.isEmpty) return null;
    if (const {
      'morning',
      'am',
      'day',
      'day_shift',
      'day shift',
    }.contains(value)) {
      return 'morning';
    }
    if (const {
      'evening',
      'afternoon',
      'afternoon_evening',
      'afternoon evening',
      'afternoon-evening',
      'pm',
      'night',
      'night_shift',
    }.contains(value)) {
      return 'afternoon_evening';
    }
    return null;
  }

  /// Resolve a station code (or uuid) to its uuid and display name.
  Future<({String? id, String? name})?> _resolveStation(String idOrCode) async {
    if (idOrCode.trim().isEmpty) return null;
    try {
      final query = _uuidRe.hasMatch(idOrCode)
          ? client.from('stations').select('id,name').eq('id', idOrCode)
          : client.from('stations').select('id,name').eq('code', idOrCode);
      final st = await query.maybeSingle();
      if (st == null) return null;
      return (id: st['id'] as String?, name: st['name'] as String?);
    } catch (_) {
      return null;
    }
  }

  /// PostgREST reports a column the table does not have as 42703 with a
  /// message of the form "column <table>.<column> does not exist".
  static final RegExp _missingColumnRe =
      RegExp(r'column\s+[\w]+\.([\w]+)\s+does not exist');

  /// Insert a row while tolerating column drift between the documented
  /// schema and the deployed bootstrap. When the server rejects a column it
  /// does not have, the column is swapped for a known alias (or dropped when
  /// it is optional) and the insert is retried, so one drifted column can
  /// never block a business row. A duplicate key is a stored row.
  Future<({bool stored, bool inserted})> _insertTolerant(
    String table,
    Map<String, dynamic> row, {
    Map<String, List<String>> aliases = const {},
    Set<String> optional = const {},
    int maxAttempts = 6,
  }) async {
    var attempt = Map<String, dynamic>.from(row);
    for (var i = 0; i < maxAttempts; i++) {
      try {
        await client.from(table).insert(attempt);
        return (stored: true, inserted: true);
      } on PostgrestException catch (e) {
        // 23505 - the row already exists: the write is idempotent.
        if (e.code == '23505') return (stored: true, inserted: false);
        if (e.code != '42703')
          return (stored: _syncFailure(e), inserted: false);
        final missing = _missingColumnRe.firstMatch(e.message)?.group(1);
        if (missing == null) return (stored: false, inserted: false);
        final value = attempt[missing];
        final alias = (aliases[missing] ?? const <String>[]).firstWhere(
            (a) => a != missing && !attempt.containsKey(a),
            orElse: () => '');
        if (alias.isNotEmpty) {
          attempt = Map<String, dynamic>.from(attempt)
            ..remove(missing)
            ..[alias] = value;
        } else if (optional.contains(missing)) {
          attempt = Map<String, dynamic>.from(attempt)..remove(missing);
        } else {
          return (stored: false, inserted: false);
        }
      } catch (e) {
        return (stored: _syncFailure(e), inserted: false);
      }
    }
    return (stored: false, inserted: false);
  }

  /// Deterministic uuid derived from the identity of an evidence row, so a
  /// retried upload re-uses the same primary key instead of duplicating the
  /// proof on the remittance.
  String _stableEvidenceUuid(String remittanceId, String storagePath) {
    final digest = sha256.convert(utf8.encode('$remittanceId|$storagePath'));
    final hex = digest.toString().substring(0, 32);
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// '2026-10-08T14:03:11+00:00' -> '08 Oct 2026'
  String _formatDate(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return 'Unknown';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
  }

  /// Initialize Supabase connection
  Future<bool> initialize() async {
    configurationError = SupabaseConfig.configurationError;
    if (configurationError != null) return false;
    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.anonKey,
      );
      _client = Supabase.instance.client;
      _isConnected = true;
      return true;
    } catch (e) {
      _isConnected = false;
      return false;
    }
  }

  static const Duration connectivityProbeInterval = Duration(seconds: 30);
  DateTime? _lastProbeAt;
  bool? _lastProbeResult;

  /// Moment of the last connectivity probe (null when never probed).
  DateTime? get lastProbeAt => _lastProbeAt;

  /// Live reachability probe.
  ///
  /// [isConnected] only records that the client was initialised; it says
  /// nothing about whether the API is still reachable. This probe performs a
  /// cheap read and treats *any* server answer (including a permission
  /// error) as proof that the network path is up, because reaching the API
  /// is what matters for queue draining. Results are throttled so a polling
  /// heartbeat cannot turn into a request storm on a metered tablet link.
  Future<bool> probeConnectivity() async {
    final now = DateTime.now();
    final last = _lastProbeAt;
    if (last != null && now.difference(last) < connectivityProbeInterval) {
      return _lastProbeResult ?? false;
    }
    var reachable = false;
    if (_isConnected) {
      try {
        await client.from('stations').select('id').limit(1);
        reachable = true;
      } on PostgrestException catch (_) {
        // The API answered (denied, expired token, ...) - the link is up.
        reachable = true;
      } catch (_) {
        reachable = false;
      }
    }
    _lastProbeAt = now;
    _lastProbeResult = reachable;
    return reachable;
  }

  // ---------------------------------------------------------------------------
  // STATIONS & BRANCHES (Â§1, Â§2.1)
  // ---------------------------------------------------------------------------

  Future<OperationsPolicy?> fetchOperationsPolicy() async {
    if (!_isConnected) return null;
    try {
      final row = await client
          .from('operational_policy')
          .select()
          .eq('id', 'company')
          .maybeSingle();
      return row == null
          ? null
          : OperationsPolicy.fromJson(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  Future<OperationsPolicy?> configureOperationsPolicy({
    required double cashierLimit,
    required double managerLimit,
    required List<String> categories,
    required int expectedRevision,
  }) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return null;
    try {
      final row =
          await snapshot.client.rpc('configure_operational_policy', params: {
        'p_cashier_limit': cashierLimit,
        'p_manager_limit': managerLimit,
        'p_categories': categories,
        'p_expected_revision': expectedRevision,
      });
      return OperationsPolicy.fromJson(Map<String, dynamic>.from(row as Map));
    } catch (_) {
      return null;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Fetch all active stations from Supabase
  Future<List<Station>> fetchAllStations() async {
    if (!_isConnected) return [];

    try {
      final data = await client
          .from('stations')
          .select('*')
          .eq('is_active', true)
          .order('name', ascending: true);

      return (data as List)
          .map((row) => Station.fromJson(Map<String, dynamic>.from(row)))
          .toList();
    } catch (e) {
      return [];
    }
  }

  /// Director / Admin: Register a new branch station (Â§1)
  Future<Station?> createStation({
    required String code,
    required String name,
    String? address,
    String? phone,
    String? managerName,
    bool hasInterlockedTanks = false,
  }) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return null;
    try {
      final res =
          await snapshot.client.rpc('register_company_station', params: {
        'p_station': {
          'code': code.toUpperCase().trim(),
          'name': name.trim(),
          'address': address?.trim(),
          'phone': phone?.trim(),
          'manager_name': managerName?.trim(),
          'has_interlocked_tanks': hasInterlockedTanks,
          'is_active': true,
        },
      });
      return Station.fromJson(Map<String, dynamic>.from(res as Map));
    } catch (e) {
      return null;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  // ---------------------------------------------------------------------------
  // AUTHENTICATION & PROFILES (Â§2.1â€“Â§2.4)
  // ---------------------------------------------------------------------------

  /// Only existing, administrator-invited accounts can request a code.
  Future<void> requestManagementCode(String email) async {
    if (!_isConnected) throw StateError('Connect to request a sign-in code.');
    await client.auth.signInWithOtp(
        email: email.trim().toLowerCase(), shouldCreateUser: false);
  }

  /// Kiosk unlock never replaces the attendant's shared-client token.
  SupabaseRepository managementVerifier() {
    if (!_isConnected) throw StateError('Authentication unavailable.');
    final verifier = SupabaseRepository._internal()
      .._baseUrl = _baseUrl
      .._publicKey = _publicKey
      .._client = SupabaseClient(_baseUrl, _publicKey,
          authOptions: const AuthClientOptions(autoRefreshToken: false))
      .._isConnected = true
      .._requestStationCode = _requestStationCode
      .._requestStationId = _requestStationId;
    verifier._applyRequestStationHeaders();
    return verifier;
  }

  Future<Map<String, dynamic>> companyOnboardingStatus() async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) throw StateError('Verified session required.');
    try {
      final status = Map<String, dynamic>.from(
          await snapshot.client.rpc('company_onboarding_status') as Map);
      // A SQL capability alone cannot prove that the Edge Function is deployed.
      var reachable = false;
      if (status['tablet_authentication_available'] == true) {
        try {
          final health = await snapshot.client.functions
              .invoke('tablet-login', method: HttpMethod.get)
              .timeout(const Duration(seconds: 8));
          reachable = health.status == 200 &&
              health.data is Map &&
              health.data['available'] == true &&
              health.data['contract'] == 'tablet-login-v1';
        } catch (_) {
          reachable = false;
        }
      }
      status['tablet_authentication_available'] = reachable;
      return status;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<void> configureCompanyWorkspace(String name, String webUrl) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) throw StateError('Verified session required.');
    try {
      await snapshot.client.rpc('configure_company_workspace', params: {
        'p_name': name.trim(),
        'p_web_url': webUrl.trim().isEmpty ? null : webUrl.trim(),
      });
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Sign in management (directors and managers) with registered email & password.
  Future<UserProfile> signInManagementWithPassword({
    required String email,
    required String password,
  }) async {
    if (!_isConnected) throw StateError('Connect to sign in.');
    try {
      final response = await client.auth.signInWithPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      if (response.session == null || response.user == null) {
        throw StateError('Authentication failed.');
      }
      // Server-owned mapping, never role/email supplied by the login form.
      final raw = await client.rpc('current_staff_profile');
      if (raw == null) {
        throw StateError(
            'No active management account is linked to this user.');
      }
      final row = Map<String, dynamic>.from(raw as Map);
      final role = row['role'];
      if (row['is_active'] != true ||
          (role != 'manager' && role != 'director') ||
          row['auth_user_id'] != response.user!.id) {
        throw StateError('No active management account is linked.');
      }
      return UserProfile(
        id: row['id'] as String,
        displayName: row['display_name'] as String,
        fullName: row['full_name'] as String,
        role: role == 'director' ? UserRole.director : UserRole.manager,
        stationName: row['station_name'] as String? ?? '',
        stationId: row['station_id'] as String?,
        cashierEnabled: row['cashier_enabled'] == true,
        isActive: true,
      );
    } catch (_) {
      await endAuthenticatedSession();
      rethrow;
    }
  }

  Future<UserProfile> verifyManagementCode(String email, String code) async {
    if (!_isConnected) throw StateError('Connect to verify your sign-in code.');
    try {
      final response = await client.auth.verifyOTP(
          email: email.trim().toLowerCase(),
          token: code.trim(),
          type: OtpType.email);
      if (response.session == null || response.user?.emailConfirmedAt == null) {
        throw StateError('Email verification required.');
      }
      // Server-owned mapping, never role/email supplied by the login form.
      final raw = await client.rpc('current_staff_profile');
      final row = Map<String, dynamic>.from(raw as Map);
      final role = row['role'];
      if (row['is_active'] != true ||
          (role != 'manager' && role != 'director') ||
          row['auth_user_id'] != response.user!.id) {
        throw StateError('No active management account is linked.');
      }
      return UserProfile(
        id: row['id'] as String,
        displayName: row['display_name'] as String,
        fullName: row['full_name'] as String,
        role: role == 'director' ? UserRole.director : UserRole.manager,
        stationName: row['station_name'] as String? ?? '',
        stationId: row['station_id'] as String?,
        cashierEnabled: row['cashier_enabled'] == true,
        isActive: true,
      );
    } catch (_) {
      await endAuthenticatedSession();
      rethrow;
    }
  }

  Future<void> endAuthenticatedSession() async {
    _directoryNames.clear();
    if (_client == null) return;
    await client.auth.signOut(scope: SignOutScope.local);
  }

  Future<UserProfile> signInTablet(
      {required String stationId,
      required String identifier,
      required String pin}) async {
    if (!_isConnected) throw StateError('Connect to sign in.');
    try {
      final response = await client.functions.invoke('tablet-login', body: {
        'station_id': stationId,
        'identifier': identifier.trim(),
        'pin': pin,
      });
      final body = response.data;
      if (body is! Map || body['refresh_token'] is! String)
        throw StateError('Staff session unavailable.');
      await client.auth.setSession(body['refresh_token'] as String);
      final raw = await client.rpc('current_staff_profile');
      if (raw is! Map ||
          raw['is_active'] != true ||
          raw['station_id'] != stationId ||
          raw['auth_user_id'] != authUserId ||
          !['attendant', 'cashier', 'manager'].contains(raw['role'])) {
        throw StateError('Staff session identity does not match the station.');
      }
      return UserProfile(
          id: raw['id'] as String,
          displayName: raw['display_name'] as String,
          fullName: raw['full_name'] as String,
          stationId: stationId,
          cashierEnabled: raw['cashier_enabled'] == true,
          stationName: raw['station_name'] as String? ?? '',
          role: switch (raw['role']) {
            'manager' => UserRole.manager,
            'cashier' => UserRole.cashier,
            _ => UserRole.attendant,
          });
    } on FunctionException catch (e) {
      await endAuthenticatedSession();
      if (e.status == 401) throw InvalidTabletPin();
      rethrow;
    } catch (_) {
      await endAuthenticatedSession();
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> fetchStaffRecords(
          {String? before, String? beforeId}) =>
      _readWorkspaceRpc('app_my_staff_records',
          {'p_before': before, 'p_before_id': beforeId});
  Future<Map<String, dynamic>?> fetchCompanyOverview() =>
      _readWorkspaceRpc('app_company_station_overview', {});
  Future<Map<String, dynamic>?> fetchShiftAssignmentOptions(
          String stationId, String day, String shiftType) =>
      _readWorkspaceRpc('app_shift_assignment_options', {
        'p_station_id': stationId,
        'p_business_date': day,
        'p_shift_type': shiftType
      });
  Future<Map<String, dynamic>?> _readWorkspaceRpc(
      String name, Map<String, dynamic> parameters) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return null;
    try {
      final result = await snapshot.client.rpc(name, params: parameters);
      if (authUserId != snapshot.authUserId || result is! Map) return null;
      return Map<String, dynamic>.from(result);
    } catch (_) {
      return null;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<bool> cancelShiftAssignment(String shiftId) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      return await snapshot.client.rpc('app_cancel_shift_assignment',
                  params: {'p_shift_id': shiftId}) ==
              true &&
          authUserId == snapshot.authUserId;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<bool> assignShiftPumps(
      {required String stationId,
      required String attendantId,
      required List<String> pumpIds,
      required String day,
      required String shiftType}) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      final result =
          await snapshot.client.rpc('app_assign_shift_pumps', params: {
        'p_station_id': stationId,
        'p_attendant_id': attendantId,
        'p_pump_ids': pumpIds,
        'p_business_date': day,
        'p_shift_type': shiftType
      });
      return result is String && authUserId == snapshot.authUserId;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<bool> editStartingMeter(
      String pumpId, String name, double reading, String reason) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      return await snapshot.client.rpc('app_edit_starting_meter', params: {
                'p_nozzle_id': pumpId,
                'p_name': name.trim(),
                'p_reading': reading,
                'p_reason': reason.trim()
              }) ==
              true &&
          authUserId == snapshot.authUserId;
    } catch (_) {
      return false;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<Map<String, dynamic>> openOrResumeShift(
      String stationId, String requestedId) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null)
      throw StateError('Connect to start an assigned shift.');
    try {
      final raw = await snapshot.client.rpc('app_open_or_resume_shift',
          params: {'p_id': requestedId, 'p_station_id': stationId});
      if (authUserId != snapshot.authUserId)
        throw StateError('Your session changed.');
      return Map<String, dynamic>.from(raw as Map);
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<Map<String, dynamic>?> fetchCashAuditOpening(String stationId) async {
    final today = BusinessDay.key(DateTime.now());
    final current = await client
        .from('daily_cash_counts')
        .select()
        .eq('station_id', stationId)
        .eq('business_date', today)
        .maybeSingle();
    if (current != null) return Map<String, dynamic>.from(current);
    final previous = await client
        .from('daily_cash_counts')
        .select('physical_total_counted')
        .eq('station_id', stationId)
        .lt('business_date', today)
        .order('business_date', ascending: false)
        .limit(1);
    return {
      'opening_cash':
          previous.isEmpty ? 0 : previous.first['physical_total_counted']
    };
  }

  /// Recent daily physical cash counts across previous business days.
  Future<List<Map<String, dynamic>>> fetchRecentDailyCashCounts(
    String stationId, {
    int limit = 30,
  }) async {
    if (!_isConnected) return [];
    try {
      final uuid = await _resolveStationUuid(stationId) ?? stationId;
      final rows = await client
          .from('daily_cash_counts')
          .select()
          .eq('station_id', uuid)
          .order('business_date', ascending: false)
          .limit(limit);
      return (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Historical physical tank dips for all active/known tanks of a station.
  Future<List<Map<String, dynamic>>> fetchTankDipHistory(
    String stationCode, {
    int limit = 60,
  }) async {
    if (!_isConnected) return [];
    try {
      final tanks = await fetchLiveTanks(stationCode);
      if (tanks.isEmpty) return [];
      final tankMetaById = <String, Map<String, String>>{};
      for (final t in tanks) {
        final id = t['id']?.toString();
        if (id == null || id.isEmpty) continue;
        final prodMap = t['fuel_products'] as Map?;
        tankMetaById[id] = {
          'code': t['code']?.toString() ?? '',
          'product': prodMap?['code']?.toString() ?? '',
        };
      }
      if (tankMetaById.isEmpty) return [];
      final rows = await client
          .from('tank_dips')
          .select()
          .inFilter('tank_id', tankMetaById.keys.toList())
          .order('recorded_at', ascending: false)
          .limit(limit);
      return (rows as List).map((r) {
        final row = Map<String, dynamic>.from(r as Map);
        final meta = tankMetaById[row['tank_id']?.toString() ?? ''];
        return {
          ...row,
          'tank_code': meta?['code'] ?? '',
          'product': meta?['product'] ?? '',
        };
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Historical tanker fuel deliveries for a station.
  Future<List<Map<String, dynamic>>> fetchFuelDeliveryHistory(
    String stationCode, {
    int limit = 60,
  }) async {
    if (!_isConnected) return [];
    try {
      final uuid = await _resolveStationUuid(stationCode);
      if (uuid == null) return [];
      final rows = await client
          .from('tank_deliveries')
          .select()
          .eq('station_id', uuid)
          .order('created_at', ascending: false)
          .limit(limit);
      return (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Nozzle meter readings recorded per shift for remittance audit hydration.
  Future<List<Map<String, dynamic>>> fetchShiftNozzleAssignmentsForShifts(
    List<String> shiftIds,
  ) async {
    if (!_isConnected) return [];
    final ids = shiftIds
        .map((id) => id.trim())
        .where((id) => _uuidRe.hasMatch(id))
        .toSet()
        .toList();
    if (ids.isEmpty) return [];
    try {
      final rows = await client
          .from('shift_nozzle_assignments')
          .select(
              'shift_id, nozzle_id, attendant_id, opening_reading, closing_reading, price_per_litre, submitted_at, nozzles(nozzle_number, display_name, fuel_products(code), tanks(code))')
          .inFilter('shift_id', ids)
          .order('submitted_at', ascending: false);
      return (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> fetchCashRepayments(
      String stationId) async {
    final start = BusinessDay.startUtc(DateTime.now());
    final rows = await client
        .from('credit_repayments')
        .select('id,amount,created_at')
        .eq('station_id', stationId)
        .eq('payment_method', 'cash')
        .gte('created_at', start.toIso8601String())
        .lt('created_at', start.add(const Duration(days: 1)).toIso8601String());
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<List<Map<String, dynamic>>> fetchPriceDirectives(
      String stationId, String openedAt) async {
    final rows = await client
        .from('fuel_prices')
        .select()
        .eq('station_id', stationId)
        .gte('effective_from', openedAt)
        .order('effective_from');
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }

  Future<Map<String, dynamic>> verifyAttendantPin({
    required String stationId,
    required String profileId,
    required String pin,
  }) async {
    if (!_isConnected) {
      return {
        'success': false,
        'message': 'Authentication service unavailable â€” terminal is offline'
      };
    }

    try {
      final uuidRegex = RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
      String effectiveStationId = stationId;

      if (!uuidRegex.hasMatch(effectiveStationId)) {
        final resolved = await _resolveStationUuid(stationId);
        if (resolved == null) {
          return {
            'success': false,
            'message': 'Station could not be resolved. Check station setup.'
          };
        }
        effectiveStationId = resolved;
      }

      // 1. Try PostgreSQL RPC attendant_pin_login if profileId is a UUID
      if (uuidRegex.hasMatch(profileId) &&
          uuidRegex.hasMatch(effectiveStationId)) {
        try {
          final res = await client.rpc('attendant_pin_login', params: {
            'p_station_id': effectiveStationId,
            'p_profile_id': profileId,
            'p_pin': pin,
          });
          final map = Map<String, dynamic>.from(res as Map);
          if (map['success'] == true) {
            // A boolean PIN match is not an authenticated staff session.
            // Never inherit a manager's token or admit an anonymous client.
            if (authUserId == null) {
              return {
                'success': false,
                'message': 'Enrolled staff authentication unavailable'
              };
            }
            final raw = await client.rpc('current_staff_profile');
            final actor = Map<String, dynamic>.from(raw as Map);
            if (actor['id'] != profileId ||
                actor['auth_user_id'] != authUserId ||
                actor['station_id'] != effectiveStationId ||
                actor['is_active'] != true ||
                !['attendant', 'cashier'].contains(actor['role'])) {
              return {
                'success': false,
                'message': 'Enrolled staff authentication unavailable'
              };
            }
            return {'success': true};
          }
        } catch (_) {
          return {
            'success': false,
            'message': 'Authentication service unavailable'
          };
        }
      }

      return {'success': false, 'message': 'Invalid PIN'};
    } catch (_) {
      return {
        'success': false,
        'message': 'Authentication service unavailable'
      };
    }
  }

  /// Staff for a branch. Directors and unassigned profiles carry a NULL
  /// station_id (all-branch access) and stay visible; every other profile is
  /// scoped to the branch that was asked for.
  Future<List<UserProfile>> fetchStationStaff([String? stationCode]) async {
    if (!_isConnected) return [];

    try {
      final actor = await client.rpc('current_staff_profile');
      final limited =
          actor is Map && ['cashier', 'attendant'].contains(actor['role']);
      var query = limited
          ? client.from('station_staff_directory').select()
          : client.from('profiles').select('*, stations(name)');

      final stationUuid = (stationCode == null || stationCode.trim().isEmpty)
          ? null
          : await _resolveStationUuid(stationCode);
      if (stationUuid != null) {
        query = query.or('station_id.eq.$stationUuid,station_id.is.null');
      }

      final data = await query.order('created_at', ascending: true);

      return (data as List).map((row) {
        _directoryNames[row['id'] as String] = row['display_name'] as String;
        final roleStr = row['role'] as String;
        UserRole role;
        switch (roleStr) {
          case 'manager':
            role = UserRole.manager;
            break;
          case 'cashier':
            role = UserRole.cashier;
            break;
          case 'director':
          case 'admin':
            role = UserRole.director;
            break;
          default:
            role = UserRole.attendant;
        }

        final stationMap = row['stations'] as Map?;
        final stationName = stationMap?['name'] ??
            row['station_name'] ??
            (role == UserRole.director ? 'HQ Â· Corporate' : 'Station');

        return UserProfile(
          id: row['id'] as String,
          displayName: row['display_name'] as String,
          fullName: row['full_name'] as String,
          role: role,
          stationName: stationName,
          stationId: row['station_id'],
          cashierEnabled: row['cashier_enabled'] == true,
          phone: row['phone'],
          address: row['address'],
          suretyName: row['surety_name'],
          suretyPhone: row['surety_phone'],
          suretyAddress: row['surety_address'],
          baseSalary: (row['base_salary'] as num?)?.toDouble() ?? 0.0,
          isActive: row['is_active'] ?? true,
        );
      }).toList();
    } catch (e) {
      return [];
    }
  }

  /// Onboard a new pump attendant, cashier, or manager (Â§2.2)
  Future<UserProfile?> createStaffProfile({
    required String fullName,
    required String displayName,
    required UserRole role,
    required String pin,
    required String stationCode,
    String? phone,
    String? address,
    String? suretyName,
    String? suretyPhone,
    String? suretyAddress,
    double baseSalary = 0.0,
    bool cashierEnabled = false,
  }) async {
    if (!_isConnected) {
      // A staff row cannot be invented locally: the caller queues the
      // onboarding instead (see syncStaffCreatePayload) so the profile is
      // created on the server.
      return null;
    }

    try {
      String? stationId;
      String stationName = 'Station';
      if (role != UserRole.director) {
        final st = await client
            .from('stations')
            .select('id, name')
            .eq('code', stationCode)
            .maybeSingle();
        stationId = st?['id'];
        stationName = st?['name'] ?? stationCode;
      } else {
        stationName = 'HQ Â· Corporate';
      }

      final roleStr = role.name;

      final res = await client
          .from('profiles')
          .insert({
            'full_name': fullName,
            'display_name': displayName,
            'role': roleStr,
            'pin_hash': hashPin(pin),
            'phone': phone,
            'address': address,
            'surety_name': suretyName,
            'surety_phone': suretyPhone,
            'surety_address': suretyAddress,
            'station_id': stationId,
            'base_salary': baseSalary,
            'is_active': true,
            'cashier_enabled': cashierEnabled,
          })
          .select()
          .single();

      return UserProfile(
        id: res['id'] as String,
        displayName: res['display_name'] as String,
        fullName: res['full_name'] as String,
        role: role,
        stationName: stationName,
        stationId: stationId,
        phone: phone,
        address: address,
        suretyName: suretyName,
        suretyPhone: suretyPhone,
        suretyAddress: suretyAddress,
        baseSalary: (res['base_salary'] as num?)?.toDouble() ?? baseSalary,
        isActive: true,
        cashierEnabled: res['cashier_enabled'] == true,
      );
    } catch (e) {
      return null;
    }
  }

  Future<bool?> fetchOwnCashierAccess() async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return null;
    try {
      final row = await snapshot.client.rpc('current_staff_profile');
      if (authUserId != snapshot.authUserId) return null;
      return row is Map &&
          row['is_active'] == true &&
          row['role'] == 'manager' &&
          row['cashier_enabled'] == true;
    } catch (_) {
      return null;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<bool> setManagerCashierEnabled(String profileId, bool enabled) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      final result =
          await snapshot.client.rpc('app_set_manager_cashier_enabled', params: {
        'p_profile_id': profileId,
        'p_enabled': enabled,
      });
      return result == enabled && authUserId == snapshot.authUserId;
    } catch (_) {
      return false;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Director only: Update monthly base salary (Â§4.7, Executive Payroll)
  Future<bool> updateStaffSalary(
      {required String profileId, required double baseSalary}) async {
    if (!_isConnected) return false;
    try {
      await client
          .from('profiles')
          .update({'base_salary': baseSalary}).eq('id', profileId);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Reset attendant login PIN (Â§2.3)
  Future<bool> resetStaffPin(
      {required String profileId, required String newPin}) async {
    if (!_isConnected) return false;
    try {
      await client
          .from('profiles')
          .update({'pin_hash': hashPin(newPin)}).eq('id', profileId);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Toggle active / inactive status (dismissal or leave)
  Future<bool> toggleStaffStatus(
      {required String profileId, required bool isActive}) async {
    if (!_isConnected) return false;
    try {
      await client
          .from('profiles')
          .update({'is_active': isActive}).eq('id', profileId);
      return true;
    } catch (e) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // SHIFTS, READINGS & REMITTANCES (Â§2.5â€“Â§2.10, Â§4.1â€“Â§4.7)
  // ---------------------------------------------------------------------------

  Future<String?> createShift({
    required String stationId,
    required String shiftType,
    required String openedBy,
  }) async {
    if (!_isConnected) return 'SHIFT-LOCAL-01';

    try {
      final res = await client
          .from('shifts')
          .insert({
            'station_id': stationId,
            'shift_type': normalizeShiftType(shiftType) ?? shiftType,
            'opened_by': openedBy,
            'status': 'open',
          })
          .select('id')
          .single();

      return res['id'] as String;
    } catch (e) {
      return null;
    }
  }

  Future<bool> saveClosingReadings({
    required String shiftId,
    required List<NozzleItem> nozzles,
  }) async {
    if (!_isConnected) return false;

    try {
      for (final n in nozzles) {
        if (n.closingReading != null) {
          if (!_uuidRe.hasMatch(n.id)) return false;
          final actor = await client.rpc('current_staff_profile');
          if (actor is! Map || actor['is_active'] != true) return false;
          await client.from('shift_nozzle_assignments').upsert(
            {
              'shift_id': shiftId,
              'nozzle_id': n.id,
              'attendant_id': actor['id'],
              'opening_reading': n.openingReading,
              'closing_reading': n.closingReading,
              'price_per_litre': n.pricePerLitre,
              'submitted_at': DateTime.now().toIso8601String(),
            },
            onConflict: 'shift_id,nozzle_id',
          );
        }
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> submitRemittanceRecord({
    required String shiftId,
    required String attendantId,
    required double expectedSales,
    required double cash,
    required double posCard,
    required double posTransfer,
    required double bankTransfer,
    required double credit,
    required List<String> proofUrls,
  }) async {
    if (!_isConnected) return false;

    try {
      final res = await client
          .from('remittances')
          .insert({
            'shift_id': shiftId,
            'attendant_id': attendantId,
            'expected_sales_value': expectedSales,
            'cash_declared': cash,
            'pos_card_declared': posCard,
            'pos_transfer_declared': posTransfer,
            'bank_transfer_declared': bankTransfer,
            'credit_sales_declared': credit,
            'status': 'submitted',
          })
          .select('id')
          .single();

      final remittanceId = res['id'] as String;

      for (var url in proofUrls) {
        await client.from('remittance_evidence').insert({
          'remittance_id': remittanceId,
          'payment_channel': 'pos_slip',
          'storage_path': url,
          'amount': posCard,
        });
      }

      return true;
    } catch (e) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // INTRA-SHIFT CASH DROPS & IN-BETWEEN POS TRANSACTIONS (Â§2.6, Â§4.1, Â§4.4)
  // ---------------------------------------------------------------------------

  /// Fetch station cash submissions, including those still awaiting receipt.
  Future<List<InterimCashDrop>> fetchInterimCashDrops(
      [String? stationCode]) async {
    if (!_isConnected) return [];
    final station = await _resolveStationUuid(stationCode?.trim() ?? '');
    if (station == null)
      throw StateError('Choose a station before loading cash.');
    final res = await client
        .rpc('app_cash_submissions', params: {'p_station_id': station});
    return (res as List)
        .map((row) =>
            InterimCashDrop.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  /// Attendant submits an intra-shift cash drop to Cashier
  Future<InterimCashDrop?> createInterimCashDrop({
    required String stationCode,
    required String attendantId,
    required String attendantName,
    required double amount,
    String? notes,
    String? shiftId,
    List<String> pumpNames = const [],
  }) async {
    if (!_isConnected) {
      return InterimCashDrop(
        id: generateUuid(),
        shiftId: shiftId,
        stationId: stationCode,
        attendantId: attendantId,
        attendantName: attendantName,
        amount: amount,
        pumpNames: pumpNames,
        notes: notes,
        status: 'pending',
        createdAt: DateTime.now(),
      );
    }

    try {
      final res = await client
          .from('interim_cash_drops')
          .insert({
            'station_id': stationCode,
            'attendant_id': attendantId,
            'amount': amount,
            'notes': notes,
            'status': 'pending',
            'shift_id': shiftId,
          })
          .select()
          .single();

      return InterimCashDrop.fromJson({
        ...Map<String, dynamic>.from(res),
        'attendant_name': attendantName,
        'pump_names': pumpNames
      });
    } catch (e) {
      return null;
    }
  }

  /// Cashier acknowledges and accepts the interim cash drop into drawer
  Future<bool> reviewCashSubmission(
          InterimCashDrop drop, double counted, String note) =>
      _writeCashReview('app_review_cash_submission', {
        'p_id': drop.id,
        'p_revision': drop.revision,
        'p_counted': counted,
        'p_note': note.trim()
      });

  Future<bool> correctCashSubmission(
          InterimCashDrop drop, double amount, String reason) =>
      _writeCashReview('app_correct_cash_submission', {
        'p_id': drop.id,
        'p_revision': drop.revision,
        'p_amount': amount,
        'p_reason': reason.trim()
      });

  Future<bool> _writeCashReview(
      String name, Map<String, dynamic> params) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      return await snapshot.client.rpc(name, params: params) == true &&
          authUserId == snapshot.authUserId;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Fetch in-between POS & bank transfer transactions
  Future<List<PosTransaction>> fetchShiftPosTransactions(
      [String? stationCode]) async {
    if (!_isConnected) return [];
    try {
      var query = client
          .from('shift_pos_transactions')
          .select('*, profiles(full_name, display_name)');

      final code = stationCode?.trim() ?? '';
      if (code.isNotEmpty) {
        final stationUuid = await _resolveStationUuid(code);
        final filters = <String>['station_id.eq.$code'];
        if (stationUuid != null && stationUuid != code) {
          filters.add('station_id.eq.$stationUuid');
        }
        query = filters.length == 1
            ? query.eq('station_id', code)
            : query.or(filters.join(','));
      }

      final res = await query.order('created_at', ascending: false);

      return (res as List)
          .map((row) => PosTransaction.fromJson(
              _withDirectoryName(Map<String, dynamic>.from(row))))
          .toList();
    } catch (e) {
      return [];
    }
  }

  /// Attendant logs in-between POS card or transfer sale
  Future<PosTransaction?> recordShiftPosTransaction({
    required String stationCode,
    required String attendantId,
    required String attendantName,
    required String paymentChannel,
    required double amount,
    String? terminalName,
    String? referenceNumber,
    String? storagePath,
    String? customerVehicle,
    String? shiftId,
  }) async {
    if (!_isConnected) {
      return PosTransaction(
        id: generateUuid(),
        shiftId: shiftId,
        stationId: stationCode,
        attendantId: attendantId,
        attendantName: attendantName,
        paymentChannel: paymentChannel,
        amount: amount,
        terminalName: terminalName,
        referenceNumber: referenceNumber,
        storagePath: storagePath,
        customerVehicle: customerVehicle,
        createdAt: DateTime.now(),
      );
    }

    try {
      final res = await client
          .from('shift_pos_transactions')
          .insert({
            'station_id': stationCode,
            'attendant_id': attendantId,
            'payment_channel': paymentChannel,
            'amount': amount,
            'terminal_name': terminalName,
            'reference_number': referenceNumber,
            'storage_path': storagePath,
            'customer_vehicle': customerVehicle,
            'shift_id': shiftId,
          })
          .select()
          .single();

      return PosTransaction.fromJson(Map<String, dynamic>.from(res));
    } catch (e) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // CASHIER VERIFICATION & SAFE NOTE COUNT (Â§5.3â€“Â§5.5)
  // ---------------------------------------------------------------------------

  Future<bool> verifyShift({
    required String remittanceId,
    required String cashierId,
    required String comment,
  }) async {
    if (!_isConnected) return false;

    try {
      await client.from('remittances').update({
        'status': 'verified',
        'verified_by': cashierId,
        'verified_at': DateTime.now().toIso8601String(),
        'cashier_notes': comment,
      }).eq('id', remittanceId);

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Local business day (yyyy-MM-dd) â€” the daily_cash_counts key.
  String _businessDate([DateTime? when]) {
    final d = when ?? DateTime.now();
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  /// Persist a physical cash count audit row (Â§5.3).
  /// [payload] keys: station_id (code or uuid), business_date (yyyy-MM-dd),
  /// cashier_id, opening_cash, cash_receipts, cash_expenses,
  /// handed_over_for_deposit, expected_closing_cash, physical_total_counted,
  /// count_*, deposit_status.
  ///
  /// daily_cash_counts is unique per (station_id, business_date): re-saving a
  /// corrected count updates the day's row instead of colliding with it.
  Future<bool> recordDailyCashAuditPayload(Map<String, dynamic> payload) async {
    if (!_isConnected) return false;

    try {
      final row = _cleanPayload(payload);
      final sid = row['station_id']?.toString();
      if (sid == null || sid.isEmpty) return false;
      final stationUuid = await _resolveStationUuid(sid);
      if (stationUuid == null) return false;
      row['station_id'] = stationUuid;
      final businessDate = row['business_date']?.toString() ?? _businessDate();
      row['business_date'] = businessDate;

      final existing = await client
          .from('daily_cash_counts')
          .select('id')
          .eq('station_id', stationUuid)
          .eq('business_date', businessDate)
          .limit(1);
      final existingId = (existing as List).isEmpty
          ? null
          : (existing.first as Map)['id']?.toString();

      if (existingId != null) {
        await client.from('daily_cash_counts').update(row).eq('id', existingId);
        return true;
      }

      await client.from('daily_cash_counts').insert(row);
      return true;
    } catch (e) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // BANK DEPOSITS & DUAL-CUSTODY AUDIT TRAIL (Â§4.3, Â§5.4, Â§5.5)
  // ---------------------------------------------------------------------------

  Future<List<BankDepositRecord>> fetchBankDeposits(String stationCode) async {
    if (!_isConnected) return [];

    try {
      final stRes = await client
          .from('stations')
          .select('id, name')
          .eq('code', stationCode)
          .maybeSingle();
      final stationId = stRes?['id'];
      final stationName = stRes?['name'] ?? stationCode;

      if (stationId == null) return [];
      var query = client.from('bank_deposits').select('*');
      if (stationId != null) {
        query = query.eq('station_id', stationId);
      }
      final data = await query.order('created_at', ascending: false);

      return (data as List).map((row) {
        final map = Map<String, dynamic>.from(row);
        map['stations'] = {'name': stationName};
        return BankDepositRecord.fromJson(map);
      }).toList();
    } catch (e) {
      return [];
    }
  }

  Future<BankDepositRecord?> recordBankDeposit({
    required String stationCode,
    required String stationName,
    required double amount,
    required String bankName,
    required String bearerName,
    String? tellerNumber,
    String? slipUrl,
    String? notes,
  }) async {
    if (stationCode.trim().isEmpty) return null;
    if (!_isConnected) {
      return BankDepositRecord(
        id: generateUuid(),
        stationId: stationCode,
        stationName: stationName,
        amount: amount,
        cashierName: bearerName,
        bankName: bankName,
        tellerNumber: tellerNumber,
        slipUrl: slipUrl,
        notes: notes,
        handedOverAt: DateTime.now(),
        status: 'awaiting_bank',
      );
    }

    try {
      final stRes = await client
          .from('stations')
          .select('id, name')
          .eq('code', stationCode)
          .maybeSingle();
      final stationId = stRes?['id'];
      final stationName = stRes?['name'] ?? stationCode;

      if (stationId == null) return null;
      final res = await client
          .from('bank_deposits')
          .insert({
            if (stationId != null) 'station_id': stationId,
            'amount': amount,
            'bank_name': bankName,
            'bearer_name': bearerName,
            'teller_number': tellerNumber,
            'slip_url': slipUrl,
            'notes': notes,
            'status': 'awaiting_bank',
          })
          .select()
          .single();

      final map = Map<String, dynamic>.from(res);
      map['stations'] = {'name': stationName};
      return BankDepositRecord.fromJson(map);
    } catch (e) {
      return null;
    }
  }

  Future<bool> confirmBankDeposit({
    required String depositId,
    required String directorId,
    String? directorNotes,
  }) async {
    if (!_isConnected) return false;

    try {
      await client.from('bank_deposits').update({
        'status': 'confirmed',
        'is_confirmed': true,
        'confirmed_by': directorId,
        'confirmed_at': DateTime.now().toIso8601String(),
        'director_notes': directorNotes,
      }).eq('id', depositId);

      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> flagBankDepositDiscrepancy({
    required String depositId,
    required String directorId,
    required String discrepancyNotes,
  }) async {
    if (!_isConnected) return false;

    try {
      await client.from('bank_deposits').update({
        'status': 'discrepancy',
        'confirmed_by': directorId,
        'confirmed_at': DateTime.now().toIso8601String(),
        'director_notes': discrepancyNotes,
      }).eq('id', depositId);

      return true;
    } catch (e) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // CREDIT & INVENTORY LEDGERS (Â§4.8â€“Â§4.10, Â§3.2â€“Â§3.9)
  // ---------------------------------------------------------------------------

  Future<List<CreditCustomer>> fetchCreditLedger(String stationId) async {
    if (!_isConnected) return <CreditCustomer>[];

    try {
      final stationUuid = await _resolveStationUuid(stationId);
      var query = client.from('credit_customers').select();

      if (stationUuid != null) {
        query = query.eq('station_id', stationUuid);
      }

      final data = await query.order('company_name');
      return (data as List).map((row) {
        final lastPayment = row['last_payment_at'] as String?;
        return CreditCustomer(
          id: row['id'] as String,
          name: row['company_name'] as String,
          outstanding: (row['outstanding_balance'] as num?)?.toDouble() ?? 0.0,
          lastRepayment: lastPayment != null
              ? _formatDate(lastPayment)
              : 'No repayment yet',
          dueDate: '${row['payment_terms_days'] ?? 0} days',
          status: row['status'] == 'overdue'
              ? CustomerCreditStatus.overdue
              : CustomerCreditStatus.current,
          requiresRequisitionSlip: row['requires_requisition_slip'] != false,
        );
      }).toList();
    } catch (e) {
      return <CreditCustomer>[];
    }
  }

  /// Credit sales recorded against a shift.
  ///
  /// The declared credit value of a remittance comes from these rows, so they
  /// have to be readable back after a restart (they used to live in memory
  /// only, which silently under-reported every handover).
  Future<List<Map<String, dynamic>>> fetchCreditSalesForShift(
      String shiftId) async {
    return fetchCreditSalesForShifts([shiftId]);
  }

  /// Fetches credit sales across one or more [shiftIds] so the cashier can
  /// inspect itemized credit records for both the active shift and queued
  /// submissions from earlier shifts.
  Future<List<Map<String, dynamic>>> fetchCreditSalesForShifts(
      List<String> shiftIds) async {
    final ids = shiftIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (!_isConnected || ids.isEmpty) return <Map<String, dynamic>>[];
    try {
      final query = client.from('credit_sales').select('*');
      final data = ids.length == 1
          ? await query.eq('shift_id', ids.first).order('created_at')
          : await query.inFilter('shift_id', ids).order('created_at');
      return (data as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    } catch (e) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<Map<String, double>> fetchLivePrices(String stationId) async {
    if (!_isConnected) return {};
    try {
      final stationUuid = await _resolveStationUuid(stationId);
      final data = await client
          .from('fuel_prices')
          .select('product_id, price_per_litre, fuel_products(code)')
          .eq('station_id', stationUuid ?? stationId)
          .order('effective_from', ascending: false);

      final Map<String, double> prices = {};
      for (final row in (data as List)) {
        final productMap = row['fuel_products'] as Map?;
        final code = productMap?['code'] as String?;
        if (code != null && !prices.containsKey(code)) {
          prices[code] = (row['price_per_litre'] as num).toDouble();
        }
      }
      return prices;
    } catch (e) {
      return {};
    }
  }

  Future<Map<String, dynamic>?> fetchStationInfo(String stationCode) async {
    if (!_isConnected) return null;
    try {
      final res = await client
          .from('stations')
          .select('id, code, name, has_interlocked_tanks')
          .eq('code', stationCode)
          .maybeSingle();
      return res != null ? Map<String, dynamic>.from(res) : null;
    } catch (e) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> fetchLiveTanks(String stationId) async {
    if (!_isConnected) return [];
    try {
      final stationUuid = await _resolveStationUuid(stationId);
      if (stationUuid == null) return [];
      var query = client.from('tanks').select(
          'id, code, capacity_litres, current_dip_litres, calculated_stock_litres, is_interlocked, supply_group, last_dip_at, last_daily_dip_at, fuel_products(code)');

      query = query.eq('station_id', stationUuid);

      final data = await query.eq('is_active', true).order('code');
      return List<Map<String, dynamic>>.from(data as List);
    } catch (e) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> fetchLiveNozzles(String stationId) async {
    if (!_isConnected) return [];
    try {
      final stationUuid = await _resolveStationUuid(stationId);
      if (stationUuid == null) return [];
      final data = await client
          .from('nozzles')
          .select(
              '*, pumps!inner(station_id), tanks(id,code), fuel_products(code)')
          .eq('pumps.station_id', stationUuid)
          .eq('is_active', true)
          .order('nozzle_number');
      final rows = List<Map<String, dynamic>>.from(data as List);
      // Old duplicated numeric keys cannot safely populate legacy local forms.
      if (rows.map((r) => r['nozzle_number']).toSet().length != rows.length)
        return [];
      return rows;
    } catch (_) {
      return [];
    }
  }

  /// New payloads use UUIDs. Resolve old numeric outbox keys only within a station.
  Future<String?> _resolvePumpId(String stationRef,
      {String? id, int? legacyNumber}) async {
    final stationId = await _resolveStationUuid(stationRef);
    if (stationId == null || (id?.isNotEmpty != true && legacyNumber == null))
      return null;
    var query = client
        .from('nozzles')
        .select('id,pumps!inner(station_id)')
        .eq('pumps.station_id', stationId);
    if (id?.isNotEmpty == true) {
      if (!_uuidRe.hasMatch(id!)) return null;
      query = query.eq('id', id);
    } else {
      query = query.eq('nozzle_number', legacyNumber!);
    }
    final rows = await query.limit(2);
    return rows.length == 1 ? rows.single['id'] as String : null;
  }

  /// Director / Admin: Update station interlock capability
  Future<bool> updateStationInterlockStatus(
      String stationCode, bool hasInterlockedTanks) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      final row = await snapshot.client
          .from('stations')
          .update({'has_interlocked_tanks': hasInterlockedTanks})
          .eq('code', stationCode)
          .select('id')
          .maybeSingle();
      return row != null;
    } catch (_) {
      return false;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<bool> updateTankInterlock(
      String stationCode, String tankCode, bool isInterlocked) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      final station = await snapshot._resolveStationUuid(stationCode);
      if (station == null) return false;
      final row = await snapshot.client
          .from('tanks')
          .update({'is_interlocked': isInterlocked})
          .eq('station_id', station)
          .eq('code', tankCode)
          .select('id')
          .maybeSingle();
      return row != null;
    } catch (_) {
      return false;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Update nozzle supplying tank (used for plumbing mapping and manifold switches)
  Future<bool> updateNozzleSupplyingTank(
      String pumpId, String targetTankCode, String stationCode) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      final id = await snapshot._resolvePumpId(stationCode, id: pumpId);
      final station = await snapshot._resolveStationUuid(stationCode);
      if (id == null || station == null) return false;
      final tank = await snapshot.client
          .from('tanks')
          .select('id')
          .eq('station_id', station)
          .eq('code', targetTankCode)
          .eq('is_active', true)
          .single();
      await snapshot.client
          .from('nozzles')
          .update({'supplying_tank_id': tank['id']}).eq('id', id);
      return true;
    } catch (_) {
      return false;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<bool> configureTankConnection(Map<String, dynamic> entry) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      return await snapshot.client.rpc('app_configure_tank_supply_group',
              params: {'p_entry': entry}) ==
          true;
    } catch (_) {
      return false;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Record full manifold changeover audit event (Â§3.1, Â§7)
  Future<bool> recordTankChangeover({
    required String requestId,
    required String stationCode,
    required String productCode,
    required String fromTankCode,
    required String toTankCode,
    required Map<String, double> switchReadings,
    double? fromTankDip,
    double? toTankDip,
    String? notes,
    String? switchedBy,
  }) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return false;
    try {
      await snapshot.client.rpc('app_record_tank_changeover', params: {
        'p_entry': {
          'id': requestId,
          'station_code': stationCode,
          'product_code': productCode,
          'from_tank_code': fromTankCode,
          'to_tank_code': toTankCode,
          'switch_readings': switchReadings,
          'from_tank_dip_litres': fromTankDip,
          'to_tank_dip_litres': toTankDip,
          'notes': notes,
        }
      });
      return true;
    } catch (_) {
      return false;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Branch expenses. The station column is stored as text in the deployed
  /// schema and has been written with both the station code and its uuid, so
  /// the read accepts either form.
  Future<List<Map<String, dynamic>>> fetchLiveExpenses(String stationId) async {
    if (!_isConnected) return [];
    try {
      final stationUuid = await _resolveStationUuid(stationId);
      var query = client.from('branch_expenses').select();

      final code = stationId.trim();
      if (code.isNotEmpty) {
        final filters = <String>['station_id.eq.$code'];
        if (stationUuid != null && stationUuid != code) {
          filters.add('station_id.eq.$stationUuid');
        }
        query = filters.length == 1
            ? query.eq('station_id', code)
            : query.or(filters.join(','));
      }

      final data = await query.order('created_at', ascending: false).limit(100);
      return List<Map<String, dynamic>>.from(data as List);
    } catch (e) {
      return [];
    }
  }

  /// Salary adjustments for a branch. The ledger table stores the branch as
  /// its display name (attendant_salary_adjustments.station), so the filter
  /// matches the name and the code.
  Future<List<Map<String, dynamic>>> fetchLiveSalaryAdjustments(
      String stationId) async {
    if (!_isConnected) return [];
    try {
      final code = stationId.trim();
      if (code.isEmpty) return [];

      final station = await _resolveStation(code);
      final name = station?.name?.trim() ?? '';
      if (name.isEmpty) return [];

      var query = client.from('attendant_salary_adjustments').select();
      final filters = <String>['station.eq.$name'];
      if (code != name) filters.add('station.eq.$code');
      query = filters.length == 1
          ? query.eq('station', name)
          : query.or(filters.join(','));

      final data = await query.order('created_at', ascending: false).limit(100);
      return List<Map<String, dynamic>>.from(data as List);
    } catch (e) {
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // OFFLINE QUEUE PAYLOAD DISPATCH DISPATCHERS (PHASE 2)
  // ---------------------------------------------------------------------------

  bool _syncFailure(Object error) {
    if (error is PostgrestException &&
        !{'40001', '40P01', '57014', '53300', 'PGRST301', 'PGRST302'}
            .contains(error.code) &&
        !(error.code?.startsWith('08') ?? false)) return false;
    throw error;
  }

  Future<bool> syncClosingReadingsPayload(Map<String, dynamic> p) async {
    if (!_isConnected)
      return false; // Keep queued until the service is available
    try {
      final shiftId = p['shiftId'] as String;
      final readings = p['readings'] as List;
      final stationCode = p['stationCode']?.toString() ?? '';
      final stationUuid = await _resolveStationUuid(stationCode);
      if (stationUuid == null) return false;
      final resolved = <Map<String, dynamic>>[];
      for (final r in readings) {
        final pumpId = await _resolvePumpId(stationCode,
            id: r['pumpId'] as String?,
            legacyNumber: (r['nozzleNumber'] as num?)?.toInt());
        if (pumpId == null) return false;
        resolved.add(Map<String, dynamic>.from(r as Map)..['pumpId'] = pumpId);
      }
      return await client.rpc('app_save_assigned_closing_readings', params: {
            'p_shift_id': shiftId,
            'p_readings': resolved,
          }) ==
          true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncRemittancePayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      // Client-generated uuid keeps retries idempotent and lets the state
      // layer reference this submission before/after sync.
      final remittanceId = p['id']?.toString() ?? generateUuid();
      final row = <String, dynamic>{
        'id': remittanceId,
        'shift_id': p['shiftId'] ?? 'SHIFT-01',
        'attendant_id': p['attendantId'] ?? 'ATT-01',
        'expected_sales_value': p['expectedSalesValue'] ?? 0.0,
        if (p.containsKey('approvedPumpExpenses'))
          'approved_pump_expenses': p['approvedPumpExpenses'],
        if (p.containsKey('approvedNonSaleFuel'))
          'approved_non_sale_fuel': p['approvedNonSaleFuel'],
        if (p.containsKey('meteredStock')) 'metered_stock': p['meteredStock'],
        'cash_declared': p['cashDeclared'] ?? 0.0,
        'pos_card_declared': p['posCardDeclared'] ?? 0.0,
        'pos_transfer_declared': p['posTransferDeclared'] ?? 0.0,
        'bank_transfer_declared': p['bankTransferDeclared'] ?? 0.0,
        'credit_sales_declared': p['creditSalesDeclared'] ?? 0.0,
        'status': 'submitted',
      };
      try {
        await client.from('remittances').insert(row);
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow;
        // The shift was already handed over: either a retry of the same
        // declaration or an attendant correction of it. The stored figures are
        // refreshed, but the row keeps its identity and its status so attached
        // evidence and a cashier decision are never lost.
        final stored = await client
            .from('remittances')
            .select('id,status,shift_id,attendant_id')
            .eq('id', remittanceId)
            .maybeSingle();
        if (stored == null ||
            stored['shift_id'] != row['shift_id'] ||
            stored['attendant_id'] != row['attendant_id']) return false;
        if (stored['status'] == 'submitted') {
          final update = Map<String, dynamic>.from(row)
            ..remove('id')
            ..remove('status');
          await client
              .from('remittances')
              .update(update)
              .eq('shift_id', row['shift_id'])
              .eq('attendant_id', row['attendant_id']);
        }
      }

      // Persist the attendant's evidence photos against this remittance so
      // the cashier on ANY device can open them during verification.
      final photos = p['evidencePhotos'];
      if (photos is List) {
        // The declared electronic channels tell the reviewer which proof
        // belongs to which collection route.
        final channels = <String>[];
        final rawChannels = p['evidenceChannels'];
        if (rawChannels is List) {
          for (final c in rawChannels.whereType<String>()) {
            if (c.trim().isNotEmpty) channels.add(c.trim());
          }
        }
        var index = 0;
        for (final url in photos.whereType<String>()) {
          final channel =
              channels.isEmpty ? 'pos_slip' : channels[index % channels.length];
          index++;
          final outcome = await _insertTolerant(
            'remittance_evidence',
            <String, dynamic>{
              'id': _stableEvidenceUuid(remittanceId, url),
              'remittance_id': remittanceId,
              'storage_path': url,
              'payment_channel': channel,
              'uploaded_at': DateTime.now().toUtc().toIso8601String(),
            },
            aliases: const {
              'uploaded_at': ['created_at'],
              'created_at': ['uploaded_at'],
            },
            optional: const {'uploaded_at', 'created_at'},
          );
          if (!outcome.stored) {
            // The proof could not be attached: the whole submission is
            // retried so the cashier never verifies against missing slips.
            return false;
          }
        }
      }
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  /// Cashier verification result for a remittance (status is plain text
  /// after the migration, so 'verified' / 'flagged_unresolved' are free-form).
  Future<bool> syncRemittanceVerificationPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      final id = p['id']?.toString();
      if (id == null) return false;
      await client.from('remittances').update({
        'status': p['status'],
        'cashier_notes': p['cashierNotes'],
        'verified_by': p['verifiedBy'],
        'verified_at': p['verifiedAt'] ?? DateTime.now().toIso8601String(),
      }).eq('id', id);
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncCreditSalePayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      final pumpId = await _resolvePumpId(p['stationCode'] as String? ?? '',
          id: p['pumpId'] as String?,
          legacyNumber: (p['nozzleNumber'] as num?)?.toInt());
      if (pumpId == null || p['id'] == null) return false;
      await client.rpc('app_record_credit_sale', params: {
        'p_entry': {...p, 'pumpId': pumpId}
      });

      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncShiftAdjustmentPayload(Map<String, dynamic> p) async {
    if (!_isConnected || authUserId == null) return false;
    try {
      await client.rpc('submit_shift_adjustment', params: {'p_entry': p});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<ShiftAdjustment>?> fetchShiftAdjustments(
      String stationCode) async {
    if (!_isConnected || authUserId == null) return null;
    try {
      final rows = await client
          .from('shift_adjustments')
          .select()
          .eq('station_code', stationCode)
          .order('created_at');
      return rows.map((row) => ShiftAdjustment.fromJson(row)).toList();
    } catch (_) {
      return null;
    }
  }

  Future<ShiftAdjustment?> reviewShiftAdjustment(
      String id, bool approved, String notes) async {
    if (!_isConnected || authUserId == null) return null;
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return null;
    try {
      final row = await snapshot.client.rpc('review_shift_adjustment', params: {
        'p_id': id,
        'p_approved': approved,
        'p_notes': notes,
      });
      return ShiftAdjustment.fromJson(Map<String, dynamic>.from(row as Map));
    } catch (_) {
      return null;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<bool> syncFuelReturnPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    // A current queue entry carries the shift-adjustment envelope; publish it
    // through the audited ledger so approval and the book-stock restore stay
    // atomic.
    final isLedgerEnvelope =
        p['shift_id'] != null && p['kind'] != null && p['evidence'] is List;
    if (isLedgerEnvelope) {
      return await syncShiftAdjustmentPayload(p);
    }
    // Legacy entries predate the ledger. They are archived for manual review
    // instead of being refused forever, so the declared litres and reason are
    // never lost.
    try {
      final row = <String, dynamic>{
        'id': p['id']?.toString() ?? generateUuid(),
        'tank_id': p['tank_id'] ?? p['tankCode'] ?? p['tank'],
        'reason': p['reason'] ?? p['notes'],
        'litres': p['litres'],
        'attendant_id': p['attendant_id'] ?? p['attendantId'],
        'status': 'pending_review',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }..removeWhere((_, value) => value == null);
      final outcome = await _insertTolerant(
        'fuel_returns',
        row,
        optional: const {'tank_id', 'reason', 'litres', 'attendant_id'},
      );
      return outcome.stored;
    } catch (_) {
      return false;
    }
  }

  Future<bool> syncDailyCashAuditPayload(Map<String, dynamic> p) async {
    return await recordDailyCashAuditPayload(p);
  }

  Future<bool> syncBranchExpensePayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      // Upsert: create payloads carry full rows, approve/waive payloads are
      // {id, status, ...} updates â€” a plain insert would conflict on the PK.
      // The branch is stored as a uuid so the row joins to its station; codes
      // are resolved first (uuid values pass straight through).
      final row = _cleanPayload(p);
      final sid = row['station_id']?.toString();
      if (sid != null && sid.isNotEmpty) {
        final stationUuid = await _resolveStationUuid(sid);
        if (stationUuid != null) row['station_id'] = stationUuid;
      }
      await client.from('branch_expenses').upsert(row, onConflict: 'id');
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncTankDipPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      final measuredAt = DateTime.tryParse(p['recorded_at']?.toString() ?? '');
      if (measuredAt == null) return false;
      await client.rpc('app_record_tank_dip', params: {
        'p_entry': {...p, 'recorded_at': measuredAt.toUtc().toIso8601String()}
      });
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncFuelDeliveryPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      await client.rpc('app_record_fuel_delivery', params: {'p_entry': p});
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  /// Price directive row. The station is stored as a uuid (fuel_prices.
  /// station_id), so the queued station code is resolved before the insert.
  Future<bool> syncPriceChangePayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      final row = _cleanPayload(p);
      final sid = row['station_id']?.toString();
      if (sid != null && sid.isNotEmpty) {
        final stationUuid = await _resolveStationUuid(sid);
        if (stationUuid != null) row['station_id'] = stationUuid;
      }
      await client
          .from('fuel_prices')
          .upsert(row, onConflict: 'id', ignoreDuplicates: true);
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncSalaryAdjustmentPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      // Upsert: settlement creation inserts a full row; approve/waive queue
      // {id, status, ...} updates that must not conflict on the PK.
      await client.rpc('app_settle_payroll', params: {'p_entry': p});
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  /// Per-shift shortage/excess adjustments live in the salary ledger table
  /// (attendant_salary_adjustments) - the table the ledger screen reads.
  Future<bool> syncShortageAdjustmentPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      await client
          .from('attendant_salary_adjustments')
          .upsert(_cleanPayload(p), onConflict: 'id');
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  /// Monthly payroll settlements (history + double-settlement guard).
  Future<List<MonthlyPayrollSettlement>> fetchPayrollSettlements() async {
    if (!_isConnected) return [];
    try {
      final data = await client
          .from('attendant_shortages')
          .select()
          .order('created_at', ascending: false)
          .limit(100);
      return (data as List)
          .map((row) => MonthlyPayrollSettlement.fromJson(
              Map<String, dynamic>.from(row as Map)))
          .toList();
    } catch (e) {
      return [];
    }
  }

  /// Remittances read back for the cashier verification queue: each row is
  /// returned raw (plus embedded profile name and evidence photos) so the
  /// state layer can map it onto ShiftSubmission. The remittance table has no
  /// branch column, so the branch is resolved through its shift.
  Future<List<Map<String, dynamic>>> fetchRemittanceRecords(
      {int limit = 100, String? stationCode}) async {
    if (!_isConnected) return [];
    try {
      var query = client.from('remittances').select(
          '*, profiles!remittances_attendant_id_fkey(full_name, display_name), remittance_evidence(storage_path, payment_channel)');

      final code = stationCode?.trim() ?? '';
      if (code.isNotEmpty) {
        final station = await _resolveStation(code);
        final filters = <String>['station_id.eq.$code'];
        if (station?.id != null && station!.id != code) {
          filters.add('station_id.eq.${station.id}');
        }
        var shiftQuery = client.from('shifts').select('id');
        shiftQuery = filters.length == 1
            ? shiftQuery.eq('station_id', code)
            : shiftQuery.or(filters.join(','));
        final shiftRows =
            await shiftQuery.order('created_at', ascending: false).limit(200);
        final shiftIds = (shiftRows as List)
            .map((r) => (r as Map)['id']?.toString())
            .whereType<String>()
            .where((id) => id.isNotEmpty)
            .toList();
        if (shiftIds.isEmpty) return [];
        query = query.inFilter('shift_id', shiftIds);
      }

      final data =
          await query.order('created_at', ascending: false).limit(limit);
      return (data as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    } catch (e) {
      return [];
    }
  }

  /// Credit repayment: decrements the customer's outstanding balance
  /// atomically (floors at zero, stamps last_payment_at).
  Future<bool> syncCreditRepaymentPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      if (p['id'] == null) return false;
      await client.rpc('app_record_credit_repayment', params: {'p_entry': p});

      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncCreditCustomerCreatePayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      final row = _cleanPayload(p);
      final stationCode = row.remove('station_code')?.toString();
      if (stationCode != null) {
        final uuid = await _resolveStationUuid(stationCode);
        if (uuid != null) row['station_id'] = uuid;
      }
      row.removeWhere((k, _) => k == 'product_code' || k == 'tank_code');
      return (await _insertTolerant('credit_customers', row)).stored;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  /// Director-only per-customer setting (the server rejects anyone else).
  Future<bool> setRequisitionSlipRequirement(
      String customerId, bool required) async {
    if (!_isConnected) return false;
    try {
      final rows = await client
          .from('credit_customers')
          .update({'requires_requisition_slip': required})
          .eq('id', customerId)
          .select('id');
      return (rows as List).isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  /// Onboard a credit customer directly (online path).
  Future<bool> createCreditCustomer({
    required String id,
    required String companyName,
    required String contactPerson,
    required int paymentTermsDays,
    required String stationCode,
    double creditLimit = 0,
    bool requiresRequisitionSlip = true,
  }) async {
    if (!_isConnected) return false;
    try {
      final stationUuid = await _resolveStationUuid(stationCode);
      await client.from('credit_customers').insert({
        'requires_requisition_slip': requiresRequisitionSlip,
        'id': id,
        'company_name': companyName,
        'contact_person': contactPerson,
        'payment_terms_days': paymentTermsDays,
        'credit_limit': creditLimit,
        'outstanding_balance': 0,
        'status': 'current',
        if (stationUuid != null) 'station_id': stationUuid,
      });
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> syncTankCreatePayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      final row = _cleanPayload(p)..remove('name');
      final productCode = row.remove('product_code')?.toString();
      final stationCode = row.remove('station_code')?.toString();
      if (productCode != null) {
        final product = await client
            .from('fuel_products')
            .select('id')
            .ilike('code', productCode)
            .limit(1)
            .maybeSingle();
        if (product != null) row['product_id'] = product['id'];
      }
      if (stationCode != null) {
        final uuid = await _resolveStationUuid(stationCode);
        if (uuid != null) row['station_id'] = uuid;
      }
      return (await _insertTolerant('tanks', row)).stored;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  /// Add a tank from Station Setup (online path).
  Future<bool> createTank({
    required String id,
    required String code,
    required String productCode,
    required double capacityLitres,
    required double initialStockLitres,
    required String stationCode,
  }) async {
    if (!_isConnected) return false;
    try {
      final product = await client
          .from('fuel_products')
          .select('id')
          .ilike('code', productCode)
          .limit(1)
          .maybeSingle();
      final stationUuid = await _resolveStationUuid(stationCode);
      await client.from('tanks').insert({
        'id': id,
        'code': code,
        'capacity_litres': capacityLitres,
        'current_dip_litres': initialStockLitres,
        'calculated_stock_litres': initialStockLitres,
        'is_interlocked': false,
        if (product != null) 'product_id': product['id'],
        if (stationUuid != null) 'station_id': stationUuid,
      });
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> syncNozzleCreatePayload(Map<String, dynamic> p) async {
    if (p['id'] == null || p['station_code'] == null) return false;
    // A queued creation that already carries a pump number is a recovered
    // legacy record: keep that number so the forecourt is not renumbered.
    // A brand new pump carries no number, so the server assigns the next one.
    final number = (p['nozzle_number'] as num?)?.toInt();
    if (number != null && number <= 0) return false;
    return await createNozzle(
            id: p['id'] as String,
            displayName: p['display_name'] as String? ?? 'Pump${number ?? ''}',
            productCode: p['product_code'] as String? ?? '',
            tankCode: p['tank_code'] as String? ?? '',
            latestMeterReading:
                (p['latest_meter_reading'] as num?)?.toDouble() ?? double.nan,
            stationCode: p['station_code'] as String,
            legacyNumber: number) !=
        null;
  }

  /// Persist a staff member onboarded while the tablet was offline.
  Future<bool> syncStaffCreatePayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    final id = p['id']?.toString();
    final fullName = p['full_name']?.toString();
    final displayName = p['display_name']?.toString();
    final role = p['role']?.toString();
    if (id == null ||
        id.isEmpty ||
        fullName == null ||
        fullName.isEmpty ||
        displayName == null ||
        displayName.isEmpty ||
        role == null ||
        role.isEmpty) {
      return false;
    }
    try {
      final stationCode = p['station_code']?.toString();
      String? stationId;
      if (role != UserRole.director.name && stationCode != null) {
        stationId = await _resolveStationUuid(stationCode);
      }
      final row = <String, dynamic>{
        'id': id,
        'full_name': fullName,
        'display_name': displayName,
        'role': role,
        'pin_hash': p['pin_hash']?.toString(),
        'phone': p['phone']?.toString(),
        'address': p['address']?.toString(),
        'surety_name': p['surety_name']?.toString(),
        'surety_phone': p['surety_phone']?.toString(),
        'surety_address': p['surety_address']?.toString(),
        'base_salary': (p['base_salary'] as num?)?.toDouble() ?? 0.0,
        'is_active': p['is_active'] != false,
        'cashier_enabled': p['cashier_enabled'] == true,
        if (stationId != null) 'station_id': stationId,
      };
      final outcome = await _insertTolerant(
        'profiles',
        row,
        optional: const {
          'surety_address',
          'surety_phone',
          'surety_name',
          'base_salary',
          'phone',
          'address',
        },
      );
      return outcome.stored;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> createNozzle({
    required String id,
    required String displayName,
    required String productCode,
    required String tankCode,
    required double latestMeterReading,
    required String stationCode,
    int? legacyNumber,
  }) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return null;
    try {
      final row = await snapshot.client.rpc('register_named_pump', params: {
        'p_station_code': stationCode,
        'p_id': id,
        'p_name': NozzleItem.validateName(displayName),
        'p_product_code': productCode,
        'p_tank_code': tankCode,
        'p_opening': latestMeterReading,
        'p_legacy_number': legacyNumber,
      });
      return Map<String, dynamic>.from(row as Map);
    } catch (_) {
      return null;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  Future<String?> renameNozzle(
      String id, String stationCode, String name) async {
    final snapshot = snapshotForAuthenticatedSession();
    if (snapshot == null) return null;
    try {
      final row = await snapshot.client.rpc('rename_named_pump', params: {
        'p_id': id,
        'p_station_code': stationCode,
        'p_name': NozzleItem.validateName(name),
      });
      return (row as Map)['display_name'] as String;
    } catch (_) {
      return null;
    } finally {
      await snapshot.closeSessionSnapshot();
    }
  }

  /// Absolute tank book-stock/physical-dip sync (state enqueues after every
  /// stock mutation so all devices converge on the same numbers).
  Future<bool> syncTankStockPayload(Map<String, dynamic> p) async {
    // Legacy absolute snapshots cannot be safely merged with other devices.
    // Keep these queued for operator review; new delivery/dip paths use RPCs.
    return false;
  }

  Future<bool> syncNotificationPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      try {
        await client.from('app_notifications').insert(_cleanPayload(p));
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow;
      }
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  /// Operational notifications read back after a restart.
  Future<List<ForecourtNotification>> fetchNotifications({
    UserRole? role,
    int limit = 50,
  }) async {
    if (!_isConnected) return [];
    try {
      var query = client.from('app_notifications').select();
      if (role != null) {
        query = query.or('target_role.is.null,target_role.eq.${role.name}');
      }
      final data = await query
          .order('created_at', ascending: false)
          .limit(limit);
      return (data as List).map((row) {
        final m = Map<String, dynamic>.from(row as Map);
        return ForecourtNotification(
          id: (m['id'] as String?) ?? generateUuid(),
          title: (m['title'] as String?) ?? '',
          message: (m['message'] as String?) ?? '',
          type: notificationTypeFromString(m['type'] as String?),
          timestamp: DateTime.tryParse(m['created_at'] as String? ?? '') ??
              DateTime.now(),
          targetRole: m['target_role'] != null
              ? _roleFromString(m['target_role'] as String)
              : null,
          actionRouteName: m['action_route'] as String?,
          isRead: m['is_read'] == true,
        );
      }).toList();
    } catch (e) {
      return [];
    }
  }

  static NotificationType notificationTypeFromString(String? raw) {
    switch (raw) {
      case 'success':
        return NotificationType.success;
      case 'warning':
        return NotificationType.warning;
      case 'critical':
        return NotificationType.critical;
      default:
        return NotificationType.info;
    }
  }

  static UserRole? _roleFromString(String raw) {
    switch (raw) {
      case 'attendant':
        return UserRole.attendant;
      case 'cashier':
        return UserRole.cashier;
      case 'manager':
        return UserRole.manager;
      case 'director':
        return UserRole.director;
      default:
        return null;
    }
  }

  /// Persist the shift session row (the shared shift id every payload uses).
  Future<bool> syncShiftSessionPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      // Match the verified production schema: opened_by, and lowercase enum.
      // Normalize older queued rows without changing their shift identifiers.
      final row = _cleanPayload(p);
      final attendant = row.remove('attendant_id');
      if (attendant != null) row.putIfAbsent('opened_by', () => attendant);
      final shiftType = normalizeShiftType(row['shift_type']?.toString());
      if (shiftType != null) row['shift_type'] = shiftType;
      // A confirmed server session is authoritative; never reinsert it on retry.
      final existing = await client
          .from('shifts')
          .select('id,opened_by')
          .eq('id', row['id'])
          .maybeSingle();
      if (existing != null) return existing['opened_by'] == row['opened_by'];
      // shifts.station_id is text after the migration (station code).
      try {
        await client.from('shifts').insert(row);
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow; // same shift already opened
      }
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncBankDepositRecordPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      final row = _cleanPayload(p);
      final sid = row['station_id']?.toString();
      if (sid == null) return false;
      // bank_deposits.station_id stays a uuid FK â€” resolve the code first.
      final stationUuid = await _resolveStationUuid(sid);
      if (stationUuid == null) return false;
      row['station_id'] = stationUuid;

      await client.from('bank_deposits').insert(row);
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncInterimCashDropPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      // station_id / shift_id are text (station code, 'SHIFT-...' ids).
      await client.from('interim_cash_drops').insert(_cleanPayload(p));
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncPosTransactionPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      // station_id / shift_id are text (station code, 'SHIFT-...' ids).
      await client.from('shift_pos_transactions').insert(_cleanPayload(p));
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncBankDepositPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      await client.from('bank_deposits').update({
        'is_confirmed': true,
        'confirmed_at': p['confirmed_at'] ?? DateTime.now().toIso8601String(),
        if (p['director_notes'] != null) 'director_notes': p['director_notes'],
      }).eq('id', p['id']);
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<bool> syncEvidencePhotoPayload(Map<String, dynamic> p) async {
    if (!_isConnected) return false;
    try {
      String? storagePath = p['path']?.toString();
      final bucket = p['bucket']?.toString() ?? 'remittance-evidence';
      final b64 = p['imageBase64']?.toString();

      // Real upload of the queued image bytes â€” no metadata-only records
      if (b64 == null || b64.isEmpty || storagePath == null) return false;
      final uploadedUrl = await uploadStorageFile(
        bucket: bucket,
        path: storagePath,
        fileBytes: base64Decode(b64),
      );
      if (uploadedUrl == null) return false; // keep queued, retry later
      // The business record already owns the durable reference. Do not create
      // an orphan remittance row for an expense, delivery or teller upload.
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  // ---------------------------------------------------------------------------
  // SUPABASE STORAGE UPLOADS (PHASE 3)
  // ---------------------------------------------------------------------------

  Future<String?> resolveEvidenceUrl(String? reference) async {
    if (!_isConnected || authUserId == null) return null;
    final object =
        EvidenceReference.parse(reference, endpoint: SupabaseConfig.url);
    if (object == null) return null;
    try {
      return await client.storage
          .from(object.bucket)
          .createSignedUrl(object.path, 300);
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteUnusedEvidence(Map<String, dynamic> payload) async {
    if (!_isConnected || authUserId == null) return false;
    final bucket = payload['bucket']?.toString() ?? '';
    final path = payload['path']?.toString() ?? '';
    if (EvidenceReference.parse(EvidenceReference(bucket, path).value) ==
        null) {
      return false;
    }
    try {
      // RLS requires this actor's draft folder and rejects referenced objects.
      final disposable = await client.rpc('app_can_discard_evidence', params: {
        'p_bucket': bucket,
        'p_path': path,
      });
      if (disposable != true) return true; // Retained evidence stays intact.
      await client.storage.from(bucket).remove([path]);
      return true;
    } catch (e) {
      return _syncFailure(e);
    }
  }

  Future<String?> uploadStorageFile({
    required String bucket,
    required String path,
    required Uint8List fileBytes,
  }) async {
    if (!_isConnected ||
        authUserId == null ||
        EvidenceReference.parse(EvidenceReference(bucket, path).value) == null)
      return null;

    try {
      await client.storage.from(bucket).uploadBinary(
            path,
            fileBytes,
            fileOptions:
                const FileOptions(upsert: true, contentType: 'image/jpeg'),
          );

      return EvidenceReference(bucket, path).value;
    } catch (e) {
      return null;
    }
  }
}
