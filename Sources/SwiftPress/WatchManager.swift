import Foundation
import Combine
import CoreServices
import Darwin

/// 监听目录中发现的一个候选文件。
struct DiscoveredApp: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let version: String
    let modifiedAt: Date
    let isApplication: Bool
    let architecture: AppArchitecture?

    /// 使用路径作为稳定 ID，重新扫描后选中状态和 NEW 标记不会丢失。
    var id: String { url.path }

    init(url: URL) {
        self.url = url
        self.name = url.deletingPathExtension().lastPathComponent
        self.version = Self.readVersion(from: url)
        self.modifiedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))
            .flatMap { $0.contentModificationDate } ?? Date()
        let isApplication = AppBundle.isValid(at: url)
        self.isApplication = isApplication
        self.architecture = isApplication ? ArchitectureDetector.detect(at: url) : nil
    }

    private static func readVersion(from url: URL) -> String {
        let plistPath = url.appendingPathComponent("Contents/Info.plist").path
        guard let data = FileManager.default.contents(atPath: plistPath),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return ""
        }
        if let version = plist["CFBundleShortVersionString"] as? String, !version.isEmpty {
            return version
        }
        if let version = plist["CFBundleVersion"] as? String, !version.isEmpty {
            return version
        }
        return ""
    }
}

/// 监听多个目录，发现符合各自扩展名（及是否递归）要求的文件后在列表中呈现。
///
/// FSEvents 做增量更新（实时、只处理变化路径）；全量扫描只在启动 / 改配置 /
/// 手动刷新时执行一次，并且边扫边出结果，避免大目录长时间空列表。
@MainActor
final class WatchManager: ObservableObject {
    static let shared = WatchManager()

    @Published private(set) var discovered: [DiscoveredApp] = []
    /// 用户手动点击选中的项（仅用于列表高亮，不自动选中）。
    @Published var selectedID: String?
    /// 新检测到、尚未点击查看的项，用于显示 NEW 标记。
    @Published private(set) var newIDs: Set<String> = []
    @Published private(set) var monitoredCount = 0
    @Published private(set) var monitoredPaths: [String] = []
    @Published private(set) var unreadablePaths: Set<String> = []
    /// 是否正在做全量扫描（大目录较慢）。
    @Published private(set) var isScanning = false
    /// 正在延迟复查的项目，避免把拷贝中的 app 误判为无效。
    @Published private(set) var pendingValidationPaths: Set<String> = []
    /// 已接收到的 FSEvents 事件数（用于确认实时监听是否生效）。
    @Published private(set) var eventCount = 0

    private var eventStream: FSEventStreamRef?
    private var activeWatchPaths: [WatchPath] = []
    private var knownPaths: Set<String> = []
    private var hasScanned = false

    private var scanGeneration = 0
    private var scanTask: Task<Void, Never>?
    private var recheckTasks: [String: Task<Void, Never>] = [:]

    private var pollTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?

    private let maxItems = 200

    private init() {}

