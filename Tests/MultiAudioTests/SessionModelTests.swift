import XCTest
@testable import MultiAudio

/// Unit tests for the session model and multi-output UID convention.
final class SessionModelTests: XCTestCase {
    func testSessionRequiresTwoDevices() {
        let invalid = AudioSession(name: "Solo", deviceUIDs: ["a"])
        let valid = AudioSession(name: "Duo", deviceUIDs: ["a", "b"])
        XCTAssertFalse(invalid.isValid)
        XCTAssertTrue(valid.isValid)
    }

    func testMasterDefaultsToFirstDevice() {
        let session = AudioSession(name: "Test", deviceUIDs: ["uid-1", "uid-2"])
        XCTAssertEqual(session.masterDeviceUID, "uid-1")
    }

    func testExplicitMasterIsKept() {
        let session = AudioSession(name: "Test", deviceUIDs: ["uid-1", "uid-2"], masterDeviceUID: "uid-2")
        XCTAssertEqual(session.masterDeviceUID, "uid-2")
    }

    func testUIDPrefixConvention() {
        let prefix = MultiOutputDeviceService.uidPrefix
        let uid = prefix + UUID().uuidString.lowercased()
        XCTAssertEqual(prefix, "com.multiaudio.multioutput.")
        XCTAssertTrue(uid.hasPrefix(prefix))
        XCTAssertFalse("AppleUSBAudioEngine:…".hasPrefix(prefix))
    }

    func testSessionCodableRoundTrip() throws {
        let session = AudioSession(
            name: "Roundtrip",
            deviceUIDs: ["a", "b"],
            masterDeviceUID: "b",
            isFavorite: true,
            autoReconnect: false,
            enableDriftCorrection: false
        )
        let data = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(AudioSession.self, from: data)
        XCTAssertEqual(decoded.id, session.id)
        XCTAssertEqual(decoded.name, session.name)
        XCTAssertEqual(decoded.deviceUIDs, session.deviceUIDs)
        XCTAssertEqual(decoded.masterDeviceUID, "b")
        XCTAssertEqual(decoded.isValid, true)
    }
}
