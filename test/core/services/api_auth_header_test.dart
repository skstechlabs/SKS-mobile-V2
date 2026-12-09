// Unit tests for the Authorization-header builder added by FEAT-001 of the
// daily-reminders-token-fix task. Both functions are static and pure, so no
// Dio instance, network or mocks are needed.
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/services/api_service.dart';

void main() {
  group('ApiService.sanitizeBearerToken', () {
    test('passes a plain token through', () {
      expect(ApiService.sanitizeBearerToken('abc'), 'abc');
    });

    test('strips an existing Bearer prefix, any case', () {
      expect(ApiService.sanitizeBearerToken('Bearer abc'), 'abc');
      expect(ApiService.sanitizeBearerToken('bearer abc'), 'abc');
      expect(ApiService.sanitizeBearerToken('BEARER abc'), 'abc');
    });

    test('trims whitespace and removes CR/LF', () {
      expect(ApiService.sanitizeBearerToken('  abc\n'), 'abc');
      expect(ApiService.sanitizeBearerToken('ab\r\nc'), 'abc');
    });

    test('strips wrapping double quotes left by a JSON-encoded value', () {
      expect(ApiService.sanitizeBearerToken('"abc"'), 'abc');
    });

    test('returns null for null, empty and whitespace-only values', () {
      expect(ApiService.sanitizeBearerToken(null), isNull);
      expect(ApiService.sanitizeBearerToken(''), isNull);
      expect(ApiService.sanitizeBearerToken('   '), isNull);
      expect(ApiService.sanitizeBearerToken('Bearer '), isNull);
    });
  });

  group('ApiService.authHeaders', () {
    test('builds a single Bearer header', () {
      expect(ApiService.authHeaders('abc'), {'Authorization': 'Bearer abc'});
    });

    test('never produces a double Bearer prefix', () {
      expect(ApiService.authHeaders('Bearer abc'), {'Authorization': 'Bearer abc'});
      expect(ApiService.authHeaders('bearer abc'), {'Authorization': 'Bearer abc'});
    });

    test('normalises padded and quoted tokens', () {
      expect(ApiService.authHeaders('  abc\n'), {'Authorization': 'Bearer abc'});
      expect(ApiService.authHeaders('"abc"'), {'Authorization': 'Bearer abc'});
    });

    test('leaves a realistic 3-segment JWT intact', () {
      const jwt =
          'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9'
          '.eyJ1aWQiOiJTS1MwMUEwMDAwMTMiLCJpYXQiOjE3MzM1MDAwMDB9'
          '.s5Nq5rKqHcB9m1WQFhq2dFJ0pB6o7hX3kTzVxYbA1Cg';

      final headers = ApiService.authHeaders(jwt);

      expect(headers, isNotNull);
      final sent = headers!['Authorization']!;
      expect(sent, 'Bearer $jwt');
      expect(sent.substring('Bearer '.length).split('.').length, 3);
    });

    test('returns null headers for unusable tokens', () {
      expect(ApiService.authHeaders(null), isNull);
      expect(ApiService.authHeaders(''), isNull);
      expect(ApiService.authHeaders('   '), isNull);
    });
  });
}
