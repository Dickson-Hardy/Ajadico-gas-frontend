/// Shared date and time formatting for the operational workspace.
///
/// All screens show shift times the same way: a 12-hour clock in the local
/// timezone, because the tablets are shared and may travel between branches.

/// `h:mm AM/PM` for the given instant, converted to the device timezone.
String formatClockTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour == 0 ? 12 : (local.hour > 12 ? local.hour - 12 : local.hour);
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $period';
}

/// `d/M/y at h:mm AM/PM` for the given instant.
String formatDateAndTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour < 12 ? 'AM' : 'PM';
  return '${local.day}/${local.month}/${local.year} at $hour:$minute $period';
}
