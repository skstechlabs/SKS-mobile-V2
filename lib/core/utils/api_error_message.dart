import 'package:flutter/material.dart';

import '../services/localization_service.dart';

/// Maps an ApiService response map to a translation key for display.
///
/// ApiService._handleError returns the backend's raw `message` (for example
/// 'Invalid token format'), which must never reach the UI. These helpers look
/// at `error_code` only — `response['message']` is deliberately ignored.
String apiErrorMessageKey(Map<String, dynamic> response) {
  final errorCode = response['error_code'];
  switch (errorCode) {
    case 'NO_TOKEN':
    case 'INVALID_TOKEN':
    case 'TOKEN_INVALID':
    case 'SERVICE_UNAVAILABLE':
      return 'session_expired_login_again';
    case 'NETWORK_ERROR':
    case 'DNS_RESOLUTION_FAILED':
    case 'CONNECTION_TIMEOUT':
    case 'SEND_TIMEOUT':
    case 'RECEIVE_TIMEOUT':
      return 'network_error_check_connection';
    case 'SERVER_ERROR':
    case 'SSL_ERROR':
      return 'error_server';
    default:
      return 'error_unknown';
  }
}

/// Localized, user-safe message for an ApiService response map.
String apiErrorMessage(BuildContext context, Map<String, dynamic> response) =>
    context.tr(apiErrorMessageKey(response));
