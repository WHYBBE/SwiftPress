import SwiftUI

/// 统一偏好设置域。
///
/// 正常 App 使用标准域；通过 `swift run` 直接运行 CLI 时没有 bundle id，
/// 此时回退到 App 的域名，保证命令行也能读到界面上保存的设置。
enum Preferences {
    static let suiteName = "me.whynbnb.SwiftPress"

    static var defaults: UserDefaults {
        if Bundle.main.bundleIdentifier != nil {
            return .standard
        }
        return UserDefaults(suiteName: suiteName) ?? .standard
    }
}

/// DMG 打开时的 Finder 窗口尺寸预设。
enum DMGWindowPreset: String, CaseIterable, Codable {
    case small
    case medium
    case large
    case extraLarge
    case custom
    case unset

    /// 固定尺寸预设；`nil` 表示自定义或不设置。
    var fixedSize: (width: Int, height: Int)? {
        switch self {
        case .custom, .unset: return nil
        case .small: return (480, 320)
        case .medium: return (640, 400)
        case .large: return (800, 500)
        case .extraLarge: return (1000, 620)
        }
    }
}

/// DMG 打开时的图标大小预设。
enum DMGIconPreset: String, CaseIterable, Codable {
    case small
    case medium
    case large
    case extraLarge
    case custom
    case unset

    var fixedSize: Int? {
        switch self {
        case .small: return 64
        case .medium: return 96
        case .large: return 128
        case .extraLarge: return 160
        case .custom, .unset: return nil
        }
    }
}

extension DMGWindowPreset {
    var title: String {
        switch self {
        case .small: return L10n.tr("settings.dmgWindow.small")
        case .medium: return L10n.tr("settings.dmgWindow.medium")
        case .large: return L10n.tr("settings.dmgWindow.large")
        case .extraLarge: return L10n.tr("settings.dmgWindow.extraLarge")
        case .custom: return L10n.tr("settings.dmgWindow.custom")
        case .unset: return L10n.tr("settings.dmgWindow.unset")
        }
    }
}

extension DMGIconPreset {
    var title: String {
        switch self {
        case .small: return L10n.tr("settings.dmgIcon.small")
        case .medium: return L10n.tr("settings.dmgIcon.medium")
        case .large: return L10n.tr("settings.dmgIcon.large")
        case .extraLarge: return L10n.tr("settings.dmgIcon.extraLarge")
        case .custom: return L10n.tr("settings.dmgIcon.custom")
        case .unset: return L10n.tr("settings.dmgIcon.unset")
        }
    }
}

/// GUI 与 CLI 共用的 DMG 窗口尺寸读取。只读写 `UserDefaults`，可在任意线程访问。
enum DMGWindowPreferences {
    static let presetKey = "dmg_window_preset"
    static let widthKey = "dmg_window_width"
    static let heightKey = "dmg_window_height"

    static let defaultWidth = 640
    static let defaultHeight = 400
    static let widthRange = 320...1600
    static let heightRange = 240...1200

    static var preset: DMGWindowPreset {
        DMGWindowPreset(rawValue: Preferences.defaults.string(forKey: presetKey) ?? "") ?? .medium
    }

    /// 当前生效尺寸；`nil` 表示不设置，沿用 Finder 默认。
    static var currentSize: (width: Int, height: Int)? {
        if preset == .unset {
            return nil
        }
        if let size = preset.fixedSize {
            return size
        }
        let defaults = Preferences.defaults
        let storedWidth = defaults.integer(forKey: widthKey)
        let storedHeight = defaults.integer(forKey: heightKey)
        let width = storedWidth == 0 ? defaultWidth : storedWidth
        let height = storedHeight == 0 ? defaultHeight : storedHeight
        return (clamp(width, to: widthRange), clamp(height, to: heightRange))
    }

    static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// GUI 与 CLI 共用的 DMG 图标大小读取。
enum DMGIconPreferences {
    static let presetKey = "dmg_icon_preset"
    static let sizeKey = "dmg_icon_size"

    static let defaultSize = 96
    static let unsetFallbackSize = 48
    static let sizeRange = 32...256

    static var preset: DMGIconPreset {
        DMGIconPreset(rawValue: Preferences.defaults.string(forKey: presetKey) ?? "") ?? .medium
    }

