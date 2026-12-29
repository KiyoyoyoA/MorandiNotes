import AppKit
import SwiftUI

/// 无边框浮动设置面板，支持 Esc 关闭与文本编辑快捷键
final class TranslationSettingsPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

/// AI 翻译设置独立浮动窗口控制器
@MainActor
final class TranslationSettingsWindowController: NSObject, NSWindowDelegate {
    let panel: TranslationSettingsPanel
    private let store: NotesStore
    private var localKeyMonitor: Any?

    private let contentSize = NSSize(width: 432, height: 416)
    static let shadowInset: CGFloat = 8
    private var panelSize: NSSize {
        NSSize(
            width: contentSize.width + Self.shadowInset * 2,
            height: contentSize.height + Self.shadowInset * 2
        )
    }

    init(store: NotesStore) {
        self.store = store
        let totalSize = NSSize(
            width: contentSize.width + Self.shadowInset * 2,
            height: contentSize.height + Self.shadowInset * 2
        )
        let panel = TranslationSettingsPanel(
            contentRect: NSRect(origin: .zero, size: totalSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.collectionBehavior = [.moveToActiveSpace, .transient]
        panel.minSize = totalSize
        panel.maxSize = totalSize

        self.panel = panel
        super.init()

        panel.delegate = self
        panel.onEscapePressed = { [weak self] in
            self?.close()
        }

        let rootView = TranslationSettingsView(
            store: store,
            onClose: { [weak self] in
                self?.close()
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: panelSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
    }

    deinit {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func show() {
        positionCentered()
        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        removeKeyMonitor()
        panel.orderOut(nil)
    }

    private func positionCentered() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else { return }
        let size = panel.frame.size
        let origin = NSPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.midY - size.height / 2
        )
        panel.setFrameOrigin(origin)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible, event.keyCode == 53 else { return event }
            self.close()
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}

private enum SettingsFocusField: Hashable {
    case apiKey
    case baseURL
    case model
}

private enum ConnectionTestState: Equatable {
    case idle
    case testing
    case success(latencyMs: Int, preview: String)
    case failure(String)
}

struct TranslationSettingsView: View {
    @ObservedObject var store: NotesStore
    var onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedProvider: AITranslationProvider
    @State private var baseURLText: String
    @State private var modelText: String
    @State private var apiKeyText: String
    @State private var showAPIKeyPlaintext: Bool = false
    @State private var testState: ConnectionTestState = .idle
    @State private var testGeneration: Int = 0
    @State private var pendingKeySave: DispatchWorkItem?
    @FocusState private var focusedField: SettingsFocusField?

    private let palette: MorandiPalette = .oatCream

    init(store: NotesStore, onClose: @escaping () -> Void) {
        self.store = store
        self.onClose = onClose
        let config = store.settings.aiTranslation
        let provider = config.activeProvider
        _selectedProvider = State(initialValue: provider)
        _baseURLText = State(initialValue: config.baseURL(for: provider))
        _modelText = State(initialValue: config.model(for: provider))
        _apiKeyText = State(initialValue: TranslationKeychainStore.loadAPIKey(for: provider) ?? "")
    }

    private var isDark: Bool { colorScheme == .dark }
    private var primaryText: Color { palette.textColor(isDark: isDark) }
    private var secondaryText: Color { palette.secondaryTextColor(isDark: isDark) }
    private var accentColor: Color { MorandiPalette.mistBlue.accentColor(isDark: isDark) }
    private var roseAccent: Color { MorandiPalette.dustyRose.accentColor(isDark: isDark) }
    private var successColor: Color { MorandiPalette.sageGreen.accentColor(isDark: isDark) }
    private var buttonForeground: Color { isDark ? Color(red: 0.11, green: 0.16, blue: 0.21) : .white }
    private var isTesting: Bool { testState == .testing }

    var body: some View {
        ZStack {
            MorandiGlassBackground(
                palette: palette,
                opacityLevel: isDark ? 0.50 : 0.52,
                cornerRadius: 22,
                showLightOuterHairline: true,
                preset: .noteLuminous
            )

            VStack(spacing: 0) {
                headerBar

                VStack(alignment: .leading, spacing: 11) {
                    aiToggleRow
                    providerSegments
                    apiKeySection
                    labeledSingleLineField(
                        label: "接口地址",
                        placeholder: "https://api.example.com/v1",
                        text: baseURLBinding,
                        field: .baseURL
                    )
                    VStack(alignment: .leading, spacing: 6) {
                        labeledSingleLineField(
                            label: "模型名称",
                            placeholder: "如 gemini-3.5-flash-lite / deepseek-flash",
                            text: modelBinding,
                            field: .model
                        )
                        recommendedModelsRow
                    }
                    fallbackToggleRow

                    Spacer(minLength: 4)

                    bottomBar
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 14)
            }
        }
        .frame(width: 432, height: 416)
        .padding(TranslationSettingsWindowController.shadowInset)
        .onAppear {
            loadDraft(for: selectedProvider)
        }
        .onChange(of: focusedField) { oldValue, newValue in
            if oldValue == .apiKey && newValue != .apiKey {
                persistAPIKeyNow()
            }
        }
        .onDisappear {
            persistAPIKeyNow()
            showAPIKeyPlaintext = false
        }
    }

    // MARK: - 顶栏（整条可拖动）

    private var headerBar: some View {
        ZStack {
            WindowDragArea(showHandCursor: true)

            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(accentColor.opacity(isDark ? 0.24 : 0.16))
                        .frame(width: 22, height: 22)
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accentColor)
                }

                Text("AI 翻译设置")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(primaryText)

                statusCapsule

                Spacer(minLength: 4)
            }
            .allowsHitTesting(false)
            .padding(.leading, 14)

            HStack {
                Spacer()
                Button {
                    persistAPIKeyNow()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(secondaryText)
                        .frame(width: 25, height: 25)
                        .background(surfaceFill(strong: false))
                        .clipShape(Circle())
                        .overlay(
                            Circle().strokeBorder(hairlineBorderColor, lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .help("关闭（Esc）")
            }
            .padding(.trailing, 12)
        }
        .frame(height: 46)
    }

    private var statusCapsule: some View {
        let enabled = store.settings.aiTranslation.enabled
        let hasKey = !apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasModel = !modelText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let text: String
        let tint: Color
        if !enabled {
            text = "未启用"
            tint = secondaryText
        } else if hasKey && hasModel {
            text = "已启用"
            tint = accentColor
        } else {
            text = "待补全"
            tint = roseAccent
        }

        return Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(tint.opacity(isDark ? 0.22 : 0.13))
            )
            .overlay(
                Capsule().strokeBorder(tint.opacity(0.24), lineWidth: 0.75)
            )
    }

    // MARK: - 开关行

    private var aiToggleRow: some View {
        switchRow(
            title: "启用 AI 大模型翻译",
            isOn: store.settings.aiTranslation.enabled
        ) {
            store.settings.aiTranslation.enabled.toggle()
            if store.settings.aiTranslation.enabled {
                store.updateAIKeyPresence(!apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, for: selectedProvider)
            }
            store.saveImmediately()
            invalidateTestFeedback()
        }
    }

    private var fallbackToggleRow: some View {
        switchRow(
            title: "AI 临时异常时自动切免费在线",
            isOn: store.settings.aiTranslation.fallbackToFreeOnline
        ) {
            store.settings.aiTranslation.fallbackToFreeOnline.toggle()
            store.saveImmediately()
        }
    }

    private func switchRow(title: String, isOn: Bool, onToggle: @escaping () -> Void) -> some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(primaryText.opacity(0.94))
                Spacer(minLength: 4)
                MorandiCapsuleToggle(
                    isOn: isOn,
                    accentColor: accentColor,
                    offFill: surfaceFill(strong: true),
                    borderColor: hairlineBorderColor
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOn ? "点击关闭" : "点击开启")
    }

    // MARK: - 预设分段与输入区

    private var providerSegments: some View {
        HStack(spacing: 4) {
            ForEach(AITranslationProvider.allCases) { provider in
                let isSelected = selectedProvider == provider
                Button {
                    selectProvider(provider)
                } label: {
                    Text(provider.displayName)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? accentColor : secondaryText.opacity(0.95))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6.5)
                        .background(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .fill(isSelected ? accentColor.opacity(isDark ? 0.24 : 0.15) : surfaceFill(strong: false))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .strokeBorder(
                                    isSelected ? accentColor.opacity(0.38) : hairlineBorderColor,
                                    lineWidth: 0.75
                                )
                        )
                }
                .buttonStyle(.plain)
                .help("切换到 \(provider.displayName)")
            }
        }
    }