    /// 根据当前设置重建监听。设置变化时调用。
    ///
    /// 配置编辑（尤其是扩展名输入）会连续触发，这里做 400ms 去抖，
    /// 避免每敲一个字符都重启 FSEvents 并全量扫描。
    func sync(with watchPaths: [WatchPath]) {
        syncTask?.cancel()
        let snapshot = watchPaths
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.applySync(snapshot)
        }
    }

    private func applySync(_ watchPaths: [WatchPath]) {
        // FSEvents 返回的是真实路径；统一解析符号链接（例如 /tmp → /private/tmp），
        // 否则基于事件路径的增量更新和单项复查会匹配不到。
        let newActiveWatchPaths = watchPaths
            .filter { $0.enabled && !$0.path.isEmpty }
            .map { watchPath -> WatchPath in
                var normalized = watchPath
                normalized.path = Self.canonicalPath(watchPath.path)
                return normalized
            }
        let configurationChanged = newActiveWatchPaths != activeWatchPaths

        activeWatchPaths = newActiveWatchPaths
        monitoredCount = activeWatchPaths.count
        monitoredPaths = activeWatchPaths.map(\.path)
        unreadablePaths = Set(monitoredPaths.filter { !FileManager.default.isReadableFile(atPath: $0) })

        // 配置未变化时（例如启动时重复调用）不重启监听、不重复全量扫描。
        guard configurationChanged || (!hasScanned && !isScanning) else { return }

        restartStream()
        startPolling()
        rescan()
    }

    /// 手动立即刷新一次（全量扫描）。
    func refresh() {
        rescan()
    }

    /// 用户点击某项：清除它的 NEW 标记并设为选中。
    func select(_ id: String) {
        selectedID = id
        newIDs.remove(id)
    }

    /// 仅重新扫描列表中的某一项，用于“非 .app”提示旁的手动重试。
    func refreshItem(_ id: String) {
        guard let item = discovered.first(where: { $0.id == id }) else { return }
        let path = item.url.path
        recheckTasks[path]?.cancel()
        recheckTasks.removeValue(forKey: path)
        recheckItem(at: path, allowDowngrade: true)
    }

    /// 低频兜底轮询，仅做周期性校正（正常情况下靠 FSEvents 实时更新）。
    private func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(600))
                self?.rescan()
            }
        }
    }

    // MARK: - FSEvents

    private func restartStream() {
        if let eventStream {
            FSEventStreamStop(eventStream)
            FSEventStreamInvalidate(eventStream)
            self.eventStream = nil
        }

        let roots = activeWatchPaths.map(\.path)
        guard !roots.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, numEvents, paths, flags, _ in
            guard let info else { return }
            let manager = Unmanaged<WatchManager>.fromOpaque(info).takeUnretainedValue()
            let pathList = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []

            var needsFullRescan = false
            var rootChanged = false
            for index in 0..<numEvents {
                let flag = flags[index]
                if flag & FSEventStreamEventFlags(kFSEventStreamEventFlagUserDropped) != 0
                    || flag & FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped) != 0
                    || flag & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0
                    || flag & FSEventStreamEventFlags(kFSEventStreamEventFlagEventIdsWrapped) != 0 {
                    needsFullRescan = true
                }
                if flag & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0 {
                    rootChanged = true
                }
            }

            MainActor.assumeIsolated {
                manager.handleEvents(
                    paths: pathList,
                    needsFullRescan: needsFullRescan,
                    rootChanged: rootChanged
                )
            }
        }

        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents)
            | FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes)
            | FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            roots as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.2,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
        eventStream = stream
    }

    /// FSEvents 增量更新：只处理变化的路径，避免全量扫描。
    private func handleEvents(paths: [String], needsFullRescan: Bool, rootChanged: Bool) {
        eventCount += paths.count

        // 监听根目录被移动/删除，或事件被合并/丢弃时，做一次全量校正。
        if rootChanged {
            unreadablePaths = Set(monitoredPaths.filter { !FileManager.default.isReadableFile(atPath: $0) })
            restartStream()
            rescan()
            return
        }
        if needsFullRescan {
            rescan()
            return
        }

        let fileManager = FileManager.default
        var changed = false

        for path in paths {
            // 包内文件变化（例如正在写入 Info.plist）：对所属的已发现 .app 做延迟复查。
            if let appPath = discovered.first(where: {
                path.hasPrefix($0.url.path + "/")
            })?.url.path {
                if let index = discovered.firstIndex(where: { $0.url.path == appPath }),
                   !discovered[index].isApplication {
                    pendingValidationPaths.insert(appPath)
                }
                scheduleRecheck(for: appPath)
                continue
            }

            if fileManager.fileExists(atPath: path) {
                guard candidateMatches(path) else { continue }

                if let index = discovered.firstIndex(where: { $0.url.path == path }) {
                    // 已存在的项可能正在被覆盖或拷贝；先保留当前状态，延迟复查。
                    if !discovered[index].isApplication {
                        pendingValidationPaths.insert(path)
                    }
                    scheduleRecheck(for: path)
                } else {
                    let item = DiscoveredApp(url: URL(fileURLWithPath: path))
                    discovered.append(item)
                    if !item.isApplication {
                        pendingValidationPaths.insert(path)
                    }
                    scheduleRecheck(for: path)
                    changed = true
                }
            } else {
                // 路径已删除（可能是文件夹）：连同其下所有已发现项一并移除，
                // 不要求该路径本身扩展名匹配。
                recheckTasks[path]?.cancel()
                recheckTasks.removeValue(forKey: path)
                pendingValidationPaths.remove(path)

                let before = discovered.count
                discovered.removeAll { $0.url.path == path || $0.url.path.hasPrefix(path + "/") }
                if discovered.count != before {
                    changed = true
                }
            }
        }

        if changed {
            finalizeChanges()
        }
    }

    /// 延迟复查单个路径。拷贝中的 .app 可能在 Info.plist 出现前就被 FSEvents 看到，
    /// 通过多次退避复查，避免瞬间误判为无效。
    private func scheduleRecheck(for path: String) {
        recheckTasks[path]?.cancel()
        recheckTasks[path] = Task { [weak self] in
            let delays: [Duration] = [
                .milliseconds(600),
                .milliseconds(1000),
                .milliseconds(1500)
            ]
            for (index, delay) in delays.enumerated() {
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
                guard !Task.isCancelled, let self else { return }

                let isFinal = index == delays.count - 1
                self.recheckItem(at: path, allowDowngrade: isFinal)

                guard self.discovered.contains(where: { $0.url.path == path }) else {
                    return
                }
                if self.discovered.first(where: { $0.url.path == path })?.isApplication == true {
                    return
                }
            }
        }
    }

    /// 重新读取单项的版本、架构和有效性。
    /// - Parameter allowDowngrade: 为 false 时，已有效的项不会因为瞬时读取失败而变成“非 .app”。
    private func recheckItem(at path: String, allowDowngrade: Bool) {
        guard let index = discovered.firstIndex(where: { $0.url.path == path }) else {
            pendingValidationPaths.remove(path)
            return
        }
        let existing = discovered[index]
        let url = existing.url

        guard FileManager.default.fileExists(atPath: url.path) else {
            discovered.remove(at: index)
            pendingValidationPaths.remove(path)
            finalizeChanges()
            return
        }

        let refreshed = DiscoveredApp(url: url)
        if refreshed.isApplication || allowDowngrade || !existing.isApplication {
            discovered[index] = refreshed
            finalizeChanges()
        }
        if refreshed.isApplication || allowDowngrade {
            pendingValidationPaths.remove(path)
        }
    }

    /// 判断某个路径是否符合任一监听配置（前缀、扫描深度、包内、扩展名）。
    private func candidateMatches(_ path: String) -> Bool {
        for watchPath in activeWatchPaths {
            let rootPath = URL(fileURLWithPath: watchPath.path).path
            let prefix = rootPath + "/"
            guard path.hasPrefix(prefix) else { continue }

            let relativeDepth = path.dropFirst(prefix.count).split(separator: "/").count
            if let maxDepth = watchPath.depth.maxDepth, relativeDepth > maxDepth {
                continue
            }

            if Self.isInsidePackage(path, root: rootPath) {
                continue
            }

            let wantedExtension = watchPath.fileExtension
                .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                .lowercased()
            if wantedExtension.isEmpty || URL(fileURLWithPath: path).pathExtension.lowercased() == wantedExtension {
                return true
            }
        }
        return false
    }

    /// 解析真实路径，与 FSEvents 返回的路径保持一致（例如 /tmp → /private/tmp）。
    private nonisolated static func canonicalPath(_ path: String) -> String {
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            return String(cString: resolved)
        }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }

    private nonisolated static let packageExtensions: Set<String> = [
        "app", "framework", "bundle", "xpc", "appex", "plugin", "kext",
        "prefpane", "qlgenerator", "mdimporter", "saver", "wdgt"
    ]

    private nonisolated static func isInsidePackage(_ path: String, root: String) -> Bool {
        let prefix = root + "/"
        let relative = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
        var components = relative.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return false }
        components.removeLast()
        return components.contains { component in
            packageExtensions.contains((component as NSString).pathExtension.lowercased())
        }
    }

    // MARK: - Full scan (background, progressive)

    /// 触发一次全量扫描。磁盘枚举与 Info.plist 读取都在后台线程进行，避免卡住界面。
    private func rescan() {
        scanGeneration += 1
        let generation = scanGeneration
        let snapshot = activeWatchPaths

        // 新的扫描立即取消旧扫描，避免修改配置后还要等旧目录扫完。
        scanTask?.cancel()
        isScanning = true

        scanTask = Task.detached(priority: .utility) {
            let matches = Self.scan(watchPaths: snapshot) { partial in
                Task { @MainActor in
                    self.publishPartial(partial, generation: generation)
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard generation == self.scanGeneration else { return }
                self.isScanning = false
                self.applyScan(matches)
            }
        }
    }

    /// 边扫边发布部分结果，让大目录也能较快看到内容。
    private func publishPartial(_ partial: [DiscoveredApp], generation: Int) {
        guard generation == scanGeneration, isScanning else { return }
        let items = deduplicated(partial)
        discovered = items
        pendingValidationPaths = Set(items.filter { !$0.isApplication }.map(\.id))
    }

    /// 纯计算、无 UI 依赖，可安全地在后台运行。
    private nonisolated static func scan(
        watchPaths: [WatchPath],
        onPartial: @escaping @Sendable ([DiscoveredApp]) -> Void
    ) -> [DiscoveredApp] {
        let fileManager = FileManager.default
        var matches: [DiscoveredApp] = []
        var processed = 0

        for watchPath in watchPaths {
            if Task.isCancelled { return matches }
            let baseURL = URL(fileURLWithPath: watchPath.path)
            let wantedExtension = watchPath.fileExtension
                .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                .lowercased()

            func matchesExtension(_ url: URL) -> Bool {
                wantedExtension.isEmpty || url.pathExtension.lowercased() == wantedExtension
            }

            switch watchPath.depth {
            case .top:
                guard let entries = try? fileManager.contentsOfDirectory(atPath: watchPath.path) else {
                    continue
                }
                for entry in entries where !entry.hasPrefix(".") {
                    if Task.isCancelled { return matches }
                    let url = baseURL.appendingPathComponent(entry)
                    if matchesExtension(url) {
                        matches.append(DiscoveredApp(url: url))
                    }
                }

            case .oneLevel:
                guard let enumerator = fileManager.enumerator(
                    at: baseURL,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else {
                    continue
                }
                let rootPrefix = baseURL.path + "/"
                let maxDepth = watchPath.depth.maxDepth ?? 2
                for case let url as URL in enumerator {
                    if Task.isCancelled { return matches }
                    processed += 1
                    let relativeDepth = url.path.hasPrefix(rootPrefix)
                        ? url.path.dropFirst(rootPrefix.count).split(separator: "/").count
                        : Int.max
                    let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false

                    if relativeDepth > maxDepth {
                        if isDirectory { enumerator.skipDescendants() }
                        continue
                    }
                    if matchesExtension(url) {
                        matches.append(DiscoveredApp(url: url))
                    }
                    if isDirectory, relativeDepth == maxDepth {
                        enumerator.skipDescendants()
                    }
                    if processed % 3000 == 0 {
                        onPartial(matches)
                    }
                }

            case .recursive:
                guard let enumerator = fileManager.enumerator(
                    at: baseURL,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else {
                    continue
                }
                for case let url as URL in enumerator {
                    if Task.isCancelled { return matches }
                    processed += 1
                    if matchesExtension(url) {
                        matches.append(DiscoveredApp(url: url))
                    }
                    if processed % 3000 == 0 {
                        onPartial(matches)
                    }
                }
            }

            onPartial(matches)
        }

        return matches
    }

    /// 在主线程合并全量扫描结果。
    private func applyScan(_ matches: [DiscoveredApp]) {
        recheckTasks.values.forEach { $0.cancel() }
        recheckTasks.removeAll()

        discovered = deduplicated(matches)
        pendingValidationPaths = Set(discovered.filter { !$0.isApplication }.map(\.id))
        for path in pendingValidationPaths {
            scheduleRecheck(for: path)
        }
        finalizeChanges()
        hasScanned = true
    }

    private func deduplicated(_ matches: [DiscoveredApp]) -> [DiscoveredApp] {
        var seen = Set<String>()
        return matches
            .filter { seen.insert($0.url.path).inserted }
            .sorted { $0.modifiedAt > $1.modifiedAt }
            .prefix(maxItems)
            .map { $0 }
    }

    /// 排序、限流、维护选中项与高亮。
    private func finalizeChanges() {
        discovered.sort { $0.modifiedAt > $1.modifiedAt }
        if discovered.count > maxItems {
            discovered = Array(discovered.prefix(maxItems))
        }

        let newPaths = Set(discovered.map { $0.url.path })
        let appeared = newPaths.subtracting(knownPaths)
        knownPaths = newPaths

        pendingValidationPaths.formIntersection(newPaths)
        let staleRechecks = recheckTasks.keys.filter { !newPaths.contains($0) }
        for path in staleRechecks {
            recheckTasks[path]?.cancel()
            recheckTasks.removeValue(forKey: path)
        }

        // 新出现的项打上 NEW 标记；已消失的项清理标记
        if hasScanned {
            for item in discovered where appeared.contains(item.url.path) {
                newIDs.insert(item.id)
            }
        }
        newIDs.formIntersection(Set(discovered.map(\.id)))

        if let current = selectedID, !discovered.contains(where: { $0.id == current }) {
            selectedID = nil
        }
    }
}