    /// 当前生效大小；`nil` 表示不设置，沿用 Finder 默认。
    static var currentSize: Int? {
        if preset == .unset {
            return nil
        }
        if let fixed = preset.fixedSize {
            return fixed
        }
        let stored = Preferences.defaults.integer(forKey: sizeKey)
        let size = stored == 0 ? defaultSize : stored
        return DMGWindowPreferences.clamp(size, to: sizeRange)
    }
}

/// 文件名中使用的 Intel 架构标签。
enum IntelArchitectureLabel: String, CaseIterable, Codable {
    case x64
    case amd64
    case intel
}

/// 文件名中使用的 Apple Silicon 架构标签。
enum ARMArchitectureLabel: String, CaseIterable, Codable {
    case aarch64
    case arm64
    case appleSilicon = "applesilicon"
}

/// 文件名中使用的 Universal 架构标签。
enum UniversalArchitectureLabel: String, CaseIterable, Codable {
    case universal
    case intelAppleSilicon = "intel+applesilicon"
    /// 不添加任何文字，仅保留前后的空格分隔。
    case empty = ""

    /// 设置界面显示名；空标签用占位文字表示。
    var title: String {
        self == .empty ? L10n.tr("settings.arch.label.empty") : rawValue
    }
}

/// GUI 与 CLI 共用的架构检测与文件名文字修饰设置。
enum ArchitecturePreferences {
    static let detectionKey = "architecture_detection_enabled"
    static let textDecorationKey = "text_decoration_enabled"
    static let useInFilenameKey = "include_architecture_in_filename"
    static let intelLabelKey = "architecture_label_intel"
    static let armLabelKey = "architecture_label_arm"
    static let universalLabelKey = "architecture_label_universal"

    /// 默认开启架构检测。
    static var isDetectionEnabled: Bool { bool(detectionKey, default: true) }
    /// 默认开启文件名中的架构文字修饰。
    static var isTextDecorationEnabled: Bool { bool(textDecorationKey, default: true) }
    /// 即使总开关开启，也可以选择是否写入文件名。
    static var isUsedInFilename: Bool { bool(useInFilenameKey, default: true) }

    static var intelLabel: IntelArchitectureLabel {
        IntelArchitectureLabel(
            rawValue: Preferences.defaults.string(forKey: intelLabelKey) ?? ""
        ) ?? .amd64
    }

    static var armLabel: ARMArchitectureLabel {
        ARMArchitectureLabel(
            rawValue: Preferences.defaults.string(forKey: armLabelKey) ?? ""
        ) ?? .aarch64
    }

    static var universalLabel: UniversalArchitectureLabel {
        // 注意：空字符串是合法选项，因此不能把「未设置」也当成空字符串。
        guard let stored = Preferences.defaults.string(forKey: universalLabelKey) else {
            return .universal
        }
        return UniversalArchitectureLabel(rawValue: stored) ?? .universal
    }

    static func label(for architecture: AppArchitecture) -> String {
        switch architecture {
        case .intel: return intelLabel.rawValue
        case .appleSilicon: return armLabel.rawValue
        case .universal: return universalLabel.rawValue
        }
    }

    /// 当前设置下，为某个 app 生成文件名时使用的架构标签；不应添加时返回 nil。
    static func filenameLabel(for appURL: URL) -> String? {
        guard isDetectionEnabled, isTextDecorationEnabled, isUsedInFilename,
              let architecture = ArchitectureDetector.detect(at: appURL) else {
            return nil
        }
        let value = label(for: architecture)
        return value.isEmpty ? nil : value
    }

    private static func bool(_ key: String, default defaultValue: Bool) -> Bool {
        guard let value = Preferences.defaults.object(forKey: key) as? Bool else {
            return defaultValue
        }
        return value
    }
}

/// DMG 文件名各部分之间的分隔符。
enum FilenameSeparator: String, CaseIterable, Codable {
    case hyphen = "-"
    case space = " "
    case underscore = "_"

