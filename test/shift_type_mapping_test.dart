import 'package:flutter_test/flutter_test.dart';
import 'package:ajadico_gas/core/network/supabase_repository.dart';

void main() {
  test('shift types are normalized to the database enum', () {
    expect(SupabaseRepository.normalizeShiftType('Morning'), 'morning');
    expect(SupabaseRepository.normalizeShiftType('morning'), 'morning');
    expect(SupabaseRepository.normalizeShiftType('AM'), 'morning');

    expect(SupabaseRepository.normalizeShiftType('Evening'),
        'afternoon_evening');
    expect(SupabaseRepository.normalizeShiftType('evening'),
        'afternoon_evening');
    expect(SupabaseRepository.normalizeShiftType('afternoon_evening'),
        'afternoon_evening');
    expect(SupabaseRepository.normalizeShiftType('Afternoon Evening'),
        'afternoon_evening');
    expect(SupabaseRepository.normalizeShiftType('night'),
        'afternoon_evening');

    // Unmappable values are reported so the insert fails loudly instead of
    // recording the wrong shift.
    expect(SupabaseRepository.normalizeShiftType(null), isNull);
    expect(SupabaseRepository.normalizeShiftType(''), isNull);
    expect(SupabaseRepository.normalizeShiftType('swing shift'), isNull);
  });
}
