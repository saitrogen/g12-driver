import Security
import XCTest
@testable import G12Driver

/// Rules: docs/updates.md.
final class UpdaterTests: XCTestCase {
    func testNewer() {
        for (a, b) in [("2.10", "2.9"), ("3.0", "2.9.9"), ("2.5.1", "2.5")] { XCTAssert(Updater.isNewer(a, than: b)); XCTAssertFalse(Updater.isNewer(b, than: a)) }
        for (a, b) in [("2.5", "2.5"), ("2.5.0", "2.5"), ("abc", "2.5"), ("2.6-beta", "2.5"), ("", "2.5"), ("2.6", "dev")] { XCTAssertFalse(Updater.isNewer(a, than: b), a) }
    }
    func testReleaseWithoutZip() throws {
        let r = try JSONDecoder().decode(Updater.Release.self, from: Data(#"{"tag_name":"v2.6","body":null,"assets":[{"name":"a.txt","browser_download_url":"https://x/a.txt"},{"name":"b.zip","browser_download_url":"http://x/b.zip"}]}"#.utf8))
        XCTAssertEqual(r.version, "2.6"); XCTAssertNil(r.zip)
    }

    /// A small signed app, checked against its own signature.
    func testOnlyTheSameUnchangedAppPasses() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); defer { try? FileManager.default.removeItem(at: dir) }
        func app(_ name: String, _ text: String) throws -> URL {
            let a = dir.appending(path: name + ".app"), c = a.appending(path: "Contents")
            try FileManager.default.createDirectory(at: c.appending(path: "MacOS"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: c.appending(path: "Resources"), withIntermediateDirectories: true)
            try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: c.appending(path: "MacOS/x").path)
            try Data(text.utf8).write(to: c.appending(path: "Resources/r.txt"))
            (["CFBundleIdentifier": "test.x", "CFBundleExecutable": "x", "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "2.6"] as NSDictionary).write(to: c.appending(path: "Info.plist"), atomically: true)
            let p = Process(); p.executableURL = URL(filePath: "/usr/bin/codesign"); p.arguments = ["--force", "--sign", "-", a.path]
            p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit(); XCTAssertEqual(p.terminationStatus, 0)
            return a
        }
        let good = try app("good", "one"), other = try app("other", "two")
        var code: SecStaticCode?, rule: SecRequirement?
        XCTAssertEqual(SecStaticCodeCreateWithPath(good as CFURL, [], &code), errSecSuccess)
        XCTAssertEqual(SecCodeCopyDesignatedRequirement(try XCTUnwrap(code), [], &rule), errSecSuccess)
        let r = try XCTUnwrap(rule)
        func check(_ a: URL, _ v: String = "2.6") throws { var c: SecStaticCode?; try Updater.verify(a, version: v, rule: r, code: &c) }
        XCTAssertNoThrow(try check(good))
        XCTAssertThrowsError(try check(good, "2.7"), "wrong version")
        XCTAssertThrowsError(try check(other), "another maker")
        try Data("changed".utf8).write(to: good.appending(path: "Contents/Resources/r.txt"))
        XCTAssertThrowsError(try check(good), "changed after signing")
        XCTAssertThrowsError(try check(dir), "no app")
    }
}
