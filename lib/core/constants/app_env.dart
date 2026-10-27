// All values are injected at build time via --dart-define flags.
// No package dependency needed — uses native Dart String.fromEnvironment.
//
// Run commands:
//   Dev:  flutter run --dart-define-from-file=.env.json
//   Prod: flutter run --dart-define-from-file=.env.prod.json
//
// Or pass individually:
//   flutter run \
//     --dart-define=MSG91_WIDGET_ID=xxx \
//     --dart-define=MSG91_AUTH_TOKEN=xxx \
//     --dart-define=API_BASE_URL=http://localhost:3009

class AppEnv {
  AppEnv._();

  static const String msg91WidgetId  = String.fromEnvironment('MSG91_WIDGET_ID');
  static const String msg91AuthToken = String.fromEnvironment('MSG91_AUTH_TOKEN');
  static const String apiBaseUrl     = String.fromEnvironment('API_BASE_URL');
  static const String googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static const String oneSignalAppId = String.fromEnvironment('ONESIGNAL_APP_ID');

  // CometChat — see COMETCHAT_SETUP.md at the repo root for how to obtain
  // these from the CometChat dashboard and pass them via --dart-define.
  static const String cometChatAppId   = String.fromEnvironment('COMETCHAT_APP_ID');
  static const String cometChatRegion  = String.fromEnvironment('COMETCHAT_REGION');
  static const String cometChatAuthKey = String.fromEnvironment('COMETCHAT_AUTH_KEY');
}