    var title: String {
        switch self {
        case .hyphen: return L10n.tr("settings.filename.separator.hyphen")
        case .space: return L10n.tr("settings.filename.separator.space")
        case .underscore: return L10n.tr("settings.filename.separator.underscore")
        }
    }
}

/// 文件名中的可选 Mac 平台词缀。
enum MacAffix: String, CaseIterable, Codable {
    case mac = "mac"
    case macOS = "macOS"
    case darwin = "darwin"
}

/// GUI 与 CLI 共用的文件名分隔符设置。
enum FilenamePreferences {
    static let separatorKey = "filename_separator"
    static let includeVersionKey = "include_version_in_filename"
    static let includeDateKey = "include_date_in_filename"
    static let macAffixKey = "mac_affix"
    static let includeMacAffixKey = "include_mac_affix"
    static let includeDetailsKey = "include_filename_details"

    static var separator: FilenameSeparator {
        guard let stored = Preferences.defaults.string(forKey: separatorKey) else {
            return .hyphen
        }
        return FilenameSeparator(rawValue: stored) ?? .hyphen
    }

    /// 文件名细节总开关：关闭时只保留应用名。
    static var includesDetails: Bool { bool(includeDetailsKey, default: true) }
    static var includesVersion: Bool { bool(includeVersionKey, default: true) }
    static var includesDate: Bool { bool(includeDateKey, default: true) }

    static var includesMacAffix: Bool {
        if let value = Preferences.defaults.object(forKey: includeMacAffixKey) as? Bool {
            return value
        }
        // 旧版本没有独立开关：之前保存过非空词缀就视为启用。
        return !(Preferences.defaults.string(forKey: macAffixKey)?.isEmpty ?? true)
    }

    static var macAffix: MacAffix {
        guard let stored = Preferences.defaults.string(forKey: macAffixKey) else {
            return .mac
        }
        return MacAffix(rawValue: stored) ?? .mac
    }

    private static func bool(_ key: String, default defaultValue: Bool) -> Bool {
        guard let value = Preferences.defaults.object(forKey: key) as? Bool else {
            return defaultValue
        }
        return value
    }
}

/// 一条监听路径配置：目录、是否启用、监听的文件扩展名（默认 app）、扫描深度。
struct WatchPath: Identifiable, Codable, Equatable {
    /// 扫描深度：不扫描子目录 / 只扫描一层子目录 / 递归所有子目录。
    enum ScanDepth: String, Codable, CaseIterable {
        case top
        case oneLevel
        case recursive

        /// 相对根目录允许的最大层级；nil 表示不限。
        var maxDepth: Int? {
            switch self {
            case .top: return 1
            case .oneLevel: return 2
            case .recursive: return nil
            }
        }
    }

    var id: UUID
    var path: String
    var enabled: Bool
    var fileExtension: String
    var depth: ScanDepth

    init(
        id: UUID = UUID(),
        path: String,
        enabled: Bool = true,
        fileExtension: String = "app",
        depth: ScanDepth = .recursive
    ) {
        self.id = id
        self.path = path
        self.enabled = enabled
        self.fileExtension = fileExtension
        self.depth = depth
    }

    private enum CodingKeys: String, CodingKey {
        case id, path, enabled, fileExtension, depth
    }

    /// 解析失败一律回退默认值。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        path = (try? container.decode(String.self, forKey: .path)) ?? ""
        enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? true
        fileExtension = (try? container.decode(String.self, forKey: .fileExtension)) ?? "app"
        depth = (try? container.decode(ScanDepth.self, forKey: .depth)) ?? .recursive
    }
}

