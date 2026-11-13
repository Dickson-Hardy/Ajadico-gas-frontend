import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Security event types for forecourt audit trail
enum SecurityEventType {
  loginSuccess,
  loginFailure,
  inactivityAutoLogout,
  bruteForceLockout,
  managerOverrideUnlock,
  meterOverrideAttempt,
}

class SecurityAuditEntry {
  final String id;
  final SecurityEventType type;
  final String description;
  final String stationId;
  final String actorId;
  final DateTime timestamp;

  SecurityAuditEntry({
    required this.id,
    required this.type,
    required this.description,
    required this.stationId,
    required this.actorId,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'description': description,
        'stationId': stationId,
        'actorId': actorId,
        'timestamp': timestamp.toIso8601String(),
      };

  static SecurityAuditEntry? fromJson(Map<String, dynamic> json) {
    final typeName = json['type']?.toString();
    final type = SecurityEventType.values
        .where((value) => value.name == typeName)
        .firstOrNull;
    if (type == null) return null;
    final timestamp = DateTime.tryParse(json['timestamp']?.toString() ?? '');
    if (timestamp == null) return null;
    return SecurityAuditEntry(
      id: json['id']?.toString() ?? '',
      type: type,
      description: json['description']?.toString() ?? '',
      stationId: json['stationId']?.toString() ?? '',
      actorId: json['actorId']?.toString() ?? '',
      timestamp: timestamp,
    );
  }
}

/// Per actor lockout state. The counter is scoped to one staff member at one
/// branch so a shared forecourt tablet is never locked out by somebody else's
/// mistyped PIN.
class _ActorLockout {
  int failedAttempts = 0;
  DateTime? lockedUntil;

  _ActorLockout({this.failedAttempts = 0, this.lockedUntil});

  Map<String, dynamic> toJson() => {
        'failedAttempts': failedAttempts,
        'lockedUntil': lockedUntil?.toIso8601String(),
      };

  static _ActorLockout? fromJson(Map<String, dynamic> json) {
    final failed = json['failedAttempts'];
    final until = DateTime.tryParse(json['lockedUntil']?.toString() ?? '');
    return _ActorLockout(
      failedAttempts: failed is int ? failed : 0,
      lockedUntil: until,
    );
  }
}

/// Forecourt Tablet Kiosk Hardening & Security Manager (BRD §2.1–§2.4)
/// Enforces:
/// 1. 60-second inactivity auto-logout on pump island tablets
/// 2. 3-attempt brute-force PIN lockout with 15-minute cooldown, scoped to
///    the staff member and branch that failed
/// 3. Station manager override protocol
/// 4. Security audit logging that survives an application restart
class KioskSecurityManager extends ChangeNotifier {
  static final KioskSecurityManager instance = KioskSecurityManager._internal();
  KioskSecurityManager._internal();

  /// A second manager, used by the tests to simulate an application restart.
  @visibleForTesting
  factory KioskSecurityManager.forTesting() => KioskSecurityManager._internal();

  Future<void> _lastWrite = Future<void>.value();

  static const String lockoutStateKey = 'kiosk_security_lockouts';
  static const String auditStateKey = 'kiosk_security_audit';
  static const int maxPersistedAuditEntries = 500;

  // 1. Inactivity Watchdog State
  static const int inactivityTimeoutSeconds = 60;
  static const int managementTimeoutSeconds = 15 * 60;
  int _sessionTimeoutSeconds = inactivityTimeoutSeconds;
  int get sessionTimeoutSeconds => _sessionTimeoutSeconds;
  static const int warningThresholdSeconds = 10;

  Timer? _inactivityTimer;
  int _secondsRemaining = inactivityTimeoutSeconds;
  bool _isWarningActive = false;
  VoidCallback? _onAutoLogoutCallback;

  int get secondsRemaining => _secondsRemaining;
  bool get isWarningActive => _isWarningActive;

  // 2. Brute-Force PIN Lockout State (per staff member and branch)
  static const int maxFailedAttempts = 3;
  static const int lockoutDurationSeconds = 900; // 15 minutes

  final Map<String, _ActorLockout> _lockouts = {};
  String _activeActorKey = '';
  DateTime? _deviceLockedUntil;
  int _deviceFailedAttempts = 0;
  Timer? _lockoutCountdownTimer;
  int _lockoutSecondsRemaining = 0;

  /// Failed attempts for the staff member that was last challenged.
  int get failedAttempts =>
      _activeActorKey.isEmpty ? 0 : (_lockouts[_activeActorKey]?.failedAttempts ?? 0);

