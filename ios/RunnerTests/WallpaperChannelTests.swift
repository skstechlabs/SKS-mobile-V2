import Flutter
import Photos
import XCTest

@testable import Runner

/// Minimal test double for `PhotosAuthorizationProviding`. Lets these tests
/// deterministically drive `WallpaperChannel`'s permission-state branching
/// (`.notDetermined`/`.authorized`/`.limited`/`.denied`/`.restricted`)
/// without touching the simulator's real Photos authorization state.
private final class StubPhotosAuthorizationProvider: PhotosAuthorizationProviding {
    var authorizationStatus: PHAuthorizationStatus
    var requestAuthorizationResult: PHAuthorizationStatus
    private(set) var requestAuthorizationCallCount = 0

    init(
        authorizationStatus: PHAuthorizationStatus,
        requestAuthorizationResult: PHAuthorizationStatus = .authorized
    ) {
        self.authorizationStatus = authorizationStatus
        self.requestAuthorizationResult = requestAuthorizationResult
    }

    func getAuthorizationStatus() -> PHAuthorizationStatus {
        authorizationStatus
    }

    func requestAuthorization(completion: @escaping (PHAuthorizationStatus) -> Void) {
        requestAuthorizationCallCount += 1
        completion(requestAuthorizationResult)
    }
}

/// Minimal test double for `PhotoLibrarySaving`. Lets these tests verify
/// `WallpaperChannel`'s success/failure branching without performing a real
/// Photos library mutation, and records the `fileURL` it was invoked with so
/// tests can confirm `target` has no effect on the native save call.
private final class StubPhotoLibrarySaver: PhotoLibrarySaving {
    var success: Bool
    var error: Error?
    private(set) var saveCallCount = 0
    private(set) var lastFileURL: URL?

    init(success: Bool = true, error: Error? = nil) {
        self.success = success
        self.error = error
    }

    func save(fileURL: URL, completion: @escaping (Bool, Error?) -> Void) {
        saveCallCount += 1
        lastFileURL = fileURL
        completion(success, error)
    }
}

/// Unit tests for `WallpaperChannel`, driven through its `handle(call:result:)`
/// entry point — the same dispatch function `register(with:)` wires up to a
/// real `FlutterMethodChannel` — so these tests exercise the actual
/// method-routing/response logic without needing a `FlutterBinaryMessenger`
/// test double.
///
/// See `.kiro/specs/ios-ringtone-wallpaper-fixes/tasks.md` task 4.2 and
/// `design.md` Property 5/6 (Requirements 2.5, 2.6).
final class WallpaperChannelTests: XCTestCase {

    override func tearDown() {
        WallpaperChannel.photosAuthorizationProvider = SystemPhotosAuthorizationProvider()
        WallpaperChannel.photoLibrarySaver = SystemPhotoLibrarySaver()
        super.tearDown()
    }

    private func invoke(_ methodName: String, arguments: Any? = nil) -> Any? {
        let expectation = expectation(description: "\(methodName) result")
        var received: Any?
        WallpaperChannel.handle(
            call: FlutterMethodCall(methodName: methodName, arguments: arguments),
            result: { value in
                received = value
                expectation.fulfill()
            }
        )
        wait(for: [expectation], timeout: 5)
        return received
    }

    // MARK: - setWallpaper: permission-state branching