    private var apiKeySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("API Key")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(secondaryText.opacity(0.9))
                Spacer()
                Text("仅存 macOS 钥匙串")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(secondaryText.opacity(0.68))
            }
            .padding(.horizontal, 2)

            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(secondaryText.opacity(0.75))

                ZStack(alignment: .leading) {
                    if apiKeyText.isEmpty {
                        Text(selectedProvider.apiKeyPlaceholder)
                            .font(.system(size: 12, weight: .regular, design: .rounded))
                            .foregroundStyle(secondaryText.opacity(0.55))
                            .allowsHitTesting(false)
                    }
                    Group {
                        if showAPIKeyPlaintext {
                            TextField("", text: apiKeyBinding)
                        } else {
                            SecureField("", text: apiKeyBinding)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundStyle(primaryText)
                    .focused($focusedField, equals: .apiKey)
                    .onSubmit {
                        persistAPIKeyNow()
                    }
                }

                Button {
                    showAPIKeyPlaintext.toggle()
                } label: {
                    Image(systemName: showAPIKeyPlaintext ? "eye.slash" : "eye")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(secondaryText.opacity(showAPIKeyPlaintext ? 0.95 : 0.75))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(showAPIKeyPlaintext ? "隐藏 API Key" : "显示 API Key")

                if !apiKeyText.isEmpty {
                    Button {
                        clearAPIKey()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(secondaryText.opacity(0.7))
                            .frame(width: 20, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("清除此预设的 API Key")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(surfaceFill(strong: true))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(hairlineBorderColor, lineWidth: 0.75)
            )
        }
    }

    private func labeledSingleLineField(
        label: String,
        placeholder: String,
        text: Binding<String>,
        field: SettingsFocusField
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(secondaryText.opacity(0.9))
                .padding(.leading, 2)

            ZStack(alignment: .leading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 12, weight: .regular, design: .rounded))
                        .foregroundStyle(secondaryText.opacity(0.55))
                        .allowsHitTesting(false)
                }
                TextField("", text: text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundStyle(primaryText)
                    .focused($focusedField, equals: field)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(surfaceFill(strong: true))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(hairlineBorderColor, lineWidth: 0.75)
            )
        }
    }

    @ViewBuilder
    private var recommendedModelsRow: some View {
        let models = selectedProvider.recommendedModels
        if !models.isEmpty {
            HStack(spacing: 6) {
                ForEach(models, id: \.modelID) { preset in
                    let isSelected = modelText.trimmingCharacters(in: .whitespacesAndNewlines) == preset.modelID
                    Button {
                        modelBinding.wrappedValue = preset.modelID
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                            .foregroundStyle(isSelected ? accentColor : secondaryText.opacity(0.92))
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule().fill(
                                    isSelected
                                        ? accentColor.opacity(isDark ? 0.24 : 0.16)
                                        : surfaceFill(strong: false)
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isSelected ? accentColor.opacity(0.42) : hairlineBorderColor,
                                    lineWidth: 0.75
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .help("填入模型：\(preset.modelID)")
                }
                Spacer(minLength: 0)
            }
            .frame(height: 24)
        } else {
            Text("支持任意 OpenAI 兼容接口与模型名称")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(secondaryText.opacity(0.68))
                .padding(.leading, 2)
                .frame(height: 24, alignment: .leading)
        }
    }

    // MARK: - 底栏

    private var bottomBar: some View {
        HStack(spacing: 10) {
            testFeedbackView
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                runConnectionTest()
            } label: {
                Text(isTesting ? "测试中…" : "测试连接")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(isTesting ? secondaryText : buttonForeground)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(
                        Capsule()
                            .fill(isTesting ? surfaceFill(strong: true) : accentColor)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isTesting ? hairlineBorderColor : accentColor.opacity(0.35),
                                lineWidth: 0.75
                            )
                    )
                    .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
            .disabled(isTesting)
            .fixedSize(horizontal: true, vertical: false)
            .help("使用当前接口地址、模型与 API Key 测试连接")
        }
    }

    @ViewBuilder
    private var testFeedbackView: some View {
        switch testState {
        case .idle:
            Text("填写后可测试连接")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(secondaryText.opacity(0.62))
                .lineLimit(1)
        case .testing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在测试连接…")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(secondaryText)
                    .lineLimit(1)
            }
        case .success(let latencyMs, let preview):
            HStack(spacing: 6) {
                Circle()
                    .fill(successColor)
                    .frame(width: 7, height: 7)
                Text("连接正常 · \(latencyMs)ms")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(primaryText.opacity(0.88))
                    .lineLimit(1)
            }
            .help(preview.isEmpty ? "连接正常" : "测试译文：\(preview)")
        case .failure(let reason):
            HStack(spacing: 6) {
                Circle()
                    .fill(roseAccent)
                    .frame(width: 7, height: 7)
                Text(reason)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(roseAccent)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .help(reason)
        }
    }

    // MARK: - 绑定与持久化

    private var baseURLBinding: Binding<String> {
        Binding(
            get: { baseURLText },
            set: { newValue in
                baseURLText = newValue
                var config = store.settings.aiTranslation
                config.setBaseURL(newValue, for: selectedProvider)
                if store.settings.aiTranslation != config {
                    store.settings.aiTranslation = config
                    store.scheduleSave()
                }
                invalidateTestFeedback()
            }
        )
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { modelText },
            set: { newValue in
                modelText = newValue
                var config = store.settings.aiTranslation
                config.setModel(newValue, for: selectedProvider)
                if store.settings.aiTranslation != config {
                    store.settings.aiTranslation = config
                    store.scheduleSave()
                }
                invalidateTestFeedback()
            }
        )
    }

    private var apiKeyBinding: Binding<String> {
        Binding(
            get: { apiKeyText },
            set: { newValue in
                apiKeyText = newValue
                scheduleAPIKeySave(newValue)
                invalidateTestFeedback()
            }
        )
    }

    private func selectProvider(_ provider: AITranslationProvider) {
        guard provider != selectedProvider else { return }
        commitCurrentDraft(saveSettingsImmediately: false)
        testGeneration &+= 1
        testState = .idle
        focusedField = nil
        selectedProvider = provider
        store.settings.aiTranslation.activeProvider = provider
        store.saveImmediately()
        loadDraft(for: provider)
        showAPIKeyPlaintext = false
    }

    private func loadDraft(for provider: AITranslationProvider) {
        let config = store.settings.aiTranslation
        baseURLText = config.baseURL(for: provider)
        modelText = config.model(for: provider)
        let loaded = TranslationKeychainStore.loadAPIKey(for: provider) ?? ""
        apiKeyText = loaded
        store.updateAIKeyPresence(!loaded.isEmpty, for: provider)
    }

    private func commitCurrentDraft(saveSettingsImmediately: Bool) {
        var config = store.settings.aiTranslation
        config.setBaseURL(baseURLText, for: selectedProvider)
        config.setModel(modelText, for: selectedProvider)
        if store.settings.aiTranslation != config {
            store.settings.aiTranslation = config
        }
        if saveSettingsImmediately {
            store.saveImmediately()
        } else {
            store.scheduleSave()
        }
        pendingKeySave?.cancel()
        pendingKeySave = nil
        saveKeychainWithFeedback(apiKeyText, for: selectedProvider)
    }

    private func scheduleAPIKeySave(_ value: String) {
        pendingKeySave?.cancel()
        let provider = selectedProvider
        let item = DispatchWorkItem { [store] in
            Task { @MainActor in
                do {
                    try TranslationKeychainStore.saveAPIKey(value, for: provider)
                    store.updateAIKeyPresence(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, for: provider)
                } catch {
                    testState = .failure(error.localizedDescription)
                }
            }
        }
        pendingKeySave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    private func persistAPIKeyNow() {
        pendingKeySave?.cancel()
        pendingKeySave = nil
        saveKeychainWithFeedback(apiKeyText, for: selectedProvider)
    }

    private func saveKeychainWithFeedback(_ value: String, for provider: AITranslationProvider) {
        do {
            try TranslationKeychainStore.saveAPIKey(value, for: provider)
            store.updateAIKeyPresence(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, for: provider)
        } catch {
            testState = .failure(error.localizedDescription)
        }
    }

    private func clearAPIKey() {
        pendingKeySave?.cancel()
        pendingKeySave = nil
        apiKeyText = ""
        TranslationKeychainStore.deleteAPIKey(for: selectedProvider)
        store.updateAIKeyPresence(false, for: selectedProvider)
        invalidateTestFeedback()
    }

    private func invalidateTestFeedback() {
        testGeneration &+= 1
        if testState != .idle {
            testState = .idle
        }
    }

    private func runConnectionTest() {
        guard !isTesting else { return }
        commitCurrentDraft(saveSettingsImmediately: true)

        let baseURL = store.settings.aiTranslation.baseURL(for: selectedProvider)
        let model = store.settings.aiTranslation.model(for: selectedProvider)
        let key = apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let providerAtStart = selectedProvider

        testGeneration &+= 1
        let generation = testGeneration
        testState = .testing

        Task { @MainActor in
            do {
                let result = try await TranslationService.shared.testAIConnection(
                    baseURL: baseURL,
                    model: model,
                    apiKey: key
                )
                guard testGeneration == generation, selectedProvider == providerAtStart else { return }
                testState = .success(latencyMs: result.latencyMs, preview: result.preview)
            } catch is CancellationError {
                return
            } catch {
                guard testGeneration == generation, selectedProvider == providerAtStart else { return }
                let message = (error as? LocalizedError)?.errorDescription ?? "连接失败，请检查配置"
                testState = .failure(message)
            }
        }
    }

    // MARK: - 视觉辅助

    private func surfaceFill(strong: Bool) -> Color {
        if isDark {
            return Color.white.opacity(strong ? 0.08 : 0.055)
        } else {
            return Color.white.opacity(strong ? 0.44 : 0.30)
        }
    }

    private var hairlineBorderColor: Color {
        Color.white.opacity(isDark ? 0.12 : 0.56)
    }
}

private struct MorandiCapsuleToggle: View {
    let isOn: Bool
    let accentColor: Color
    let offFill: Color
    let borderColor: Color

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? accentColor : offFill)
                .frame(width: 30, height: 17)
                .overlay(
                    Capsule()
                        .strokeBorder(isOn ? accentColor.opacity(0.35) : borderColor, lineWidth: 0.75)
                )
            Circle()
                .fill(Color.white)
                .frame(width: 13, height: 13)
                .shadow(color: Color.black.opacity(0.22), radius: 1.5, y: 0.5)
                .padding(2)
        }
        .frame(width: 30, height: 17)
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}
