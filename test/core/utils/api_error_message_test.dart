// Unit tests for the error_code -> translation key mapper added by
// FEAT-001 of the daily-reminders-token-fix task.
//
// The bug this guards against: ApiService._handleError returns the raw
// backend `message`, so a 401 from GET /api/reminders used to render the
// literal string 'Invalid token format' in a red SnackBar.
// `apiErrorMessageKey` must classify by `error_code` only and must never
// return (or read) the backend message.
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/utils/api_error_message.dart';

void main() {
  group('apiErrorMessageKey', () {
    test('the reported INVALID_TOKEN 401 maps to the session-expired key', () {
      const response = <String, dynamic>{
        'success': false,
        'message': 'Invalid token format',
        'error_code': 'INVALID_TOKEN',
      };

      final key = apiErrorMessageKey(response);

      expect(key, 'session_expired_login_again');
      expect(key, isNot('Invalid token format'));
      expect(key, isNot(response['message']));
    });

    test('auth/session error codes map to session_expired_login_again', () {
      for (final code in const [
        'NO_TOKEN',
        'INVALID_TOKEN',
        'TOKEN_INVALID',
        'SERVICE_UNAVAILABLE',
      ]) {
        expect(
          apiErrorMessageKey({'error_code': code}),
          'session_expired_login_again',
          reason: 'error_code $code',
        );
      }
    });

    test('connectivity error codes map to network_error_check_connection', () {
      for (final code in const [
        'NETWORK_ERROR',
        'DNS_RESOLUTION_FAILED',
        'CONNECTION_TIMEOUT',
        'SEND_TIMEOUT',
        'RECEIVE_TIMEOUT',
      ]) {
        expect(
          apiErrorMessageKey({'error_code': code}),
          'network_error_check_connection',
          reason: 'error_code $code',
        );
      }
    });

    test('server-side error codes map to error_server', () {
      for (final code in const ['SERVER_ERROR', 'SSL_ERROR']) {
        expect(
          apiErrorMessageKey({'error_code': code}),
          'error_server',
          reason: 'error_code $code',
        );
      }
    });

    test('unrecognised, null and absent error codes map to error_unknown', () {
      expect(apiErrorMessageKey({'error_code': 'CANCELLED'}), 'error_unknown');
      expect(apiErrorMessageKey({'error_code': 'UNKNOWN_ERROR'}), 'error_unknown');
      expect(apiErrorMessageKey({'error_code': null}), 'error_unknown');
      expect(apiErrorMessageKey(<String, dynamic>{}), 'error_unknown');
    });

    test('never surfaces the backend message, whatever it says', () {
      const response = <String, dynamic>{
        'success': false,
        'message': 'Firebase authentication not configured',
      };

      expect(apiErrorMessageKey(response), 'error_unknown');
    });
  });
}
