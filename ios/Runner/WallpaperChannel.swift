import Flutter
import Photos
import UIKit

/// Abstraction over `PHPhotoLibrary`'s add-only authorization status/request
/// query.
///
/// This exists solely as a Swift-internal testing seam: `WallpaperChannel`'s
/// permission-state branching (`.notDetermined`/`.authorized`/`.limited`/
/// `.denied`/`.restricted`) cannot otherwise be exercised by unit tests,
/// since the real `PHPhotoLibrary.authorizationStatus(for:)` reflects live
/// OS state that a test cannot control. It does not change the
/// `app.sivakundalini.org/wallpaper` Dart-facing channel contract or
/// `WallpaperChannel`'s external behavior — production code always uses
/// `SystemPhotosAuthorizationProvider`, a thin pass-through to the real API.
/// Tests substitute a stub conforming to this protocol via
/// `WallpaperChannel.photosAuthorizationProvider`.
protocol PhotosAuthorizationProviding {
    func getAuthorizationStatus() -> PHAuthorizationStatus
    func requestAuthorization(completion: @escaping (PHAuthorizationStatus) -> Void)
}

/// Default, production `PhotosAuthorizationProviding` implementation — a
/// thin pass-through to `PHPhotoLibrary`'s add-only (write-only) API, the
/// least-privilege equivalent of full library read access.
struct SystemPhotosAuthorizationProvider: PhotosAuthorizationProviding {
    func getAuthorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .addOnly)
    }

    func requestAuthorization(completion: @escaping (PHAuthorizationStatus) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly, handler: completion)
    }
}

/// Abstraction over actually writing an image file into the Photos library.
///
/// Exists for the same testing-seam reason as `PhotosAuthorizationProviding`
/// above: a unit test must be able to verify `WallpaperChannel`'s
/// success/failure branching without performing a real Photos library
/// mutation. Production code always uses `SystemPhotoLibrarySaver`.
protocol PhotoLibrarySaving {
    func save(fileURL: URL, completion: @escaping (Bool, Error?) -> Void)
}

/// Default, production `PhotoLibrarySaving` implementation — saves the file
/// at `fileURL` as a new Photos asset via `PHAssetChangeRequest`.
struct SystemPhotoLibrarySaver: PhotoLibrarySaving {
    func save(fileURL: URL, completion: @escaping (Bool, Error?) -> Void) {
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: fileURL)
        }, completionHandler: completion)
    }
}

/// Native iOS handler for the `app.sivakundalini.org/wallpaper` method channel.
///
/// Android's `MainActivity.kt` (`setupWallpaperChannel`) sets the wallpaper
/// directly via `WallpaperManager`, an API iOS does not expose to
/// third-party apps. This iOS counterpart implements `setWallpaper` as
/// "save the image to Photos" instead — the closest capability iOS actually
/// has — and returns explicit, honest errors/defaults for everything else,
/// so the channel never throws `MissingPluginException` for any method the
/// Dart side still calls on iOS.
///
/// See `.kiro/specs/ios-ringtone-wallpaper-fixes/design.md` for the full
/// rationale (Property 5, Requirement 2.5).
final class WallpaperChannel: NSObject {

    /// Must match the Dart-side channel name used by
    /// `wallpaper_service.dart`/`wallpaper_settings_page.dart` and the
    /// Android implementation in `MainActivity.kt`.
    private static let channelName = "app.sivakundalini.org/wallpaper"

    /// Swappable Photos-authorization seam — see
    /// `PhotosAuthorizationProviding`. Always
    /// `SystemPhotosAuthorizationProvider` in production; unit tests
    /// substitute a stub and MUST restore this to the default afterwards.
    static var photosAuthorizationProvider: PhotosAuthorizationProviding =
        SystemPhotosAuthorizationProvider()

    /// Swappable Photos-save seam — see `PhotoLibrarySaving`. Always
    /// `SystemPhotoLibrarySaver` in production; unit tests substitute a stub
    /// and MUST restore this to the default afterwards.
    static var photoLibrarySaver: PhotoLibrarySaving = SystemPhotoLibrarySaver()

    /// Registers the method channel on the given binary messenger. Called
    /// from `AppDelegate.swift` alongside `RingtoneChannel.register(with:)`.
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
        case "setWallpaper":
            let args = call.arguments as? [String: Any]
            let path = args?["path"] as? String
            // "target" ("lock"/"home"/"both") is accepted but not used
            // natively — Photos has no API to pre-target a saved image to a
            // screen. Dart uses it only to tailor the post-save instructions
            // shown to the user (Property 6 in design.md).
            setWallpaper(path: path, result: result)

        case "openSettings":
            openSettings(result: result)

        case "scheduleWallpaperAlarm", "cancelWallpaperAlarm":
            // iOS has no background wallpaper-rotation capability (no
            // AlarmManager/BroadcastReceiver equivalent reachable from this
            // app's current entitlements); out of scope per design.md.
            // Returning `false` instead of leaving these unimplemented
            // avoids a MissingPluginException if they are ever reached from
            // iOS in the future.
            result(false)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - setWallpaper

    private static func setWallpaper(path: String?, result: @escaping FlutterResult) {
        guard let path = path else {
            result(FlutterError(code: "INVALID_ARGUMENT", message: "path required", details: nil))
            return
        }

        let fileURL = URL(fileURLWithPath: path)
        let status = photosAuthorizationProvider.getAuthorizationStatus()

        switch status {
        case .notDetermined:
            photosAuthorizationProvider.requestAuthorization { newStatus in
                DispatchQueue.main.async {
                    handleAuthorizationResult(newStatus, fileURL: fileURL, result: result)
                }
            }

        default:
            handleAuthorizationResult(status, fileURL: fileURL, result: result)
        }
    }

    /// Branches on a (possibly just-resolved) `PHAuthorizationStatus` into
    /// either a save attempt or an honest permission-denied error.
    private static func handleAuthorizationResult(
        _ status: PHAuthorizationStatus,
        fileURL: URL,
        result: @escaping FlutterResult
    ) {
        switch status {
        case .authorized, .limited:
            saveImage(fileURL: fileURL, result: result)

        case .denied, .restricted, .notDetermined:
            result(
                FlutterError(
                    code: "PHOTOS_PERMISSION_DENIED",
                    message: "Photos permission was denied",
                    details: nil
                )
            )

        @unknown default:
            result(
                FlutterError(
                    code: "PHOTOS_PERMISSION_DENIED",
                    message: "Photos permission was denied",
                    details: nil
                )
            )
        }
    }

    /// Saves the file at `fileURL` as a new Photos asset and reports
    /// `true`/`false` back to Dart per the completion handler's `success`.
    private static func saveImage(fileURL: URL, result: @escaping FlutterResult) {
        photoLibrarySaver.save(fileURL: fileURL) { success, _ in
            DispatchQueue.main.async {
                result(success)
            }
        }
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