  /// The tablet is locked: either the whole device (failures that could not
  /// be attributed to a staff member) or the signed in staff member.
  bool get isLockedOut => _deviceLockedRemaining > 0 || isSessionActorLockedOut;

  /// The signed in staff member is locked out.
  bool get isSessionActorLockedOut => _sessionActorId.isEmpty
      ? false
      : isActorLockedOut(_sessionActorId, stationId: _sessionStationId);

  int get lockoutSecondsRemaining => _deviceLockedRemaining > 0
      ? _deviceLockedRemaining
      : _lockoutSecondsRemaining;

  int get _deviceLockedRemaining {
    final until = _deviceLockedUntil;
    if (until == null) return 0;
    final remaining = until.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) {
      _deviceLockedUntil = null;
      return 0;
    }
    return remaining;
  }

  /// True when this staff member at this branch is inside a lockout window.
  bool isActorLockedOut(String actorId, {String? stationId}) {
    if (actorId.isEmpty) return false;
    final entry = _lockouts[_lockoutKey(stationId ?? _sessionStationId, actorId)];
    if (entry == null) return false;
    final until = entry.lockedUntil;
    if (until == null) return false;
    if (DateTime.now().isBefore(until)) return true;
    entry.lockedUntil = null;
    entry.failedAttempts = 0;
    _persistLockouts();
    return false;
  }

