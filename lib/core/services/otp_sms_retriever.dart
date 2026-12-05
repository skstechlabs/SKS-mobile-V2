// OtpSmsRetriever — Android SMS autofill for the login OTP step (direct
// feature request, outside the UI Modernization initiative).
//
// Implements `pinput`'s `SmsRetriever` interface (see
// `lib/core/widgets/form/app_otp_field.dart`'s `smsRetriever` parameter)
// backed by the `smart_auth` package's SMS User Consent API.
//
// Why User Consent, not the SMS Retriever API: the SMS Retriever API
// requires the message to end with an 11-character app-signature hash
// (`SmartAuth.getAppSignature()`), which the backend's current OTP message
// does not include ("Sivoham! Your OTP for SKS App Login is 1234. This
// OTP is Valid for 10 minutes. Do not share with anyone"). The User
// Consent API has no such requirement — it shows the user a one-time
// system dialog ("Allow [app] to read this message?") and, once granted,
// extracts the code itself via `smart_auth`'s own regex matcher. No extra
// Android permission (e.g. READ_SMS) is declared or needed; Google Play
// services mediates the whole flow.
//
// `smart_auth`'s default code matcher is `\d{4,8}` — it already matches
// the 4-digit code in the message above correctly (the only other number
// in that template, "10" in "10 minutes", is 2 digits and never matches),
// so no custom `matcher` override is needed here.
//
// Android only — `SmartAuth.getSmsWithUserConsentApi()` has no iOS
// implementation (there is no OS-level API for any app to read SMS
// content on iOS). iOS gets its own, unrelated one-time-code autofill
// (the QuickType-bar suggestion above the keyboard) for free from
// `Pinput`'s own default `autofillHints: [AutofillHints.oneTimeCode]`,
// completely independent of this class — see `AppOtpField`'s doc comment
// on its `smsRetriever` parameter.
library;

import 'dart:io';

import 'package:pinput/pinput.dart';
import 'package:smart_auth/smart_auth.dart';

/// `pinput`'s `SmsRetriever` implementation backed by `smart_auth`'s SMS
/// User Consent API. Construct one per OTP-entry attempt (e.g. right after
/// the OTP is sent) and pass it to `AppOtpField(smsRetriever: ...)`;
/// `Pinput` calls [getSmsCode] once and [dispose] when the field is torn
/// down or a code is found.
class OtpSmsRetriever implements SmsRetriever {
  final SmartAuth _smartAuth = SmartAuth.instance;

  @override
  bool get listenForMultipleSms => false;

  @override
  Future<String?> getSmsCode() async {
    // Android only (see file-level doc comment) — avoid starting a
    // Play-services call on iOS, where it would just fail/return nothing.
    if (!Platform.isAndroid) return null;
    try {
      final result = await _smartAuth.getSmsWithUserConsentApi();
      if (!result.hasData) return null;
      // `code` is nullable even on success — the SMS arrived and consent
      // was granted, but the default `\d{4,8}` matcher found nothing in
      // its text. Treat that the same as "no code": fall back to manual
      // entry, don't throw.
      return result.requireData.code;
    } catch (_) {
      // Never let a Play-services/User-Consent failure (e.g. no Google
      // Play services on the device, user denied consent) surface as an
      // error to the OTP field — manual entry remains fully available
      // either way.
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await _smartAuth.removeUserConsentApiListener();
    } catch (_) {}
  }
}
