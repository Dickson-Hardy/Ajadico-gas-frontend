/// Station accounting uses Lagos time, independently of the tablet timezone.
class BusinessDay {
  static DateTime lagos(DateTime instant) =>
      instant.toUtc().add(const Duration(hours: 1));
  static String key(DateTime instant) {
    final d = lagos(instant);
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static DateTime startUtc(DateTime instant) {
    final d = lagos(instant);
    return DateTime.utc(d.year, d.month, d.day)
        .subtract(const Duration(hours: 1));
  }
}