    func testSetWallpaper_whenAlreadyAuthorized_succeeds() {
        WallpaperChannel.photosAuthorizationProvider =
            StubPhotosAuthorizationProvider(authorizationStatus: .authorized)
        WallpaperChannel.photoLibrarySaver = StubPhotoLibrarySaver(success: true)

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "home"])

        XCTAssertEqual(result as? Bool, true)
    }

    func testSetWallpaper_whenLimited_succeeds() {
        WallpaperChannel.photosAuthorizationProvider =
            StubPhotosAuthorizationProvider(authorizationStatus: .limited)
        WallpaperChannel.photoLibrarySaver = StubPhotoLibrarySaver(success: true)

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "home"])

        XCTAssertEqual(result as? Bool, true)
    }

    func testSetWallpaper_whenDenied_returnsPhotosPermissionDeniedError() {
        WallpaperChannel.photosAuthorizationProvider =
            StubPhotosAuthorizationProvider(authorizationStatus: .denied)

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "home"])

        guard let error = result as? FlutterError else {
            return XCTFail("Expected FlutterError, got \(String(describing: result))")
        }
        XCTAssertEqual(error.code, "PHOTOS_PERMISSION_DENIED")
    }

    func testSetWallpaper_whenRestricted_returnsPhotosPermissionDeniedError() {
        WallpaperChannel.photosAuthorizationProvider =
            StubPhotosAuthorizationProvider(authorizationStatus: .restricted)

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "home"])

        guard let error = result as? FlutterError else {
            return XCTFail("Expected FlutterError, got \(String(describing: result))")
        }
        XCTAssertEqual(error.code, "PHOTOS_PERMISSION_DENIED")
    }

    func testSetWallpaper_whenNotDeterminedAndUserGrants_succeeds() {
        let stub = StubPhotosAuthorizationProvider(
            authorizationStatus: .notDetermined,
            requestAuthorizationResult: .authorized
        )
        WallpaperChannel.photosAuthorizationProvider = stub
        WallpaperChannel.photoLibrarySaver = StubPhotoLibrarySaver(success: true)

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "home"])

        XCTAssertEqual(stub.requestAuthorizationCallCount, 1)
        XCTAssertEqual(result as? Bool, true)
    }

    func testSetWallpaper_whenNotDeterminedAndUserDenies_returnsPhotosPermissionDeniedError() {
        let stub = StubPhotosAuthorizationProvider(
            authorizationStatus: .notDetermined,
            requestAuthorizationResult: .denied
        )
        WallpaperChannel.photosAuthorizationProvider = stub

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "home"])

        XCTAssertEqual(stub.requestAuthorizationCallCount, 1)
        guard let error = result as? FlutterError else {
            return XCTFail("Expected FlutterError, got \(String(describing: result))")
        }
        XCTAssertEqual(error.code, "PHOTOS_PERMISSION_DENIED")
    }

    // MARK: - scheduleWallpaperAlarm / cancelWallpaperAlarm

    func testScheduleWallpaperAlarm_returnsFalse() {
        let result = invoke("scheduleWallpaperAlarm")

        XCTAssertEqual(result as? Bool, false)
    }

    func testCancelWallpaperAlarm_returnsFalse() {
        let result = invoke("cancelWallpaperAlarm")

        XCTAssertEqual(result as? Bool, false)
    }

    // MARK: - target argument accepted without affecting the native save call

    func testSetWallpaper_targetLock_succeedsAndSaverReceivesSamePath() {
        WallpaperChannel.photosAuthorizationProvider =
            StubPhotosAuthorizationProvider(authorizationStatus: .authorized)
        let saver = StubPhotoLibrarySaver(success: true)
        WallpaperChannel.photoLibrarySaver = saver

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "lock"])

        XCTAssertEqual(result as? Bool, true)
        XCTAssertEqual(saver.saveCallCount, 1)
        XCTAssertEqual(saver.lastFileURL, URL(fileURLWithPath: "/tmp/wallpaper.jpg"))
    }

    func testSetWallpaper_targetHome_succeedsAndSaverReceivesSamePath() {
        WallpaperChannel.photosAuthorizationProvider =
            StubPhotosAuthorizationProvider(authorizationStatus: .authorized)
        let saver = StubPhotoLibrarySaver(success: true)
        WallpaperChannel.photoLibrarySaver = saver

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "home"])

        XCTAssertEqual(result as? Bool, true)
        XCTAssertEqual(saver.saveCallCount, 1)
        XCTAssertEqual(saver.lastFileURL, URL(fileURLWithPath: "/tmp/wallpaper.jpg"))
    }

    func testSetWallpaper_targetBoth_succeedsAndSaverReceivesSamePath() {
        WallpaperChannel.photosAuthorizationProvider =
            StubPhotosAuthorizationProvider(authorizationStatus: .authorized)
        let saver = StubPhotoLibrarySaver(success: true)
        WallpaperChannel.photoLibrarySaver = saver

        let result = invoke("setWallpaper", arguments: ["path": "/tmp/wallpaper.jpg", "target": "both"])

        XCTAssertEqual(result as? Bool, true)
        XCTAssertEqual(saver.saveCallCount, 1)
        XCTAssertEqual(saver.lastFileURL, URL(fileURLWithPath: "/tmp/wallpaper.jpg"))
    }
}
