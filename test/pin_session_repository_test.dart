import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ajadico_gas/core/network/supabase_repository.dart';
import 'package:ajadico_gas/models/user_profile.dart';

void main() {
  for (final role in [
    'attendant',
    'cashier',
    'manager',
    'director',
    'wrong-station',
    'wrong-identity'
  ]) {
    test('PIN session validates backend identity and routes $role correctly',
        () async {
      const authId = '00000000-0000-4000-8000-000000000001';
      const station = '00000000-0000-4000-8000-000000000002';
      final user = {
        'id': authId,
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'staff@test.invalid',
        'email_confirmed_at': '2026-01-01T00:00:00Z',
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': {},
        'user_metadata': {}
      };
      final expiry = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
      String encode(Object data) =>
          base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=', '');
      final token = '${encode({'alg': 'HS256', 'typ': 'JWT'})}.${encode({
            'sub': authId,
            'exp': expiry,
            'role': 'authenticated'
          })}.test';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final endpoint = 'http://127.0.0.1:${server.port}';
      server.listen((request) async {
        Object body;
        if (request.uri.path.endsWith('/tablet-login')) {
          final input =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          expect(input['station_id'], station);
          expect(input['pin'], '00334455');
          body = {'refresh_token': 'test-refresh'};
        } else if (request.uri.path.endsWith('/token')) {
          body = {
            'access_token': token,
            'refresh_token': 'test-refresh',
            'token_type': 'bearer',
            'expires_in': 3600,
            'expires_at': expiry,
            'user': user
          };
        } else if (request.uri.path.endsWith('/user')) {
          body = user;
        } else if (request.uri.path.endsWith('/current_staff_profile')) {
          body = {
            'id': 'profile-id',
            'auth_user_id': role == 'wrong-identity' ? 'another-user' : authId,
            'station_id': role == 'wrong-station' ? 'another-station' : station,
            'station_name': 'Assigned station',
            'display_name': 'Staff',
            'cashier_enabled': role == 'manager',
            'full_name': 'Staff Member',
            'role': ['wrong-station', 'wrong-identity'].contains(role)
                ? 'manager'
                : role,
            'is_active': true
          };
        } else {
          body = {};
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(body));
        await request.response.close();
      });
      final client = SupabaseClient(endpoint, 'test-only-public-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false));
      final repo = SupabaseRepository.forTesting(client,
          endpoint: endpoint, publishableKey: 'test-only-public-key');
      try {
        final signIn = repo.signInTablet(
            stationId: station, identifier: 'Staff', pin: '00334455');
        if (['director', 'wrong-station', 'wrong-identity'].contains(role)) {
          await expectLater(signIn, throwsStateError);
          expect(client.auth.currentSession, isNull);
        } else {
          final profile = await signIn;
          expect(profile.role, UserRole.values.byName(role));
          expect(profile.stationId, station);
          expect(profile.cashierEnabled, role == 'manager');
          expect(repo.authUserId, authId);
        }
      } finally {
        await client.dispose();
        await server.close(force: true);
      }
    });
  }
}
