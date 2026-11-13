const station = '00000000-0000-4000-8000-000000000001';
List<Map<String, dynamic>> rows() => List.generate(
    4,
    (i) => {
          'id': 'cash-$i',
          'station_id': station,
          'attendant_id': 'attendant-$i',
          'shift_id': 'shift-$i',
          'amount': 20000 + i * 1000,
          'attendant_name': 'Attendant ${i + 1}',
          'pump_names': ['PMS Pump 1', 'PMS Pump 2'],
          'status': 'pending',
          'created_at': '2026-10-28T10:00:00Z',
          'profiles': {
            'display_name': 'Attendant ${i + 1}',
            'full_name': 'Attendant ${i + 1}'
          }
        });
