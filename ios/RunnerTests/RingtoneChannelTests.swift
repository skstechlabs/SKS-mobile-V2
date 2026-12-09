import Flutter
import UserNotifications
import XCTest

@testable import Runner

/// Minimal test double for `NotificationAuthorizationProviding`. Lets these
/// tests deterministically drive `RingtoneChannel`'s permission-state
/// branching (`.notDetermined`/`.authorized`/`.denied`) without touching the
/// simulator's real notification authorization state.
private final class StubNotificationAuthorizationProvider: NotificationAuthorizationProviding {
    var authorizationStatus: UNAuthorizationStatus
    var requestAuthorizationResult: Bool
    private(set) var requestAuthorizationCallCount = 0

    init(authorizationStatus: UNAuthorizationStatus, requestAuthorizationResult: Bool = true) {
        self.authorizationStatus = authorizationStatus
        self.requestAuthorizationResult = requestAuthorizationResult
    }

    func getAuthorizationStatus(completion: @escaping (UNAuthorizationStatus) -> Void) {
        completion(authorizationStatus)
    }

    func requestAuthorization(
        options: UNAuthorizationOptions,
        completion: @escaping (Bool) -> Void
    ) {
        requestAuthorizationCallCount += 1
        completion(requestAuthorizationResult)
    }
}

/// Unit tests for `RingtoneChannel`, driven through its `handle(call:result:)`
/// entry point — the same dispatch function `register(with:)` wires up to a
/// real `FlutterMethodChannel` — so these tests exercise the actual
/// method-routing/response logic without needing a `FlutterBinaryMessenger`
/// test double.
///
/// See `.kiro/specs/ios-ringtone-wallpaper-fixes/tasks.md` task 3.2 and
/// `design.md` Properties 2/3 (Requirements 2.1, 2.2, 2.3).
final class RingtoneChannelTests: XCTestCase {

    override func tearDown() {
        RingtoneChannel.notificationAuthorizationProvider = SystemNotificationAuthorizationProvider()
        UserDefaults.standard.removeObject(forKey: RingtoneChannel.notificationSoundEnabledKey)
        super.tearDown()
    }

    private func invoke(_ methodName: String, arguments: Any? = nil) -> Any? {
        let expectation = expectation(description: "\(methodName) result")
        var received: Any?
        RingtoneChannel.handle(
            call: FlutterMethodCall(methodName: methodName, arguments: arguments),
            result: { value in
                received = value
                expectation.fulfill()
            }
        )
        wait(for: [expectation], timeout: 5)
        return received
    }

    // MARK: - setAppNotification: permission-state branching

    func testSetAppNotification_whenAlreadyAuthorized_succeeds() {
        RingtoneChannel.notificationAuthorizationProvider =
            StubNotificationAuthorizationProvider(authorizationStatus: .authorized)

        let result = invoke("setAppNotification", arguments: ["path": "/tmp/x", "title": "Sivoham"])

        XCTAssertEqual(result as? Bool, true)
    }

    func testSetAppNotification_whenDenied_returnsNotificationPermissionDeniedError() {
        RingtoneChannel.notificationAuthorizationProvider =
            StubNotificationAuthorizationProvider(authorizationStatus: .denied)

        let result = invoke("setAppNotification")

        guard let error = result as? FlutterError else {
            return XCTFail("Expected FlutterError, got \(String(describing: result))")
        }
        XCTAssertEqual(error.code, "NOTIFICATION_PERMISSION_DENIED")
    }

    func testSetAppNotification_whenNotDeterminedAndUserGrants_succeeds() {
        let stub = StubNotificationAuthorizationProvider(
            authorizationStatus: .notDetermined,
            requestAuthorizationResult: true
        )
        RingtoneChannel.notificationAuthorizationProvider = stub

        let result = invoke("setAppNotification")

        XCTAssertEqual(stub.requestAuthorizationCallCount, 1)
        XCTAssertEqual(result as? Bool, true)
    }

    func testSetAppNotification_whenNotDeterminedAndUserDenies_returnsNotificationPermissionDeniedError() {
        let stub = StubNotificationAuthorizationProvider(
            authorizationStatus: .notDetermined,
            requestAuthorizationResult: false
        )
        RingtoneChannel.notificationAuthorizationProvider = stub

        let result = invoke("setAppNotification")

        XCTAssertEqual(stub.requestAuthorizationCallCount, 1)
        guard let error = result as? FlutterError else {
            return XCTFail("Expected FlutterError, got \(String(describing: result))")
        }
        XCTAssertEqual(error.code, "NOTIFICATION_PERMISSION_DENIED")
    }

    // MARK: - checkAppNotification: flag set but authorization revoked

    func testCheckAppNotification_whenFlagSetButAuthorizationRevoked_returnsFalse() {
        UserDefaults.standard.set(true, forKey: RingtoneChannel.notificationSoundEnabledKey)
        RingtoneChannel.notificationAuthorizationProvider =
            StubNotificationAuthorizationProvider(authorizationStatus: .denied)

        let result = invoke("checkAppNotification")

        XCTAssertEqual(result as? Bool, false)
    }

    // MARK: - setRingtone

    func testSetRingtone_alwaysReturnsNotSupportedError() {
        let result = invoke("setRingtone")

        guard let error = result as? FlutterError else {
            return XCTFail("Expected FlutterError, got \(String(describing: result))")
        }
        XCTAssertEqual(error.code, "NOT_SUPPORTED")
    }
}
