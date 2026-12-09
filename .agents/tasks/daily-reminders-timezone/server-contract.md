# Reminders server contract — wall clock, not an instant (no backend change made)
Current request (`api_service.dart:808-817`; `POST /api/reminders`, same body on `PUT /api/reminders/{id}`):
`{"title":"Morning","message":"...","reminder_time":"06:00","days_of_week":[1,3,5],"is_active":true}`
Current responses disagree: the create reply echoes `"reminderTime":"17:00"`, but `GET /api/reminders`
returns a UTC instant — `"1970-01-01T00:30:00.000Z"` for 06:00 IST (both observed, 2026-12-09 emulator run).
That instant is the bug: it only names the right wall clock in the zone the row was created in.

Proposed (additive, backward compatible) — keep the wall clock, name the zone it was set in:
`{"title":"Morning","reminder_time":"06:00","iana_timezone":"Asia/Kolkata","days_of_week":[1,3,5],"is_active":true}`
The response must echo `reminder_time` as `"HH:mm"`, never a timestamp. `iana_timezone` is informational
(server-side push); the device always schedules in the zone it is in right now.
Until the backend changes, the client defends itself: `ReminderStorageService._mergedTime` keeps the stored
`HH:mm` whenever the server answers with an instant (a 06:00 Delhi reminder was being rewritten to 10:30
after a flight to Sydney), and scheduling reads storage, never the response. A row this device has never
seen has no local value to keep, so its instant is still read in the current zone — that case needs the
`iana_timezone` field above. `lib/core/services/api_service.dart` is unchanged.
