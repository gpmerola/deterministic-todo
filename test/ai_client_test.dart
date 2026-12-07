import 'dart:convert';

import 'package:deterministic_todo/services/ai_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The provider client outlives the ✨ capture removed in build 361.
void main() {
  group('richieste al fornitore', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('DeepSeek in modalità json, senza chiave nessuna richiesta', () async {
      final requests = <http.Request>[];
      final settings = AiSettings();
      final client = AiClient(
        settings,
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '{"items":[]}'},
                },
              ],
            }),
            200,
          );
        }),
      );
      await expectLater(
        client.completeJson(system: 's', user: 'u'),
        throwsA(
          isA<AiException>().having((e) => e.failure, 'f', AiFailure.noKey),
        ),
      );
      expect(requests, isEmpty);

      await settings.save(AiProvider.deepseek, 'sk-1');
      expect(await client.completeJson(system: 's', user: 'u'), '{"items":[]}');
      final body = jsonDecode(requests.single.body) as Map;
      expect(
        requests.single.url.toString(),
        'https://api.deepseek.com/chat/completions',
      );
      expect(requests.single.headers['Authorization'], 'Bearer sk-1');
      expect(body['model'], 'deepseek-flash');
      expect(body['response_format'], {'type': 'json_object'});
      // Reasoning ran out of tokens on longer notes: off, more room.
      expect(body['thinking'], {'type': 'disabled'});
      expect(body['max_tokens'], 4096);
      expect((body['messages'] as List).first, {
        'role': 'system',
        'content': 's',
      });
    });

    test(
      'Claude legge i blocchi di testo; 401 diventa chiave rifiutata',
      () async {
        final settings = AiSettings();
        await settings.save(AiProvider.anthropic, 'sk-ant');
        var status = 200;
        final client = AiClient(
          settings,
          client: MockClient((request) async {
            expect(
              request.url.toString(),
              'https://api.anthropic.com/v1/messages',
            );
            expect(
              (jsonDecode(request.body) as Map)['model'],
              'claude-haiku-4-5',
            );
            return http.Response(
              jsonEncode({
                'content': [
                  {'type': 'text', 'text': '{"items":'},
                  {'type': 'text', 'text': '[]}'},
                ],
              }),
              status,
            );
          }),
        );
        expect(
          await client.completeJson(system: 's', user: 'u'),
          '{"items":[]}',
        );
        status = 401;
        await expectLater(
          client.completeJson(system: 's', user: 'u'),
          throwsA(
            isA<AiException>().having(
              (e) => e.failure,
              'f',
              AiFailure.rejected,
            ),
          ),
        );
      },
    );
  });

  test('una risposta troncata ha un messaggio dedicato', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = AiSettings();
    await settings.save(AiProvider.deepseek, 'sk-1');
    final client = AiClient(
      settings,
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'length',
                'message': {'content': '{"items":[{"type":"ta'},
              },
            ],
          }),
          200,
        ),
      ),
    );
    await expectLater(
      client.completeJson(system: 's', user: 'u'),
      throwsA(
        isA<AiException>().having((e) => e.failure, 'f', AiFailure.truncated),
      ),
    );
  });
}
