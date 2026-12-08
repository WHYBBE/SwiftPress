import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = DMGViewModel()
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var watchManager = WatchManager.shared

    private enum Tab: Hashable {
        case create
        case watched
    }

    @State private var selectedTab: Tab = .create
    /// 拖拽文件悬停时高亮拖放区域。
    @State private var isDropTargeted = false
    /// 高级设置的展开状态，默认折叠并持久化。
    @AppStorage("advanced_settings_expanded", store: Preferences.defaults) private var advancedExpanded = false

    var body: some View {
        Group {
            switch selectedTab {
            case .create:
                createTab
            case .watched:
                watchedTab
            }
        }
        .frame(minWidth: 500, minHeight: 440)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $selectedTab) {
                    Text(L10n.tr("tab.create")).tag(Tab.create)
                    Text(L10n.tr("tab.watched")).tag(Tab.watched)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                // 语言切换后文字长度变化，强制重建以重新布局，避免选中指示块错位/文字被裁
                .id(settings.language)
            }
            ToolbarItem(placement: .primaryAction) {
                SettingsButton()
            }
        }
        .background(WindowDragConfigurator())
        .preferredColorScheme(settings.resolvedColorScheme)
        .onAppear {
            watchManager.sync(with: settings.watchPaths)
        }
        .onChange(of: settings.watchPaths) { _, newValue in
            watchManager.sync(with: newValue)
        }
        .onChange(of: settings.filenameDecorationSignature) { _, _ in
            viewModel.refreshDefaultOutput()
        }
        .alert(L10n.tr("alert.success"), isPresented: $viewModel.showSuccess) {
            Button(L10n.tr("alert.showInFinder")) {
                if let url = viewModel.lastOutputURL {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
            Button(L10n.tr("alert.ok")) {}
        } message: {
            Text(L10n.tr("alert.success.msg", viewModel.lastOutputURL?.lastPathComponent ?? "")
                + (viewModel.warningMessage.map { "\n\n" + $0 } ?? ""))
        }
        .alert(L10n.tr("alert.error"), isPresented: .init(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button(L10n.tr("alert.ok")) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - 制作（默认功能）

    private var createTab: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text(L10n.tr("app.title"))
                        .font(.title)
                        .fontWeight(.bold)

                    Text(L10n.tr("app.subtitle"))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                VStack(spacing: 12) {
                    if let appURL = viewModel.appURL {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                                    .resizable()
                                    .frame(width: 56, height: 56)
                                    .id(viewModel.appRefreshCount)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(appURL.deletingPathExtension().lastPathComponent)
                                            .font(.headline)
                                        if settings.architectureDetectionEnabled,
                                           let architecture = viewModel.architecture {
                                            ArchitectureBadge(
                                                architecture: architecture,
                                                label: settings.architectureDisplayLabel(for: architecture)
                                            )
                                        }
                                    }
                                    Text(appURL.path)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Button {
                                    viewModel.refreshSelectedApp()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(viewModel.isCreating)
                                .help(L10n.tr("drop.refresh"))
                                .accessibilityLabel(L10n.tr("drop.refresh"))

                                Button {
                                    viewModel.clearApp()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(viewModel.isCreating)
                                .help(L10n.tr("drop.clear"))
                                .accessibilityLabel(L10n.tr("drop.clear"))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 32)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(
                                    isDropTargeted ? Color.accentColor : Color(nsColor: .separatorColor),
                                    lineWidth: isDropTargeted ? 2 : 1
                                )
                        )
                        .animation(.easeInOut(duration: 0.15), value: isDropTargeted)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 36))
                                .foregroundColor(.secondary)
                            Text(L10n.tr("drop.hint"))
                                .font(.headline)
                                .foregroundColor(.secondary)
                            Button(L10n.tr("drop.browse")) {
                                viewModel.chooseApp()
                            }
                            .disabled(viewModel.isCreating)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(
                                    isDropTargeted ? Color.accentColor : Color(nsColor: .separatorColor),
                                    style: StrokeStyle(lineWidth: isDropTargeted ? 2.5 : 1.5, dash: [8])
                                )
                        )
                        .animation(.easeInOut(duration: 0.15), value: isDropTargeted)
                    }
                }
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    guard !viewModel.isCreating, let provider = providers.first else { return false }
                    provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { data, _ in
                        guard let data = data as? Data,
                              let url = URL(dataRepresentation: data, relativeTo: nil),
                              AppBundle.isValid(at: url) else { return }
                        Task { @MainActor in
                            viewModel.setApp(url)
                        }
                    }
                    return true
                }

                if viewModel.appURL != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.tr("output.label"))
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Text(viewModel.outputURL?.lastPathComponent ?? viewModel.defaultOutputName)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button(L10n.tr("output.change")) {
                                viewModel.chooseOutput()
                            }
                            .disabled(viewModel.isCreating)
                        }
                        Text(viewModel.outputURL?.deletingLastPathComponent().path ?? "")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                }

                advancedSettings
                    .disabled(viewModel.isCreating)

                if viewModel.isCreating {
                    HStack(spacing: 12) {
                        ProgressView(value: viewModel.progress) {
                            Text(viewModel.statusMessage)
                        }
                        Button(L10n.tr("btn.cancel")) {
                            viewModel.cancelCreation()
                        }
                    }
                    .padding(.horizontal)
                }

                Button {
                    viewModel.createDMG()
                } label: {
                    Label(L10n.tr("btn.create"), systemImage: "opticaldiscdrive")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(viewModel.appURL == nil || viewModel.isCreating)
                .padding(.horizontal)
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
    }

    private var advancedSettings: some View {
        DisclosureGroup(isExpanded: $advancedExpanded) {
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.tr("advanced.group.appearance"))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                HStack(spacing: 8) {
                    Text(L10n.tr("settings.dmgIcon.title"))
                    Spacer()
                    Picker("", selection: $settings.dmgIconPreset) {
                        ForEach(DMGIconPreset.allCases, id: \.self) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 130)

                    Button {
                        settings.dmgIconPreset = .medium
                        settings.dmgIconSize = DMGIconPreferences.defaultSize
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("advanced.reset"))
                    .accessibilityLabel(L10n.tr("advanced.reset"))

                    Button {
                        settings.dmgIconPreset = .unset
                    } label: {
                        Image(systemName: "nosign")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("advanced.unset"))
                    .accessibilityLabel(L10n.tr("advanced.unset"))
                    .disabled(settings.dmgIconPreset == .unset)
                }

                if settings.dmgIconPreset == .custom {
                    Stepper(value: $settings.dmgIconSize, in: DMGIconPreferences.sizeRange) {
                        Text("\(L10n.tr("settings.dmgIcon.size")): \(settings.dmgIconSize)")
                            .monospacedDigit()
                    }
                    .font(.callout)
                }

                HStack(spacing: 8) {
                    Text(L10n.tr("settings.dmgWindow.title"))
                    Spacer()
                    Picker("", selection: $settings.dmgWindowPreset) {
                        ForEach(DMGWindowPreset.allCases, id: \.self) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 170)

                    Button {
                        settings.dmgWindowPreset = .medium
                        settings.dmgWindowWidth = DMGWindowPreferences.defaultWidth
                        settings.dmgWindowHeight = DMGWindowPreferences.defaultHeight
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("advanced.reset"))
                    .accessibilityLabel(L10n.tr("advanced.reset"))

                    Button {
                        settings.dmgWindowPreset = .unset
                    } label: {
                        Image(systemName: "nosign")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("advanced.unset"))
                    .accessibilityLabel(L10n.tr("advanced.unset"))
                    .disabled(settings.dmgWindowPreset == .unset)
                }

                if settings.dmgWindowPreset == .custom {
                    HStack(spacing: 16) {
                        Stepper(value: $settings.dmgWindowWidth, in: DMGWindowPreferences.widthRange) {
                            Text("\(L10n.tr("settings.dmgWindow.width")): \(settings.dmgWindowWidth)")
                                .monospacedDigit()
                        }
                        Stepper(value: $settings.dmgWindowHeight, in: DMGWindowPreferences.heightRange) {
                            Text("\(L10n.tr("settings.dmgWindow.height")): \(settings.dmgWindowHeight)")
                                .monospacedDigit()
                        }
                    }
                    .font(.callout)
                }

                Divider()

                HStack(spacing: 8) {
                    Text(L10n.tr("advanced.group.filename"))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)

                    Toggle("", isOn: $settings.includeFilenameDetails)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .help(L10n.tr("advanced.filename.customize"))
                        .accessibilityLabel(L10n.tr("advanced.filename.customize"))

                    Spacer()
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 16) {
                        Text(L10n.tr("advanced.filename.versionDate"))

                        Spacer()

                        Toggle(
                            L10n.tr("advanced.filename.version"),
                            isOn: $settings.includeVersionInFilename
                        )
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                        Toggle(
                            L10n.tr("advanced.filename.date"),
                            isOn: $settings.includeDateInFilename
                        )
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    }

                    HStack(spacing: 8) {
                        Text(L10n.tr("advanced.filename.macAffix"))
                        Text(settings.macAffix.rawValue)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(.secondary)

                        Spacer()

                        Toggle(L10n.tr("advanced.arch.useInFilename"), isOn: $settings.includeMacAffix)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    if settings.architectureDetectionEnabled {
                        HStack(spacing: 8) {
                            Text(L10n.tr("advanced.arch.title"))
                            if let architecture = viewModel.architecture {
                                ArchitectureBadge(
                                    architecture: architecture,
                                    label: settings.architectureDisplayLabel(for: architecture),
                                    compact: false
                                )
                            } else if viewModel.appURL == nil {
                                Text(L10n.tr("advanced.arch.noApp"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                Text(L10n.tr("settings.arch.unknown"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle(
                                L10n.tr("advanced.arch.useInFilename"),
                                isOn: $settings.includeArchitectureInFilename
                            )
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .disabled(!settings.textDecorationEnabled)
                        }

                        if !settings.textDecorationEnabled {
                            Text(L10n.tr("advanced.arch.decorationOff"))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .disabled(!settings.includeFilenameDetails)

                if !settings.includeFilenameDetails {
                    Text(L10n.tr("advanced.filename.onlyAppName"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.top, 10)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .foregroundColor(.secondary)
                Text(L10n.tr("advanced.title"))
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                Image(systemName: "info.circle")
                    .foregroundColor(.secondary)
                    .help(L10n.tr("advanced.hint"))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
    }

    // MARK: - 监听发现

    private var watchedTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "eye")
                    .foregroundColor(.secondary)
                Text(L10n.tr("watch.title"))
                    .font(.headline)
                Spacer()
                if watchManager.isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
                Text("\(watchManager.discovered.count)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if watchManager.monitoredCount > 0 {
                    Text(L10n.tr("watch.monitoring", watchManager.monitoredCount))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if watchManager.eventCount > 0 {
                    Text(L10n.tr("watch.events", watchManager.eventCount))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Button {
                    watchManager.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help(L10n.tr("watch.refresh"))
                .accessibilityLabel(L10n.tr("watch.refresh"))
            }

            if watchManager.discovered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text(L10n.tr("watch.empty"))
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text(watchManager.monitoredCount == 0
                         ? L10n.tr("watch.empty.hint")
                         : L10n.tr("watch.empty.monitoring", watchManager.monitoredCount))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if watchManager.monitoredCount > 0 {
                        VStack(spacing: 3) {
                            ForEach(watchManager.monitoredPaths, id: \.self) { path in
                                HStack(spacing: 4) {
                                    Image(systemName: watchManager.unreadablePaths.contains(path)
                                          ? "exclamationmark.triangle.fill"
                                          : "folder")
                                        .font(.caption2)
                                        .foregroundColor(watchManager.unreadablePaths.contains(path) ? .orange : .secondary)
                                    Text(path)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(watchManager.discovered) { item in
                            watchedRow(item)
                        }
                    }
                }
            }
        }
        .padding()
    }

    private func watchedRow(_ item: DiscoveredApp) -> some View {
        let isPending = watchManager.pendingValidationPaths.contains(item.id)
        let isInvalid = !item.isApplication && !isPending

        return HStack(spacing: 8) {
            Button {
                watchManager.select(item.id)
                viewModel.setApp(item.url)
                selectedTab = .create
            } label: {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                        .resizable()
                        .frame(width: 32, height: 32)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.name)
                                .font(.headline)
                                .lineLimit(1)
                            if !item.version.isEmpty {
                                Text("v\(item.version)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if settings.architectureDetectionEnabled,
                               let architecture = item.architecture {
                                ArchitectureBadge(
                                    architecture: architecture,
                                    label: settings.architectureDisplayLabel(for: architecture)
                                )
                            }
                            if watchManager.newIDs.contains(item.id) {
                                Text(L10n.tr("watch.new"))
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.accentColor))
                            }
                        }
                        Text(item.url.path)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isCreating || !item.isApplication || isPending)
            .frame(maxWidth: .infinity, alignment: .leading)

            if isPending {
                HStack(spacing: 4) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(L10n.tr("watch.checking"))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            } else if isInvalid {
                HStack(spacing: 4) {
                    Text(L10n.tr("watch.notApp"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))

                    Button {
                        watchManager.refreshItem(item.id)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(.orange)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isCreating)
                    .help(L10n.tr("watch.rescanItem"))
                    .accessibilityLabel(L10n.tr("watch.rescanItem"))
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(watchManager.selectedID == item.id
                      ? Color.accentColor.opacity(0.22)
                      : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

/// 架构标签（Intel / Apple Silicon / Universal）。
private struct ArchitectureBadge: View {
    let architecture: AppArchitecture
    let label: String
    var compact: Bool = true

    var body: some View {
        Text(label)
            .font(.system(size: compact ? 9 : 10, weight: .semibold, design: .monospaced))
            .foregroundColor(tint)
            .padding(.horizontal, compact ? 5 : 6)
            .padding(.vertical, compact ? 1 : 2)
            .background(Capsule().fill(tint.opacity(0.15)))
            .help(label)
    }

    private var tint: Color {
        switch architecture {
        case .intel: return .blue
        case .appleSilicon: return .green
        case .universal: return .purple
        }
    }
}

/// 打开设置窗口的按钮：与菜单栏“设置…”（⌘,）功能一致。
struct SettingsButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: "settings")
        } label: {
            Image(systemName: "gearshape")
        }
        .help(L10n.tr("btn.settings"))
        .accessibilityLabel(L10n.tr("btn.settings"))
    }
}

/// 允许按住窗口背景（含页签栏等非控件区域）拖动窗口。
private struct WindowDragConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { view.window?.isMovableByWindowBackground = true }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { nsView.window?.isMovableByWindowBackground = true }
    }
}