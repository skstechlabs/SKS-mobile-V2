import 'icon_mapping.dart';
import 'icon_registry.dart';

/// Approved Icon_Mapping_Report entries wired into [IconRegistry.instance]
/// at app startup via [initializeAppIconRegistry] (task 13.1).
///
/// Source: `docs/modernization/phase-2-icons/icon-mapping-report.json`,
/// approved by the Approver and recorded in
/// `docs/modernization/approvals.json` (phase-2-icons /
/// icon-mapping-report.md). Each entry's `lucideName`/`phosphorName` below
/// is copied verbatim from that report's `library`/`iconName` fields for the
/// matching `assignedId`.
///
/// Only the 7 bottom-navigation and app-bar entries migrated by task 13.1
/// are listed here today:
/// - `nav.home`, `nav.classes`, `nav.songs`, `nav.events`, `nav.meditation`
///   (bottom navigation, `main_scaffold.dart`)
/// - `action.notification-bell`, `action.profile` (app-bar actions,
///   `main_scaffold.dart`)
///
/// The remaining approved, non-`Protected_Asset`, non-manual-review entries
/// (e.g. `home.chakras`, `settings.phone-ringtone`) are wired in below by
/// task 13.3 ("Migrate remaining approved call sites"), extending this same
/// map rather than introducing a second one. Those entries migrate call
/// sites in `home_page.dart` and `ringtone_settings_page.dart`; two of that
/// task's call sites (`events-icon.png`, `notification-icon.png`) reuse the
/// `nav.events`/`action.notification-bell` entries already registered above
/// instead of duplicating them. `home.guruji-meditation` is registered for
/// completeness even though it has no active render call site today (see
/// the approved Icon_Mapping_Report's research note — it is referenced only
/// from `asset_cache_service.dart`'s preload list).
const Map<AppIconId, IconMapping> appIconRegistryEntries =
    <AppIconId, IconMapping>{
  'nav.home': IconMapping(
    id: 'nav.home',
    defaultSemanticLabel: 'Home',
    lucideName: 'house',
  ),
  'nav.classes': IconMapping(
    id: 'nav.classes',
    defaultSemanticLabel: 'Classes',
    lucideName: 'graduation-cap',
  ),
  'nav.songs': IconMapping(
    id: 'nav.songs',
    defaultSemanticLabel: 'Songs',
    lucideName: 'disc-3',
  ),
  'nav.events': IconMapping(
    id: 'nav.events',
    defaultSemanticLabel: 'Events',
    lucideName: 'calendar-days',
  ),
  'nav.meditation': IconMapping(
    id: 'nav.meditation',
    defaultSemanticLabel: 'Meditation',
    // No lucide_icons_flutter equivalent exists for this concept (see the
    // approved report's rationale), so per the fixed fallback order this
    // falls through to phosphor_flutter.
    phosphorName: 'flower-lotus',
    sizeException: IconSizeException(
      48.0,
      reason: 'Centered glyph inside the bottom-nav circular medallion '
          'badge — the badge itself is sized responsively from '
          'medIconSize (70.2-93.6lp across the 90-120lp medIconSize '
          'range), and a fixed 48lp glyph leaves a visible margin at '
          'every width in that range, unlike the default 20-24lp clamp '
          'which would leave the glyph looking lost inside the badge.',
    ),
  ),
  'action.notification-bell': IconMapping(
    id: 'action.notification-bell',
    defaultSemanticLabel: 'Notifications',
    lucideName: 'bell',
  ),
  'action.profile': IconMapping(
    id: 'action.profile',
    defaultSemanticLabel: 'Profile',
    lucideName: 'circle-user',
  ),

  // ── Task 13.3: home_page.dart / ringtone_settings_page.dart ────────────
  'home.chakras': IconMapping(
    id: 'home.chakras',
    defaultSemanticLabel: 'Chakras',
    lucideName: 'flower-2',
  ),
  'home.guruji': IconMapping(
    id: 'home.guruji',
    defaultSemanticLabel: 'About Guruji',
    lucideName: 'user-round',
  ),
  'home.guruji-meditation': IconMapping(
    id: 'home.guruji-meditation',
    defaultSemanticLabel: 'Guruji Meditation',
    lucideName: 'sparkles',
  ),
  'home.kalpatharu': IconMapping(
    id: 'home.kalpatharu',
    defaultSemanticLabel: 'Kalpataru',
    lucideName: 'tree-deciduous',
  ),
  'home.kundalini': IconMapping(
    id: 'home.kundalini',
    defaultSemanticLabel: 'Kundalini Science',
    lucideName: 'flame',
  ),
  'home.our-mission': IconMapping(
    id: 'home.our-mission',
    defaultSemanticLabel: 'Our Mission',
    lucideName: 'target',
  ),
  'home.our-values': IconMapping(
    id: 'home.our-values',
    defaultSemanticLabel: 'Our Values',
    lucideName: 'heart-handshake',
  ),
  'home.our-vision': IconMapping(
    id: 'home.our-vision',
    defaultSemanticLabel: 'Our Vision',
    lucideName: 'eye',
  ),
  'home.ringtone': IconMapping(
    id: 'home.ringtone',
    defaultSemanticLabel: 'Sivoham Ringtone',
    lucideName: 'music',
  ),
  'home.wallpaper': IconMapping(
    id: 'home.wallpaper',
    defaultSemanticLabel: 'Wisdom Wallpaper',
    lucideName: 'wallpaper',
  ),
  'home.reminders': IconMapping(
    id: 'home.reminders',
    defaultSemanticLabel: 'Daily Reminders',
    lucideName: 'alarm-clock',
  ),
  'settings.phone-ringtone': IconMapping(
    id: 'settings.phone-ringtone',
    defaultSemanticLabel: 'Phone Ringtone',
    lucideName: 'phone',
  ),
};

/// Wires [appIconRegistryEntries] into [IconRegistry.instance]. Called once
/// during app startup (see `main.dart`'s `main()`), before any screen using
/// `AppIcon`/`AppIconButton` is built, so every migrated call site resolves
/// to a real [IconMapping] instead of falling back to the unmatched-id
/// placeholder.
///
/// Idempotent and side-effect-free beyond the assignment itself: safe to
/// call more than once (e.g. from a test harness that wants production
/// registry entries), since it simply replaces
/// [IconRegistry.instance] with a fresh registry built from the same
/// constant map each time.
void initializeAppIconRegistry() {
  IconRegistry.instance = IconRegistry.withEntries(appIconRegistryEntries);
}
