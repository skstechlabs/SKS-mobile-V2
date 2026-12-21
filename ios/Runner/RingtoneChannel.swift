import Flutter
import UIKit
import UserNotifications

/// Abstraction over `UNUserNotificationCenter` authorization queries/requests.
///
/// This exists solely as a Swift-internal testing seam: `RingtoneChannel`'s
/// permission-state branching (`.notDetermined`/`.authorized`/`.denied`)
/// cannot otherwise be exercised by unit tests, since the real
/// `UNUserNotificationCenter.current()` singleton reflects live OS state
/// that a test cannot control. It does not change the `app.sivakundalini.org/
/// ringtone` Dart-facing channel contract or `RingtoneChannel`'s external
/// behavior — production code always uses `SystemNotificationAuthorizationProvider`,
/// a thin pass-through to the real API. Tests substitute a stub conforming
/// to this protocol via `RingtoneChannel.notificationAuthorizationProvider`.
protocol NotificationAuthorizationProviding {
    func getAuthorizationStatus(completion: @escaping (UNAuthorizationStatus) -> Void)
    func requestAuthorization(
        options: UNAuthorizationOptions,
        completion: @escaping (Bool) -> Void
    )
}

/// Default, production `NotificationAuthorizationProviding` implementation —
/// a thin pass-through to `UNUserNotificationCenter.current()`.
struct SystemNotificationAuthorizationProvider: NotificationAuthorizationProviding {
    func getAuthorizationStatus(completion: @escaping (UNAuthorizationStatus) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            completion(settings.authorizationStatus)
        }
    }

    func requestAuthorization(
        options: UNAuthorizationOptions,
        completion: @escaping (Bool) -> Void
    ) {
        UNUserNotificationCenter.current().requestAuthorization(options: options) { granted, _ in
            completion(granted)
        }
    }
}

/// Native iOS handler for the `app.sivakundalini.org/ringtone` method channel.
///
/// Android's `MainActivity.kt` (`setupRingtoneChannel`) fully implements this
/// channel using system APIs iOS does not expose to third-party apps (setting
/// the phone ringtone/alarm sound directly). This iOS counterpart implements
/// only the subset iOS can honestly support — the app's own notification
/// sound — and returns explicit, honest errors/defaults for everything else,
/// so the channel never throws `MissingPluginException` for any method the
/// Dart side still calls on iOS.
///
/// See `.kiro/specs/ios-ringtone-wallpaper-fixes/design.md` for the full
/// rationale (Properties 2 and 3, Requirements 2.2 and 2.3).
final class RingtoneChannel: NSObject {

    /// Must match the Dart-side channel name used by `ringtone_settings_page.dart`
    /// and the Android implementation in `MainActivity.kt`.
    private static let channelName = "app.sivakundalini.org/ringtone"

    /// `UserDefaults` flag persisted once the bundled Sivoham sound has been
    /// installed as the app's notification sound. Read back by
    /// `checkAppNotification` alongside the live OS authorization status so
    /// the flag alone is never treated as sufficient if the user later
    /// revokes notification permission in Settings.
    ///
    /// Internal rather than `private` only so unit tests can set up/tear
    /// down this flag directly; the Dart-facing contract is unaffected.
    static let notificationSoundEnabledKey = "ios_app_notification_sound_enabled"

    /// Swappable notification-authorization seam — see
    /// `NotificationAuthorizationProviding`. Always
    /// `SystemNotificationAuthorizationProvider` in production; unit tests
    /// substitute a stub and MUST restore this to the default afterwards.
    static var notificationAuthorizationProvider: NotificationAuthorizationProviding =
        SystemNotificationAuthorizationProvider()

    /// Bundled sound resource name/extension. iOS custom notification sounds
    /// must be `.caf`/`.aiff`/`.wav`; the bundled asset is already a `.caf`.
    private static let soundResourceName = "sivoham_ringtone"
    private static let soundResourceExtension = "caf"

