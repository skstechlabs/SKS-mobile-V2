import '../services/localization_service.dart';

/// Picks the Telugu or English version of an event field from the
/// `/api/events` response, based on the app's current language.
///
/// The backend sends both languages (`title` + `titleTe`, etc.), so switching
/// language never needs a refetch. When the Telugu value is missing or empty,
/// the English value is used.
String? localizedEventField(Map<String, dynamic> event, String field) {
  final english = event[field] as String?;
  if (LocalizationService().currentLocale.languageCode != 'te') return english;
  final telugu = (event['${field}Te'] as String?)?.trim();
  return (telugu != null && telugu.isNotEmpty) ? telugu : english;
}
