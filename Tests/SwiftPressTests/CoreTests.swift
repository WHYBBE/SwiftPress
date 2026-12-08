import XCTest
@testable import SwiftPress

final class CoreTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftPressTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testAppBundleValidation() throws {
        let app = temporaryDirectory.appendingPathComponent("Test.app")
        try FileManager.default.createDirectory(
            at: app.appendingPathComponent("Contents"),
            withIntermediateDirectories: true
        )
        XCTAssertFalse(AppBundle.isValid(at: app))

        try Data().write(to: app.appendingPathComponent("Contents/Info.plist"))
        XCTAssertTrue(AppBundle.isValid(at: app))

        let file = temporaryDirectory.appendingPathComponent("Fake.app")
        try Data().write(to: file)
        XCTAssertFalse(AppBundle.isValid(at: file))
    }

    func testDefaultFilenameUsesVersionAndDate() throws {
        let app = temporaryDirectory.appendingPathComponent("Test.app")
        try FileManager.default.createDirectory(
            at: app.appendingPathComponent("Contents"),
            withIntermediateDirectories: true
        )
        let plist = ["CFBundleShortVersionString": "2.3"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))

        let name = AppInfo.defaultDMGFilename(for: app)
        XCTAssertTrue(name.hasPrefix("Test-v2.3-"))
        XCTAssertTrue(name.hasSuffix(".dmg"))
    }

    func testFilenameSeparator() throws {
        let app = try makeApp(
            named: "Separator.app",
            executable: thinMachO(cpuType: 0x0100_000C)
        )

        let space = AppInfo.defaultDMGFilename(
            for: app,
            architectureLabel: "aarch64",
            separator: .space
        )
        XCTAssertTrue(space.hasPrefix("Separator v2.3 aarch64 "))

        let underscore = AppInfo.defaultDMGFilename(
            for: app,
            architectureLabel: "aarch64",
            separator: .underscore
        )
        XCTAssertTrue(underscore.hasPrefix("Separator_v2.3_aarch64_"))

        let hyphen = AppInfo.defaultDMGFilename(
            for: app,
            architectureLabel: "aarch64",
            separator: .hyphen
        )
        XCTAssertTrue(hyphen.hasPrefix("Separator-v2.3-aarch64-"))
    }

    func testFilenameCanOmitVersionAndDate() throws {
        let app = try makeApp(
            named: "Optional.app",
            executable: thinMachO(cpuType: 0x0100_000C)
        )

        let noVersion = AppInfo.defaultDMGFilename(
            for: app,
            architectureLabel: "aarch64",
            separator: .hyphen,
            includesVersion: false,
            includesDate: true
        )
        XCTAssertTrue(noVersion.hasPrefix("Optional-aarch64-"))
        XCTAssertFalse(noVersion.contains("v2.3"))
        XCTAssertTrue(noVersion.hasSuffix(".dmg"))

        let noDate = AppInfo.defaultDMGFilename(
            for: app,
            architectureLabel: "aarch64",
            separator: .hyphen,
            includesVersion: true,
            includesDate: false
        )
        XCTAssertEqual(noDate, "Optional-v2.3-aarch64.dmg")

        let neither = AppInfo.defaultDMGFilename(
            for: app,
            architectureLabel: "aarch64",
            separator: .hyphen,
            includesVersion: false,
            includesDate: false
        )
        XCTAssertEqual(neither, "Optional-aarch64.dmg")

        let nameOnly = AppInfo.defaultDMGFilename(
            for: app,
            architectureLabel: nil,
            separator: .hyphen,
            includesVersion: false,
            includesDate: false
        )
        XCTAssertEqual(nameOnly, "Optional.dmg")
    }

    func testMacAffixOption() throws {
        let app = try makeApp(
            named: "Affix.app",
            executable: thinMachO(cpuType: 0x0100_000C)
        )

        let options: [(MacAffix, String)] = [
            (.mac, "mac"),
            (.macOS, "macOS"),
            (.darwin, "darwin")
        ]
        for (affix, value) in options {
            let name = AppInfo.defaultDMGFilename(
                for: app,
                architectureLabel: "aarch64",
                separator: .hyphen,
                includesVersion: true,
                includesDate: true,
                macAffix: affix
            )
            XCTAssertTrue(name.hasPrefix("Affix-v2.3-\(value)-aarch64-"))
            XCTAssertTrue(name.hasSuffix(".dmg"))
        }

        let none = AppInfo.defaultDMGFilename(for: app, architectureLabel: "aarch64")
        XCTAssertFalse(none.contains("-mac-"))
        XCTAssertFalse(none.contains("-macOS-"))
        XCTAssertFalse(none.contains("-darwin-"))
    }

    func testUniqueOutputNameUsesSeparator() throws {
        let existing = temporaryDirectory.appendingPathComponent("Separator-1.dmg")
        try Data().write(to: existing)

        let hyphen = AppInfo.uniqueOutputURL(
            in: temporaryDirectory,
            filename: "Separator-1.dmg",
            separator: .hyphen
        )
        XCTAssertEqual(hyphen.lastPathComponent, "Separator-1-2.dmg")

        let underscore = AppInfo.uniqueOutputURL(
            in: temporaryDirectory,
            filename: "Separator-1.dmg",
            separator: .underscore
        )
        XCTAssertEqual(underscore.lastPathComponent, "Separator-1_2.dmg")
    }

    func testArchitectureDetection() throws {
        let armApp = try makeApp(
            named: "ARM.app",
            executable: thinMachO(cpuType: 0x0100_000C)
        )
        XCTAssertEqual(ArchitectureDetector.detect(at: armApp), .appleSilicon)

        let intelApp = try makeApp(
            named: "Intel.app",
            executable: thinMachO(cpuType: 0x0100_0007)
        )
        XCTAssertEqual(ArchitectureDetector.detect(at: intelApp), .intel)

        let universalApp = try makeApp(
            named: "Universal.app",
            executable: fatMachO(cpuTypes: [0x0100_0007, 0x0100_000C])
        )
        XCTAssertEqual(ArchitectureDetector.detect(at: universalApp), .universal)
    }

    func testDefaultFilenameIncludesArchitectureLabel() throws {
        let app = try makeApp(
            named: "Decorated.app",
            executable: thinMachO(cpuType: 0x0100_000C)
        )
        let name = AppInfo.defaultDMGFilename(for: app, architectureLabel: "aarch64")
        XCTAssertTrue(name.hasPrefix("Decorated-v2.3-aarch64-"))
        XCTAssertTrue(name.hasSuffix(".dmg"))

        let emptyName = AppInfo.defaultDMGFilename(for: app, architectureLabel: "")
        XCTAssertTrue(emptyName.hasPrefix("Decorated-v2.3-2"))
        XCTAssertFalse(emptyName.contains("--"))
    }

    @MainActor
    func testWatchManagerRecoversInvalidBundleOnRescan() async throws {
        _ = try makeApp(named: "Good.app", executable: thinMachO(cpuType: 0x0100_000C))

        let broken = temporaryDirectory.appendingPathComponent("Broken.app")
        try FileManager.default.createDirectory(
            at: broken.appendingPathComponent("Contents"),
            withIntermediateDirectories: true
        )

        WatchManager.shared.sync(with: [
            WatchPath(path: temporaryDirectory.path, fileExtension: "app", depth: .top)
        ])
        try await Task.sleep(for: .milliseconds(1500))

        guard let brokenItem = WatchManager.shared.discovered.first(where: { $0.name == "Broken" }) else {
            XCTFail("Broken.app was not discovered")
            return
        }
        let brokenID = brokenItem.id
        XCTAssertTrue(WatchManager.shared.pendingValidationPaths.contains(brokenID))

        let plist = [
            "CFBundleExecutable": "Test",
            "CFBundleShortVersionString": "1.0"
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try data.write(to: broken.appendingPathComponent("Contents/Info.plist"))

        WatchManager.shared.refreshItem(brokenID)

        let refreshed = WatchManager.shared.discovered.first { $0.id == brokenID }
        XCTAssertEqual(refreshed?.isApplication, true)
        XCTAssertFalse(WatchManager.shared.pendingValidationPaths.contains(brokenID))
    }

    @MainActor
    func testWatchManagerAutomaticallyRechecksLateBundle() async throws {
        _ = try makeApp(named: "GoodAuto.app", executable: thinMachO(cpuType: 0x0100_000C))

        let late = temporaryDirectory.appendingPathComponent("Late.app")
        try FileManager.default.createDirectory(
            at: late.appendingPathComponent("Contents"),
            withIntermediateDirectories: true
        )

        WatchManager.shared.sync(with: [
            WatchPath(path: temporaryDirectory.path, fileExtension: "app", depth: .top)
        ])
        try await Task.sleep(for: .milliseconds(1200))

        guard let lateItem = WatchManager.shared.discovered.first(where: { $0.name == "Late" }) else {
            XCTFail("Late.app was not discovered")
            return
        }
        let lateID = lateItem.id
        XCTAssertTrue(WatchManager.shared.pendingValidationPaths.contains(lateID))

        let plist = [
            "CFBundleExecutable": "Test",
            "CFBundleShortVersionString": "1.0"
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try data.write(to: late.appendingPathComponent("Contents/Info.plist"))

        try await Task.sleep(for: .milliseconds(3000))

        let refreshed = WatchManager.shared.discovered.first { $0.id == lateID }
        XCTAssertEqual(refreshed?.isApplication, true)
        XCTAssertFalse(WatchManager.shared.pendingValidationPaths.contains(lateID))
    }

    func testLayoutPatchesWindowAndIcon() throws {
        try DMGLayout.writeDSStore(to: temporaryDirectory, windowSize: (640, 400), iconSize: 128)
        let data = try Data(contentsOf: temporaryDirectory.appendingPathComponent(".DS_Store"))

        XCTAssertEqual(Array(data.prefix(4)), [0, 0, 0, 1])
        XCTAssertNotNil(data.range(of: Data("{ 640,  400}}".utf8)))
        XCTAssertEqual(count(of: 128.0, in: data), 1)
        XCTAssertEqual(count(of: 76.0, in: data), 0)
    }

    func testLayoutUnsetWindowKeepsIcon() throws {
        try DMGLayout.writeDSStore(to: temporaryDirectory, windowSize: nil, iconSize: 128)
        let data = try Data(contentsOf: temporaryDirectory.appendingPathComponent(".DS_Store"))

        XCTAssertNotNil(data.range(of: Data("WindowBoundX".utf8)))
        XCTAssertNil(data.range(of: Data("WindowBounds".utf8)))
        XCTAssertEqual(count(of: 128.0, in: data), 1)
    }

    func testLayoutUnsetIconUsesFinderDefault() throws {
        try DMGLayout.writeDSStore(to: temporaryDirectory, windowSize: (640, 400), iconSize: nil)
        let data = try Data(contentsOf: temporaryDirectory.appendingPathComponent(".DS_Store"))

        XCTAssertEqual(count(of: 48.0, in: data), 1)
    }

    func testWatchPathDecodingFallsBackToDefaults() throws {
        let watchPath = try JSONDecoder().decode(WatchPath.self, from: Data("{}".utf8))
        XCTAssertEqual(watchPath.path, "")
        XCTAssertTrue(watchPath.enabled)
        XCTAssertEqual(watchPath.fileExtension, "app")
        XCTAssertEqual(watchPath.depth, .recursive)
    }

    @discardableResult
    private func makeApp(
        named name: String,
        executable: Data,
        version: String = "2.3"
    ) throws -> URL {
        let app = temporaryDirectory.appendingPathComponent(name)
        let macos = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "CFBundleExecutable": "Test",
            "CFBundleShortVersionString": version
        ]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try plistData.write(to: app.appendingPathComponent("Contents/Info.plist"))

        let executableURL = macos.appendingPathComponent("Test")
        try executable.write(to: executableURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: executableURL.path
        )
        return app
    }

    /// 小端 thin Mach-O 头，仅包含检测所需的 magic + cputype。
    private func thinMachO(cpuType: UInt32) -> Data {
        var data = Data([0xCF, 0xFA, 0xED, 0xFE])
        append(cpuType, to: &data, littleEndian: true)
        append(0, to: &data, littleEndian: true)
        return data
    }

    /// 大端 fat（universal）Mach-O 头，仅包含检测所需的 magic + cputype 列表。
    private func fatMachO(cpuTypes: [UInt32]) -> Data {
        var data = Data([0xCA, 0xFE, 0xBA, 0xBE])
        append(UInt32(cpuTypes.count), to: &data, littleEndian: false)
        for cpuType in cpuTypes {
            append(cpuType, to: &data, littleEndian: false)
            append(3, to: &data, littleEndian: false)
            append(0, to: &data, littleEndian: false)
            append(0, to: &data, littleEndian: false)
            append(0, to: &data, littleEndian: false)
        }
        return data
    }

    private func append(_ value: UInt32, to data: inout Data, littleEndian: Bool) {
        var value = littleEndian ? value.littleEndian : value.bigEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }

    private func count(of value: Double, in data: Data) -> Int {
        var bits = value.bitPattern.bigEndian
        let needle = withUnsafeBytes(of: &bits) { Data($0) }
        var result = 0
        var search = data.startIndex
        while let range = data.range(of: needle, options: [], in: search..<data.endIndex) {
            result += 1
            search = range.upperBound
        }
        return result
    }
}
