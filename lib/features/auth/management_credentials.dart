/// Management signs in with email and password; station staff use a separate PIN flow.
class ManagementCredentials {
  static bool validEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());
}
