import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ajadico_gas/core/network/supabase_repository.dart';
import 'support/cash_visibility_fixture.dart';

void main() {
  for (final fail in [false, true]) {
    test(
        fail
            ? 'cash read failures are surfaced instead of returning an empty ledger'
            : 'cash read uses the authorized station receipt RPC and returns names and pumps',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final endpoint = 'http://127.0.0.1:${server.port}';
      final requests = <Uri>[];
      server.listen((request) async {
        requests.add(request.uri);
        final input =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        expect(input['p_station_id'], station);
        final explicit = request.uri.path.endsWith('/rpc/app_cash_submissions');
        request.response.headers.contentType = ContentType.json;
        if (fail || !explicit) {
          request.response.statusCode = 400;
          request.response.write(jsonEncode({
            'code': 'PGRST201',
            'message':
                'More than one relationship found between interim_cash_drops and profiles'
          }));
        } else {
          request.response.write(jsonEncode(rows()));
        }
        await request.response.close();
      });
      final client = SupabaseClient(endpoint, 'test-only-public-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false));
      final repo = SupabaseRepository.forTesting(client,
          endpoint: endpoint, publishableKey: 'test-only-public-key');
      try {
        if (fail) {
          await expectLater(repo.fetchInterimCashDrops(station),
              throwsA(isA<PostgrestException>()));
        } else {
          final cash = await repo.fetchInterimCashDrops(station);
          expect(cash.length, 4);
          expect(cash.first.attendantName, 'Attendant 1');
          expect(cash.first.pumpNames, ['PMS Pump 1', 'PMS Pump 2']);
          expect(cash.every((d) => !d.isAcknowledged), isTrue);
        }
        expect(
            requests.single.path.endsWith('/rpc/app_cash_submissions'), isTrue);
      } finally {
        await client.dispose();
        await server.close(force: true);
      }
    });
  }
}