    /// Registers the method channel on the given binary messenger. Called
    /// from `AppDelegate.swift` alongside `WallpaperChannel.register(with:)`.
    static func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            handle(call: call, result: result)
        }
    }

    /// Internal rather than `private` so unit tests can dispatch a
    /// `FlutterMethodCall` through the exact same entry point `register(with:)`
    /// wires up, without needing a `FlutterBinaryMessenger` test double.
    static func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "setAppNotification":
            let args = call.arguments as? [String: Any]
            let path = args?["path"] as? String
            let title = (args?["title"] as? String) ?? "Sivoham"
            setAppNotification(path: path, title: title, result: result)

        case "checkAppNotification":
            checkAppNotification(result: result)

        case "resetAppNotification":
            resetAppNotification(result: result)

        case "checkRingtone", "checkPermission":
            // iOS has no concept of a system ringtone or a "modify system
            // settings" permission; Dart no longer calls these for the
            // ringtone type on iOS (Property 3), but a `false` default here
            // keeps the channel honest if they ever are.
            result(false)

        case "openSettings":
            openSettings(result: result)

        case "setRingtone":
            // iOS has no public API for a third-party app to set the system
            // phone ringtone. Defensive only — Dart is fixed to never invoke
            // this on iOS (Property 1); if it ever is, fail explicitly
            // rather than silently no-op.
            result(
                FlutterError(
                    code: "NOT_SUPPORTED",
                    message: "iOS has no API to set the system ringtone",
                    details: nil
                )
            )

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - setAppNotification

    private static func setAppNotification(
        path: String?,
        title: String,
        result: @escaping FlutterResult
    ) {
        notificationAuthorizationProvider.getAuthorizationStatus { status in
            switch status {
            case .notDetermined:
                notificationAuthorizationProvider.requestAuthorization(
                    options: [.alert, .sound, .badge]
                ) { granted in
                    DispatchQueue.main.async {
                        if granted {
                            installSoundAndPersist(result: result)
                        } else {
                            result(
                                FlutterError(
                                    code: "NOTIFICATION_PERMISSION_DENIED",
                                    message: "Notification permission was denied",
                                    details: nil
                                )
                            )
                        }
                    }
                }

            case .authorized, .provisional, .ephemeral:
                DispatchQueue.main.async {
                    installSoundAndPersist(result: result)
                }

            case .denied:
                DispatchQueue.main.async {
                    result(
                        FlutterError(
                            code: "NOTIFICATION_PERMISSION_DENIED",
                            message: "Notification permission was denied",
                            details: nil
                        )
                    )
                }

            @unknown default:
                DispatchQueue.main.async {
                    result(
                        FlutterError(
                            code: "NOTIFICATION_PERMISSION_DENIED",
                            message: "Notification permission was denied",
                            details: nil
                        )
                    )
                }
            }
        }
    }

    /// Copies the bundled `.caf` into `<Application Home Directory>/Library/Sounds/`
    /// — the location iOS requires for `UNNotificationSound(named:)` to
    /// resolve a custom sound for local and push notifications — then
    /// persists the enabled flag and reports success.
    ///
    /// Note: the `path` argument Dart passes today is the bundled `.mp3`
    /// asset copied to a temp file (used for Android's MediaStore insert).
    /// This handler intentionally ignores it and uses the already-bundled
    /// `.caf` instead, since iOS custom notification sounds must be
    /// `.caf`/`.aiff`/`.wav`.
    private static func installSoundAndPersist(result: @escaping FlutterResult) {
        guard
            let bundledURL = Bundle.main.url(
                forResource: soundResourceName,
                withExtension: soundResourceExtension
            )
        else {
            result(
                FlutterError(
                    code: "SOUND_RESOURCE_MISSING",
                    message: "\(soundResourceName).\(soundResourceExtension) not found in app bundle",
                    details: nil
                )
            )
            return
        }

        let fileManager = FileManager.default
        guard let libraryURL = fileManager.urls(for: .libraryDirectory, in: .userDomainMask).first else {
            result(
                FlutterError(
                    code: "SOUND_INSTALL_FAILED",
                    message: "Could not resolve Library directory",
                    details: nil
                )
            )
            return
        }

        let soundsDirectory = libraryURL.appendingPathComponent("Sounds", isDirectory: true)
        let destinationURL = soundsDirectory.appendingPathComponent(
            "\(soundResourceName).\(soundResourceExtension)"
        )

        do {
            if !fileManager.fileExists(atPath: soundsDirectory.path) {
                try fileManager.createDirectory(
                    at: soundsDirectory,
                    withIntermediateDirectories: true
                )
            }
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.copyItem(at: bundledURL, to: destinationURL)
        } catch {
            result(
                FlutterError(
                    code: "SOUND_INSTALL_FAILED",
                    message: error.localizedDescription,
                    details: nil
                )
            )
            return
        }

        UserDefaults.standard.set(true, forKey: notificationSoundEnabledKey)
        result(true)
    }

    // MARK: - checkAppNotification

    /// Returns `true` only if the persisted flag is set AND current
    /// notification authorization is still `.authorized` — keeps the badge
    /// honest if the user later revokes permission in Settings.
    private static func checkAppNotification(result: @escaping FlutterResult) {
        let flagSet = UserDefaults.standard.bool(forKey: notificationSoundEnabledKey)
        guard flagSet else {
            result(false)
            return
        }

        notificationAuthorizationProvider.getAuthorizationStatus { status in
            DispatchQueue.main.async {
                result(status == .authorized)
            }
        }
    }

    // MARK: - resetAppNotification

    private static func resetAppNotification(result: @escaping FlutterResult) {
        UserDefaults.standard.removeObject(forKey: notificationSoundEnabledKey)
        result(true)
    }

    // MARK: - openSettings

    private static func openSettings(result: @escaping FlutterResult) {
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
            result(true)
            return
        }
        DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
        result(true)
    }
}
