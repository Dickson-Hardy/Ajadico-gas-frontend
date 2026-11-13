enum UserRole {
  attendant,
  cashier,
  manager,
  director,
}

class UserProfile {
  final String id;
  final String displayName;
  final String fullName;
  final UserRole role;
  final String stationName;
  final String? stationId;
  final String? phone;
  final String? address; // Staff residential address
  final String? suretyName; // Shortee / Guarantor full name (§2.2)
  final String? suretyPhone; // Shortee / Guarantor phone number
  final String? suretyAddress; // Shortee / Guarantor address
  final double baseSalary;
  final bool isActive;
  final bool cashierEnabled;
  bool get canActAsCashier =>
      isActive &&
      (role == UserRole.cashier ||
          (role == UserRole.manager && cashierEnabled));

  bool get canRecordDailyDip => isActive && role == UserRole.manager;
  bool get canRecordDelivery =>
      isActive && (role == UserRole.manager || role == UserRole.director);
  bool get canHandCashToAdmin =>
      isActive && (role == UserRole.manager || role == UserRole.cashier);
  bool get canApproveSalary => isActive && role == UserRole.director;
  bool get canPayApprovedSalary =>
      isActive && (role == UserRole.director || role == UserRole.cashier);

  UserProfile withCashierEnabled(bool enabled) => UserProfile(
        id: id,
        displayName: displayName,
        fullName: fullName,
        role: role,
        stationName: stationName,
        stationId: stationId,
        phone: phone,
        address: address,
        suretyName: suretyName,
        suretyPhone: suretyPhone,
        suretyAddress: suretyAddress,
        baseSalary: baseSalary,
        isActive: isActive,
        isPendingSync: isPendingSync,
        cashierEnabled: enabled,
      );

  /// True while the staff record only exists in the local outbox and has not
  /// been persisted on the server yet.
  final bool isPendingSync;

  const UserProfile({
    required this.id,
    required this.displayName,
    required this.fullName,
    required this.role,
    required this.stationName,
    this.stationId,
    this.phone,
    this.address,
    this.suretyName,
    this.suretyPhone,
    this.suretyAddress,
    this.baseSalary = 0.0,
    this.isActive = true,
    this.cashierEnabled = false,
    this.isPendingSync = false,
  });

  /// Neutral identity while no authenticated session is active.
  static const signedOut = UserProfile(
    id: '',
    displayName: 'Not signed in',
    fullName: 'Not signed in',
    role: UserRole.attendant,
    stationName: '',
    isActive: false,
  );
}