@MainActor
class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private static let watchPathsKey = "watch_paths"

    enum Language: String, CaseIterable {
        case system = "system"
        case zh = "zh"
        case en = "en"
    }

    enum Appearance: String, CaseIterable {
        case system = "system"
        case light = "light"
        case dark = "dark"
    }

    @Published var language: Language {
        didSet { Preferences.defaults.set(language.rawValue, forKey: "app_language") }
    }

    @Published var appearance: Appearance {
        didSet {
            Preferences.defaults.set(appearance.rawValue, forKey: "app_appearance")
            applyAppearance()
        }
    }

    @Published var watchPaths: [WatchPath] {
        didSet { Self.saveWatchPaths(watchPaths) }
    }

    @Published var dmgWindowPreset: DMGWindowPreset {
        didSet { Preferences.defaults.set(dmgWindowPreset.rawValue, forKey: DMGWindowPreferences.presetKey) }
    }

    @Published var dmgWindowWidth: Int {
        didSet { Preferences.defaults.set(dmgWindowWidth, forKey: DMGWindowPreferences.widthKey) }
    }

    @Published var dmgWindowHeight: Int {
        didSet { Preferences.defaults.set(dmgWindowHeight, forKey: DMGWindowPreferences.heightKey) }
    }

    @Published var dmgIconPreset: DMGIconPreset {
        didSet { Preferences.defaults.set(dmgIconPreset.rawValue, forKey: DMGIconPreferences.presetKey) }
    }

    @Published var dmgIconSize: Int {
        didSet { Preferences.defaults.set(dmgIconSize, forKey: DMGIconPreferences.sizeKey) }
    }

    @Published var architectureDetectionEnabled: Bool {
        didSet {
            Preferences.defaults.set(architectureDetectionEnabled, forKey: ArchitecturePreferences.detectionKey)
        }
    }

    @Published var textDecorationEnabled: Bool {
        didSet {
            Preferences.defaults.set(textDecorationEnabled, forKey: ArchitecturePreferences.textDecorationKey)
        }
    }

    /// 是否把架构标签写进文件名（架构检测与文字修饰总开关开启时才生效）。
    @Published var includeArchitectureInFilename: Bool {
        didSet {
            Preferences.defaults.set(includeArchitectureInFilename, forKey: ArchitecturePreferences.useInFilenameKey)
        }
    }

    @Published var intelArchitectureLabel: IntelArchitectureLabel {
        didSet {
            Preferences.defaults.set(intelArchitectureLabel.rawValue, forKey: ArchitecturePreferences.intelLabelKey)
        }
    }

    @Published var armArchitectureLabel: ARMArchitectureLabel {
        didSet {
            Preferences.defaults.set(armArchitectureLabel.rawValue, forKey: ArchitecturePreferences.armLabelKey)
        }
    }

    @Published var universalArchitectureLabel: UniversalArchitectureLabel {
        didSet {
            Preferences.defaults.set(
                universalArchitectureLabel.rawValue,
                forKey: ArchitecturePreferences.universalLabelKey
            )
        }
    }

    /// DMG 文件名各部分之间的分隔符，默认连字符。
    @Published var filenameSeparator: FilenameSeparator {
        didSet {
            Preferences.defaults.set(filenameSeparator.rawValue, forKey: FilenamePreferences.separatorKey)
        }
    }

    /// 文件名细节总开关；关闭时只保留应用名。
    @Published var includeFilenameDetails: Bool {
        didSet {
            Preferences.defaults.set(
                includeFilenameDetails,
                forKey: FilenamePreferences.includeDetailsKey
            )
        }
    }

    /// 是否在文件名中包含版本号。
    @Published var includeVersionInFilename: Bool {
        didSet {
            Preferences.defaults.set(
                includeVersionInFilename,
                forKey: FilenamePreferences.includeVersionKey
            )
        }
    }

    /// 是否在文件名中包含打包日期。
    @Published var includeDateInFilename: Bool {
        didSet {
            Preferences.defaults.set(
                includeDateInFilename,
                forKey: FilenamePreferences.includeDateKey
            )
        }
    }

    /// 是否在文件名中添加 Mac 平台词缀。
    @Published var includeMacAffix: Bool {
        didSet {
            Preferences.defaults.set(
                includeMacAffix,
                forKey: FilenamePreferences.includeMacAffixKey
            )
        }
    }

    /// 文件名中使用的 Mac 平台词缀。
    @Published var macAffix: MacAffix {
        didSet {
            Preferences.defaults.set(macAffix.rawValue, forKey: FilenamePreferences.macAffixKey)
        }
    }

    /// 架构标签是否最终会写入文件名。
    var isArchitectureDecorationActive: Bool {
        architectureDetectionEnabled && textDecorationEnabled && includeArchitectureInFilename
    }

    func architectureLabel(for architecture: AppArchitecture) -> String {
        switch architecture {
        case .intel: return intelArchitectureLabel.rawValue
        case .appleSilicon: return armArchitectureLabel.rawValue
        case .universal: return universalArchitectureLabel.rawValue
        }
    }

    /// 界面徽标用：空标签时仍然显示架构名称。
    func architectureDisplayLabel(for architecture: AppArchitecture) -> String {
        let label = architectureLabel(for: architecture)
        guard label.isEmpty else { return label }
        switch architecture {
        case .intel: return L10n.tr("settings.arch.intel")
        case .appleSilicon: return L10n.tr("settings.arch.appleSilicon")
        case .universal: return L10n.tr("settings.arch.universal")
        }
    }

    /// 用于观察所有会影响文件名架构标签的设置。
    var filenameDecorationSignature: String {
        [
            String(describing: architectureDetectionEnabled),
            String(describing: textDecorationEnabled),
            String(describing: includeArchitectureInFilename),
            intelArchitectureLabel.rawValue,
            armArchitectureLabel.rawValue,
            universalArchitectureLabel.rawValue,
            filenameSeparator.rawValue,
            String(describing: includeFilenameDetails),
            String(describing: includeVersionInFilename),
            String(describing: includeDateInFilename),
            String(describing: includeMacAffix),
            macAffix.rawValue
        ].joined(separator: "|")
    }

    var resolvedColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var currentLanguage: Language { language }

    init() {
        let savedLang = Preferences.defaults.string(forKey: "app_language") ?? "zh"
        let savedAppearance = Preferences.defaults.string(forKey: "app_appearance") ?? "system"
        self.language = Language(rawValue: savedLang) ?? .zh
        self.appearance = Appearance(rawValue: savedAppearance) ?? .system
        self.watchPaths = Self.loadWatchPaths()
        self.dmgWindowPreset = DMGWindowPreferences.preset
        let storedWidth = Preferences.defaults.integer(forKey: DMGWindowPreferences.widthKey)
        let storedHeight = Preferences.defaults.integer(forKey: DMGWindowPreferences.heightKey)
        self.dmgWindowWidth = DMGWindowPreferences.clamp(
            storedWidth == 0 ? DMGWindowPreferences.defaultWidth : storedWidth,
            to: DMGWindowPreferences.widthRange
        )
        self.dmgWindowHeight = DMGWindowPreferences.clamp(
            storedHeight == 0 ? DMGWindowPreferences.defaultHeight : storedHeight,
            to: DMGWindowPreferences.heightRange
        )
        self.dmgIconPreset = DMGIconPreferences.preset
        let storedIconSize = Preferences.defaults.integer(forKey: DMGIconPreferences.sizeKey)
        self.dmgIconSize = DMGWindowPreferences.clamp(
            storedIconSize == 0 ? DMGIconPreferences.defaultSize : storedIconSize,
            to: DMGIconPreferences.sizeRange
        )
        self.architectureDetectionEnabled = ArchitecturePreferences.isDetectionEnabled
        self.textDecorationEnabled = ArchitecturePreferences.isTextDecorationEnabled
        self.includeArchitectureInFilename = ArchitecturePreferences.isUsedInFilename
        self.intelArchitectureLabel = ArchitecturePreferences.intelLabel
        self.armArchitectureLabel = ArchitecturePreferences.armLabel
        self.universalArchitectureLabel = ArchitecturePreferences.universalLabel
        self.filenameSeparator = FilenamePreferences.separator
        self.includeFilenameDetails = FilenamePreferences.includesDetails
        self.includeVersionInFilename = FilenamePreferences.includesVersion
        self.includeDateInFilename = FilenamePreferences.includesDate
        self.includeMacAffix = FilenamePreferences.includesMacAffix
        self.macAffix = FilenamePreferences.macAffix
    }

    private static func loadWatchPaths() -> [WatchPath] {
        guard let data = Preferences.defaults.data(forKey: watchPathsKey),
              let list = try? JSONDecoder().decode([WatchPath].self, from: data) else {
            return []
        }
        return list
    }

    private static func saveWatchPaths(_ list: [WatchPath]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        Preferences.defaults.set(data, forKey: watchPathsKey)
    }

    private func applyAppearance() {
        switch appearance {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func applyOnLaunch() {
        applyAppearance()
    }
}
