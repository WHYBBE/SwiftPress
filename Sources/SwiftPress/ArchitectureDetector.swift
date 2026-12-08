import Foundation

/// 应用主可执行文件支持的 CPU 架构。
enum AppArchitecture: String, Equatable, Sendable {
    case intel
    case appleSilicon
    case universal
}

/// 读取 Mach-O 头部，检测应用主可执行文件支持的架构。
///
/// 只读取文件头，不执行目标应用，也不依赖 `lipo` 等外部命令。
enum ArchitectureDetector {
    static func detect(at appURL: URL) -> AppArchitecture? {
        guard AppBundle.isValid(at: appURL),
              let executableURL = executableURL(in: appURL),
              let cpuTypes = cpuTypes(at: executableURL) else {
            return nil
        }

        let hasIntel = cpuTypes.contains(CPUType.x86_64) || cpuTypes.contains(CPUType.x86)
        let hasARM = cpuTypes.contains(CPUType.arm64)
            || cpuTypes.contains(CPUType.arm64_32)
            || cpuTypes.contains(CPUType.arm)

        switch (hasIntel, hasARM) {
        case (true, true): return .universal
        case (true, false): return .intel
        case (false, true): return .appleSilicon
        case (false, false): return nil
        }
    }

    // MARK: - 主可执行文件

    private static func executableURL(in appURL: URL) -> URL? {
        let macosURL = appURL.appendingPathComponent("Contents/MacOS")
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")

        if let data = try? Data(contentsOf: plistURL),
           let plist = try? PropertyListSerialization.propertyList(
               from: data,
               options: [],
               format: nil
           ) as? [String: Any],
           let name = plist["CFBundleExecutable"] as? String,
           !name.isEmpty {
            let candidate = macosURL.appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: macosURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        return entries.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    // MARK: - Mach-O

    private enum CPUType {
        static let x86: UInt32 = 7
        static let x86_64: UInt32 = 0x0100_0007
        static let arm: UInt32 = 12
        static let arm64: UInt32 = 0x0100_000C
        static let arm64_32: UInt32 = 0x0200_000C
    }

    private static func cpuTypes(at url: URL) -> Set<UInt32>? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        guard let prefix = try? handle.read(upToCount: 8), prefix.count == 8 else {
            return nil
        }
        let magic = uint32(prefix, at: 0, bigEndian: true)

        switch magic {
        case 0xfeed_face, 0xfeed_facf:
            // 大端 thin Mach-O
            return [uint32(prefix, at: 4, bigEndian: true)]
        case 0xcefa_edfe, 0xcffa_edfe:
            // 小端 thin Mach-O
            return [uint32(prefix, at: 4, bigEndian: false)]
        case 0xcafe_babe, 0xcafe_babf, 0xbeba_feca, 0xbfba_feca:
            // 大端/小端 fat（universal）Mach-O
            let isLittleEndian = magic == 0xbeba_feca || magic == 0xbfba_feca
            let is64 = magic == 0xcafe_babf || magic == 0xbfba_feca
            let count = uint32(prefix, at: 4, bigEndian: !isLittleEndian)
            guard count > 0, count <= 64 else { return nil }

            let entrySize = is64 ? 32 : 20
            let remaining = Int(count) * entrySize
            guard let tail = try? handle.read(upToCount: remaining), tail.count == remaining else {
                return nil
            }

            var data = prefix
            data.append(tail)
            var result: Set<UInt32> = []
            for index in 0..<Int(count) {
                let offset = 8 + index * entrySize
                result.insert(uint32(data, at: offset, bigEndian: !isLittleEndian))
            }
            return result
        default:
            return nil
        }
    }

    private static func uint32(_ data: Data, at offset: Int, bigEndian: Bool) -> UInt32 {
        let bytes = [UInt8](data[offset..<offset + 4])
        let value = UInt32(bytes[0]) << 24
            | UInt32(bytes[1]) << 16
            | UInt32(bytes[2]) << 8
            | UInt32(bytes[3])
        return bigEndian ? value : value.byteSwapped
    }
}