  /// Seconds left on this staff member's lockout.
  int lockoutSecondsForActor(String actorId, {String? stationId}) {
    if (actorId.isEmpty) return 0;
    final entry = _lockouts[_lockoutKey(stationId ?? _sessionStationId, actorId)];
    final until = entry?.lockedUntil;
    if (until == null) return 0;
    final remaining = until.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) return 0;
    return remaining;
  }

  // 3. Audit Trail
  final List<SecurityAuditEntry> _auditTrail = [];
  List<SecurityAuditEntry> get auditTrail => List.unmodifiable(_auditTrail);

  // Active session context for audit entries generated by the watchdog
  String _sessionStationId = '';
  String _sessionActorId = '';

  static String _lockoutKey(String stationId, String actorId) =>
      '${stationId.trim()}|${actorId.trim()}';

  /// Records who is signed in and where, so watchdog audit entries are not
  /// tied to a hardcoded station.
  void setSessionContext({required String stationId, required String actorId}) {
    _sessionStationId = stationId;
    _sessionActorId = actorId;
    resetInactivityTimer();
  }

  /// Policy follows the authenticated role, never the chosen device mode.
  void useManagementIdlePolicy(bool isManagement) {
    _sessionTimeoutSeconds =
        isManagement ? managementTimeoutSeconds : inactivityTimeoutSeconds;
    resetInactivityTimer();
  }

  /// Initialize the watchdog with an auto-logout handler
  void initialize({required VoidCallback onAutoLogout}) {
    _onAutoLogoutCallback = onAutoLogout;
    resetInactivityTimer();
  }

  /// Called on any forecourt touch, pointer movement, or keyboard interaction
  void recordUserInteraction() {
    if (_isWarningActive) {
      _isWarningActive = false;
      notifyListeners();
    }
    _secondsRemaining = _sessionTimeoutSeconds;
  }

  /// Reset the timer whenever a new session starts
  void resetInactivityTimer() {
    _inactivityTimer?.cancel();
    _secondsRemaining = _sessionTimeoutSeconds;
    _isWarningActive = false;
    if (_sessionActorId.isEmpty) return;

    _inactivityTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 0) {
        _secondsRemaining--;

        if (_secondsRemaining <= warningThresholdSeconds && !_isWarningActive) {
          _isWarningActive = true;
          notifyListeners();
        }

        if (_secondsRemaining <= 0) {
          _triggerAutoLogout();
        }
      }
    });
  }

  void _triggerAutoLogout() {
    _inactivityTimer?.cancel();
    _isWarningActive = false;

    _logSecurityEvent(
      type: SecurityEventType.inactivityAutoLogout,
      description:
          'Session inactivity timeout ($_sessionTimeoutSeconds seconds) triggered automatic logout',
      stationId: _sessionStationId,
      actorId: _sessionActorId,
    );

    notifyListeners();
    _onAutoLogoutCallback?.call();
  }

  // ---------------------------------------------------------------------------
  // BRUTE-FORCE PIN LOCKOUT PROTOCOL
  // ---------------------------------------------------------------------------

  /// Record a failed PIN attempt. The counter belongs to the staff member and
  /// branch that were challenged, so one person's typos never lock the shared
  /// tablet for everybody else. Failures that cannot be attributed to a staff
  /// member (no identity selected) lock the device itself.
  void recordFailedPinAttempt(
      {required String actorId, required String stationId}) {
    if (actorId.trim().isEmpty) {
      _deviceFailedAttempts++;
      _logSecurityEvent(
        type: SecurityEventType.loginFailure,
        description:
            'Failed PIN attempt $_deviceFailedAttempts of $maxFailedAttempts without an identified staff member',
        stationId: stationId,
        actorId: actorId,
      );
      if (_deviceFailedAttempts >= maxFailedAttempts) {
        _deviceFailedAttempts = 0;
        _triggerDeviceLockout(stationId: stationId, actorId: actorId);
      } else {
        _persistLockouts();
        notifyListeners();
      }
      return;
    }

    final key = _lockoutKey(stationId, actorId);
    final entry = _lockouts.putIfAbsent(key, _ActorLockout.new);
    _activeActorKey = key;
    entry.failedAttempts++;

    _logSecurityEvent(
      type: SecurityEventType.loginFailure,
      description:
          'Failed PIN attempt ${entry.failedAttempts} of $maxFailedAttempts for $actorId',
      stationId: stationId,
      actorId: actorId,
    );

    if (entry.failedAttempts >= maxFailedAttempts) {
      _triggerLockout(
          stationId: stationId, actorId: actorId, entry: entry);
    } else {
      _persistLockouts();
      notifyListeners();
    }
  }

  /// Record a successful PIN entry. Only that staff member's counter resets.
  void recordSuccessfulPin(
      {required String actorId, required String stationId}) {
    final key = _lockoutKey(stationId, actorId);
    final entry = _lockouts[key];
    if (entry != null) {
      entry.failedAttempts = 0;
      entry.lockedUntil = null;
    }
    _activeActorKey = key;
    _isWarningActive = false;
    _secondsRemaining = _sessionTimeoutSeconds;

    _logSecurityEvent(
      type: SecurityEventType.loginSuccess,
      description: 'Successful PIN authentication for $actorId',
      stationId: stationId,
      actorId: actorId,
    );

    _persistLockouts();
    resetInactivityTimer();
    notifyListeners();
  }

  void _triggerLockout({
    required String stationId,
    required String actorId,
    required _ActorLockout entry,
  }) {
    entry.lockedUntil =
        DateTime.now().add(const Duration(seconds: lockoutDurationSeconds));
    _lockoutSecondsRemaining = lockoutDurationSeconds;

    _logSecurityEvent(
      type: SecurityEventType.bruteForceLockout,
      description:
          '$maxFailedAttempts consecutive invalid PINs entered for $actorId. Sign-in locked for 15 minutes',
      stationId: stationId,
      actorId: actorId,
    );

    _startLockoutCountdown();
    _persistLockouts();
    notifyListeners();
  }

  void _triggerDeviceLockout({required String stationId, required String actorId}) {
    _deviceLockedUntil =
        DateTime.now().add(const Duration(seconds: lockoutDurationSeconds));
    _lockoutSecondsRemaining = lockoutDurationSeconds;

    _logSecurityEvent(
      type: SecurityEventType.bruteForceLockout,
      description:
          '$maxFailedAttempts consecutive invalid PINs entered without an identified staff member. Forecourt tablet locked for 15 minutes',
      stationId: stationId,
      actorId: actorId,
    );

    _startLockoutCountdown();
    _persistLockouts();
    notifyListeners();
  }

  void _startLockoutCountdown() {
    _lockoutCountdownTimer?.cancel();
    _lockoutCountdownTimer =
        Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = _deviceLockedRemaining > 0
          ? _deviceLockedRemaining
          : _sessionActorLockoutRemaining;
      if (remaining <= 0) {
        _clearLockout();
      } else {
        _lockoutSecondsRemaining = remaining;
        notifyListeners();
      }
    });
  }

  int get _sessionActorLockoutRemaining => _sessionActorId.isEmpty
      ? 0
      : lockoutSecondsForActor(_sessionActorId, stationId: _sessionStationId);

  /// Called only after the authentication service verifies an active manager.
  void unlockAfterManagerVerification({
    required String managerId,
    required String stationId,
  }) {
    _logSecurityEvent(
      type: SecurityEventType.managerOverrideUnlock,
      description: 'Verified manager $managerId cleared the terminal lockout',
      stationId: stationId,
      actorId: managerId,
    );
    _clearLockout(clearActorLockouts: true);
  }

  void _clearLockout({bool clearActorLockouts = false}) {
    _deviceLockedUntil = null;
    _deviceFailedAttempts = 0;
    _lockoutSecondsRemaining = 0;
    _lockoutCountdownTimer?.cancel();
    if (clearActorLockouts) {
      for (final entry in _lockouts.values) {
        entry.lockedUntil = null;
        entry.failedAttempts = 0;
      }
    }
    _persistLockouts();
    resetInactivityTimer();
    notifyListeners();
  }

  void _logSecurityEvent({
    required SecurityEventType type,
    required String description,
    required String stationId,
    required String actorId,
  }) {
    final entry = SecurityAuditEntry(
      id: 'SEC-${DateTime.now().millisecondsSinceEpoch}',
      type: type,
      description: description,
      stationId: stationId,
      actorId: actorId,
      timestamp: DateTime.now(),
    );
    _auditTrail.add(entry);
    if (_auditTrail.length > maxPersistedAuditEntries) {
      _auditTrail.removeRange(0, _auditTrail.length - maxPersistedAuditEntries);
    }
    _persistAudit();
    if (kDebugMode) {
      print(
          '[SECURITY AUDIT] [${entry.type.name.toUpperCase()}] ${entry.description}');
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Persistence — a lockout and the audit trail must survive a restart
  // ---------------------------------------------------------------------------

  /// Restores the persisted lockouts and audit trail. Call once at start-up.
  Future<void> loadPersistedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawLockouts = prefs.getString(lockoutStateKey);
      if (rawLockouts != null && rawLockouts.isNotEmpty) {
        final decoded = jsonDecode(rawLockouts);
        if (decoded is Map) {
          final stored = decoded['lockouts'];
          if (stored is Map) {
            stored.forEach((key, value) {
              if (value is Map<String, dynamic>) {
                final entry = _ActorLockout.fromJson(value);
                if (entry == null) return;
                if (entry.lockedUntil != null &&
                    !DateTime.now().isBefore(entry.lockedUntil!)) {
                  entry.lockedUntil = null;
                  entry.failedAttempts = 0;
                  return;
                }
                _lockouts[key.toString()] = entry;
              }
            });
          }
          final deviceAttempts = decoded['deviceFailedAttempts'];
          if (deviceAttempts is int) _deviceFailedAttempts = deviceAttempts;
          final deviceUntil =
              DateTime.tryParse(decoded['deviceLockedUntil']?.toString() ?? '');
          if (deviceUntil != null && DateTime.now().isBefore(deviceUntil)) {
            _deviceLockedUntil = deviceUntil;
          }
        }
      }
      final rawAudit = prefs.getString(auditStateKey);
      if (rawAudit != null && rawAudit.isNotEmpty) {
        final decoded = jsonDecode(rawAudit);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final entry = SecurityAuditEntry.fromJson(item);
              if (entry != null) _auditTrail.add(entry);
            }
          }
        }
      }
      notifyListeners();
    } catch (_) {
      // Persistence is best effort: a tablet without storage access still
      // enforces the in-memory policy.
    }
  }

  void _persistLockouts() {
    final payload = <String, dynamic>{
      'lockouts': <String, dynamic>{
        for (final entry in _lockouts.entries) entry.key: entry.value.toJson(),
      },
      'deviceFailedAttempts': _deviceFailedAttempts,
      'deviceLockedUntil': _deviceLockedUntil?.toIso8601String(),
    };
    _write(lockoutStateKey, jsonEncode(payload));
  }

  void _persistAudit() {
    final payload =
        _auditTrail.map((entry) => entry.toJson()).toList(growable: false);
    _write(auditStateKey, jsonEncode(payload));
  }

  void _write(String key, String value) {
    // Chained so the persisted state is always written in order and a test
    // can await the whole chain.
    _lastWrite = _lastWrite.then((_) => _writeAsync(key, value));
  }

  Future<void> _writeAsync(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    } catch (_) {
      // Best effort only — see loadPersistedState().
    }
  }

  /// Waits for the last persisted write to land (tests).
  @visibleForTesting
  Future<void> flushPersistence() => _lastWrite;

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    _lockoutCountdownTimer?.cancel();
    super.dispose();
  }
}
