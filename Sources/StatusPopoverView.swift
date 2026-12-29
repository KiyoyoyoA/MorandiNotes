import AppKit
import AVFoundation
import NaturalLanguage
import SwiftUI

// MARK: - 菜单栏磨砂弹窗控制器

/// 自定义无边框浮动面板，支持 Esc 收起与标准编辑快捷键
final class StatusPopoverPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

/// 菜单栏图标左键弹窗控制器（锚定在状态栏图标正下方，支持图钉固定、点击外部与 Esc 自动收起）
@MainActor
final class StatusPanelController: NSObject, NSWindowDelegate {
    let panel: StatusPopoverPanel
    private let viewModel: StatusPopoverViewModel
    private let store: NotesStore
    private let clipboard: ClipboardManager
    private let menuProvider: () -> NSMenu

    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var isContextMenuOpen = false
    private var lastDismissedAt: Date?
    private var lastExternalApp: NSRunningApplication?
    private weak var lastInternalWindow: NSWindow?
    private var wasInternalAppActiveBeforeShow: Bool = false
    private nonisolated(unsafe) var workspaceActivationObserver: NSObjectProtocol?

    private var isPinned: Bool = false {
        didSet {
            viewModel.isPinned = isPinned
        }
    }
    private var hasUserDraggedWhilePinned: Bool = false

    private let contentSize = NSSize(width: 396, height: 572)
    static let shadowInset: CGFloat = 8
    private var panelSize: NSSize {
        NSSize(
            width: contentSize.width + Self.shadowInset * 2,
            height: contentSize.height + Self.shadowInset * 2
        )
    }

    init(
        store: NotesStore,
        clipboard: ClipboardManager,
        menuProvider: @escaping () -> NSMenu
    ) {
        self.store = store
        self.clipboard = clipboard
        self.menuProvider = menuProvider
        self.viewModel = StatusPopoverViewModel(store: store, clipboard: clipboard)

        let totalSize = NSSize(
            width: contentSize.width + Self.shadowInset * 2,
            height: contentSize.height + Self.shadowInset * 2
        )

        let panel = StatusPopoverPanel(
            contentRect: NSRect(origin: .zero, size: totalSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // 关掉 macOS 默认灰黑重阴影，改由视图内轻柔空气感阴影绘制并保留光学高光安全边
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
            guard let self, !self.isPinned else { return }
            self.hide(recordDismissTime: false)
        }

        let rootView = StatusPopoverView(
            viewModel: viewModel,
            store: store,
            clipboard: clipboard,
            onTogglePin: { [weak self] in
                self?.togglePinned()
            },
            onDraggedWhilePinned: { [weak self] in
                self?.hasUserDraggedWhilePinned = true
            },
            onRequestNewNote: { [weak self] title, content, palette in
                self?.createAndOpenNote(title: title, content: content, palette: palette)
            },
            onRequestMoreMenu: { [weak self] anchorRectInWindow in
                self?.showMoreMenu(from: anchorRectInWindow)
            },
            onRequestSourceLanguageMenu: { [weak self] anchorRectInWindow in
                self?.showLanguageMenu(isSource: true, from: anchorRectInWindow)
            },
            onRequestTargetLanguageMenu: { [weak self] anchorRectInWindow in
                self?.showLanguageMenu(isSource: false, from: anchorRectInWindow)
            },
            onRequestDismiss: { [weak self] in
                guard let self, !self.isPinned else { return }
                self.hide(recordDismissTime: false)
            },
            onRequestTranslationSettings: {
                AppDelegate.shared?.openTranslationSettings()
            },
            onSelectClipboardEntry: { [weak self] entry in
                self?.handleSelectClipboardEntry(entry)
            },
            onToggleAutoPaste: { [weak self] enabled in
                self?.handleToggleAutoPaste(enabled)
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: panelSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        // 持续追踪最近一个非本 App 的活跃应用，保证图钉固定状态下也能准确贴回光标处
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            self.lastExternalApp = front
        }
        self.workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let myBundleID = Bundle.main.bundleIdentifier
            Task { @MainActor in
                if app.bundleIdentifier != myBundleID {
                    self?.lastExternalApp = app
                }
            }
        }
    }

    deinit {
        if let observer = workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if panel.isVisible {
            hide(recordDismissTime: false)
            return
        }
        // 若刚刚因为点击状态栏图标导致面板失焦收起，则本次点击视为收起动作，不立即重开
        if let dismissedAt = lastDismissedAt, Date().timeIntervalSince(dismissedAt) < 0.25 {
            lastDismissedAt = nil
            return
        }
        show(relativeTo: button)
    }

    func show(relativeTo button: NSStatusBarButton) {
        // 在激活本 App 之前，记录此前拥有光标焦点的应用或便签窗口
        let currentFront = NSWorkspace.shared.frontmostApplication
        if let currentFront, currentFront.bundleIdentifier != Bundle.main.bundleIdentifier {
            lastExternalApp = currentFront
            wasInternalAppActiveBeforeShow = false
            lastInternalWindow = nil
        } else {
            wasInternalAppActiveBeforeShow = true
            if let keyWin = NSApp.keyWindow, keyWin !== panel {
                lastInternalWindow = keyWin
            }
        }

        lastDismissedAt = nil
        isPinned = false
        hasUserDraggedWhilePinned = false
        viewModel.now = Date()
        positionPanel(relativeTo: button)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installMonitors()

        // 延迟一帧请求输入框焦点，确保弹窗已完全成为 keyWindow，可立即 ⌘V 粘贴
        DispatchQueue.main.async { [weak self] in
            self?.viewModel.requestInputFocus()
        }
    }

    func hide(recordDismissTime: Bool = true) {
        removeMonitors()
        isPinned = false
        hasUserDraggedWhilePinned = false
        if panel.isVisible {
            panel.orderOut(nil)
            if recordDismissTime {
                lastDismissedAt = Date()
            }
        }
        viewModel.resetTransientUI()
    }

    func dismissIfUnpinned() {
        guard !isPinned else { return }
        hide(recordDismissTime: false)
    }

    private func togglePinned() {
        isPinned.toggle()
    }

    private func handleToggleAutoPaste(_ enabled: Bool) {
        store.settings.clipboardAutoPaste = enabled
        store.saveImmediately()

        if enabled {
            if AutoPasteHelper.isAccessibilityTrusted {
                viewModel.showTopHint("已开启默认粘贴")
            } else {
                viewModel.showTopHint("请在辅助功能中勾选本应用")
                AutoPasteHelper.requestAccessibilityPermission()
            }
        } else {
            viewModel.showTopHint("已改为点击复制")
        }
    }

    private func handleSelectClipboardEntry(_ entry: ClipboardEntry) {
        let targetText = entry.isTranslation ? (entry.translatedText ?? entry.text) : entry.text
        clipboard.copyToPasteboard(targetText, promoteEntryID: entry.id)

        guard store.settings.clipboardAutoPaste else {
            viewModel.markEntryActionFeedback(entry.id, label: "已复制")
            viewModel.showTopHint("已复制")
            return
        }

        // 1) 若打开弹窗前光标正停在莫兰迪便签内，直接交回焦点并粘贴（无需辅助功能权限）
        if wasInternalAppActiveBeforeShow,
           let targetWindow = lastInternalWindow,
           targetWindow.isVisible {
            viewModel.markEntryActionFeedback(entry.id, label: "已粘贴")
            if !isPinned {
                hide(recordDismissTime: false)
            } else {
                viewModel.showTopHint("已粘贴")
            }
            targetWindow.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            }
            return
        }

        // 2) 目标为外部应用：未授辅助功能权限时安全兜底为已复制并弹窗引导
        guard AutoPasteHelper.isAccessibilityTrusted else {
            viewModel.markEntryActionFeedback(entry.id, label: "已复制")
            viewModel.showTopHint("已复制 · 需开启辅助功能权限")
            AutoPasteHelper.requestAccessibilityPermission()
            return
        }

        let targetApp = lastExternalApp
        viewModel.markEntryActionFeedback(entry.id, label: "已粘贴")
        if !isPinned {
            hide(recordDismissTime: false)
        } else {
            viewModel.showTopHint("已粘贴")
        }

        if let app = targetApp, !app.isTerminated {
            if #available(macOS 14.0, *) {
                NSApp.yieldActivation(to: app)
            }
            if !isPinned {
                NSApp.deactivate()
            }
            app.activate()

            Task { @MainActor in
                var waitedMs = 0
                while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier,
                      waitedMs < 450 {
                    try? await Task.sleep(nanoseconds: 25_000_000)
                    waitedMs += 25
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
                AutoPasteHelper.sendCommandV()
            }
        } else {
            if !isPinned {
                NSApp.deactivate()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                AutoPasteHelper.sendCommandV()
            }
        }
    }

    // MARK: - 定位与失焦监听

    private func positionPanel(relativeTo button: NSStatusBarButton) {
        guard let buttonWindow = button.window else { return }
        let buttonInWindow = button.convert(button.bounds, to: nil)
        let buttonOnScreen = buttonWindow.convertToScreen(buttonInWindow)

        let screen = buttonWindow.screen
            ?? NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: buttonOnScreen.midX, y: buttonOnScreen.midY)) })
            ?? NSScreen.main
            ?? NSScreen.screens.first!
        let vf = screen.visibleFrame

        let pad = Self.shadowInset
        let minX = vf.minX + 8 - pad
        let maxX = vf.maxX - panelSize.width - 8 + pad
        let preferredX = buttonOnScreen.midX - panelSize.width / 2
        let x = min(max(minX, preferredX), max(minX, maxX))

        let topEdge = min(buttonOnScreen.minY - 6 + pad, vf.maxY - 6 + pad)
        let y = max(vf.minY + 8 - pad, topEdge - panelSize.height)

        panel.setFrame(NSRect(x: x, y: y, width: panelSize.width, height: panelSize.height), display: true)
    }

    private func installMonitors() {
        removeMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.panel.isVisible, !self.isContextMenuOpen, !self.isPinned else { return }
                self.hide(recordDismissTime: true)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible, !self.isContextMenuOpen else { return event }
            if event.keyCode == 53 { // Esc
                if self.isPinned {
                    return event
                }
                self.hide(recordDismissTime: false)
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible, !isContextMenuOpen, !isPinned else { return }
        hide(recordDismissTime: true)
    }

    // MARK: - 动作桥接与安全下拉菜单

    private func createAndOpenNote(title: String, content: String, palette: MorandiPalette?) {
        let note = NotesStore.shared.createNote(title: title, content: content, palette: palette)
        if !isPinned {
            hide(recordDismissTime: false)
        }
        AppDelegate.shared?.openWindowForNote(note, makeKey: true)
    }

    private func showMoreMenu(from swiftUIGlobalRect: NSRect) {
        let menu = menuProvider()
        popUpMenu(menu, below: swiftUIGlobalRect)
    }

    private func showLanguageMenu(isSource: Bool, from swiftUIGlobalRect: NSRect) {
        let menu = NSMenu()
        let options = isSource ? TranslationLanguage.sourceOptions : TranslationLanguage.targetOptions
        let current = isSource ? viewModel.sourceLanguage : viewModel.targetLanguage

        for (index, lang) in options.enumerated() {
            if index == 1 {
                menu.addItem(NSMenuItem.separator())
            }
            let item = NSMenuItem(
                title: lang.menuLabel,
                action: isSource ? #selector(selectSourceLanguage(_:)) : #selector(selectTargetLanguage(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = lang.rawValue
            item.state = (lang == current) ? .on : .off
            menu.addItem(item)
        }

        popUpMenu(menu, below: swiftUIGlobalRect)
    }

    @objc private func selectSourceLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = TranslationLanguage(rawValue: raw) else { return }
        viewModel.setSourceLanguage(lang)
    }

    @objc private func selectTargetLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = TranslationLanguage(rawValue: raw) else { return }
        viewModel.setTargetLanguage(lang)
    }

    private func popUpMenu(_ menu: NSMenu, below swiftUIGlobalRect: NSRect) {
        guard let contentView = panel.contentView else { return }
        isContextMenuOpen = true
        let anchorY: CGFloat = contentView.isFlipped
            ? (swiftUIGlobalRect.maxY + 4)
            : (contentView.bounds.height - swiftUIGlobalRect.maxY - 4)
        let anchorPoint = NSPoint(x: swiftUIGlobalRect.minX, y: anchorY)
        menu.popUp(positioning: nil, at: anchorPoint, in: contentView)
        isContextMenuOpen = false

        if panel.isVisible && NSApp.isActive && NSApp.keyWindow == nil {
            panel.makeKeyAndOrderFront(nil)
        }
    }
}

// MARK: - 速译文本原生朗读器

private enum SpeechRole: Equatable {
    case source
    case target
}

@MainActor
private final class TranslationSpeechPlayer: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    var onFinished: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func stop() {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    func speak(_ text: String, languageCode: String) {
        stop()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            onFinished?()
            return
        }
        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.voice = Self.bestVoice(for: languageCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.onFinished?()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.onFinished?()
        }
    }

    private static func bestVoice(for bcp47: String) -> AVSpeechSynthesisVoice? {
        let lower = bcp47.lowercased()
        let prefix = String(lower.split(separator: "-").first ?? Substring(lower))
        let all = AVSpeechSynthesisVoice.speechVoices()
        let exact = all.filter { $0.language.lowercased() == lower }
        let matched = exact.isEmpty ? all.filter { $0.language.lowercased().hasPrefix(prefix) } : exact
        if let best = matched.max(by: { $0.quality.rawValue < $1.quality.rawValue }) {
            return best
        }
        return AVSpeechSynthesisVoice(language: bcp47)
    }
}

// MARK: - 弹窗状态管理

@MainActor
final class StatusPopoverViewModel: ObservableObject {
    @Published var inputText: String = ""
    @Published var sourceLanguage: TranslationLanguage
    @Published var targetLanguage: TranslationLanguage
    @Published var isTranslating: Bool = false
    @Published var translationResult: TranslationResult?
    @Published var translationError: String?
    @Published var lastTranslationError: TranslationError?
    @Published var searchText: String = ""
    @Published fileprivate var speakingRole: SpeechRole?

    @Published var isPinned: Bool = false
    @Published var isResultExpanded: Bool = false
    @Published var copiedResultBanner: Bool = false
    @Published var copiedEntryID: UUID?
    @Published var copiedEntryBadgeText: String = "已复制"
    @Published var topStatusHint: String?
    @Published var confirmClearUnpinned: Bool = false
    @Published var focusToken: Int = 0
    @Published var now: Date = Date()
    @Published var previewExpandedEntryID: UUID?

    private let store: NotesStore
    private let clipboard: ClipboardManager
    private let speechPlayer = TranslationSpeechPlayer()
    private var translateTask: Task<Void, Never>?
    private var copiedEntryResetTask: Task<Void, Never>?
    private var copiedResultResetTask: Task<Void, Never>?
    private var hintResetTask: Task<Void, Never>?
    private var clearConfirmResetTask: Task<Void, Never>?

    init(store: NotesStore, clipboard: ClipboardManager) {
        self.store = store
        self.clipboard = clipboard
        self.sourceLanguage = store.settings.translationSourceLanguage
        self.targetLanguage = store.settings.translationTargetLanguage
        self.speechPlayer.onFinished = { [weak self] in
            self?.speakingRole = nil
        }
    }

    var canSwapLanguages: Bool {
        sourceLanguage != .auto
    }

    var activeAIProviderBadge: String? {
        store.activeAIProviderBadge
    }

    func requestInputFocus() {
        focusToken &+= 1
    }

    func resetTransientUI() {
        stopSpeaking()
        isResultExpanded = false
        confirmClearUnpinned = false
        clearConfirmResetTask?.cancel()
    }

    func stopSpeaking() {
        speechPlayer.stop()
        speakingRole = nil
    }

    func toggleSpeakSource() {
        if speakingRole == .source {
            stopSpeaking()
            return
        }
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let langCode = resolveSpeechCode(
            for: trimmed,
            selected: sourceLanguage,
            detectedAPI: (translationResult?.sourceText == trimmed) ? translationResult?.detectedSourceLanguage : nil
        )
        speakingRole = .source
        speechPlayer.speak(trimmed, languageCode: langCode)
    }

    func toggleSpeakTarget() {
        if speakingRole == .target {
            stopSpeaking()
            return
        }
        guard let result = translationResult else { return }
        let trimmed = result.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let langCode = resolveSpeechCode(for: trimmed, selected: result.targetLanguage.effectiveLanguage, detectedAPI: nil)
        speakingRole = .target
        speechPlayer.speak(trimmed, languageCode: langCode)
    }

    private func resolveSpeechCode(for text: String, selected: TranslationLanguage, detectedAPI: String?) -> String {
        let concrete = selected.effectiveLanguage
        if concrete != .auto {
            return Self.bcp47(for: concrete)
        }
        if let apiLang = TranslationLanguage.from(apiCode: detectedAPI), apiLang != .auto {
            return Self.bcp47(for: apiLang)
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let dominant = recognizer.dominantLanguage,
           let mapped = Self.bcp47(for: dominant) {
            return mapped
        }
        // 单个英文词或极短文本兜底按字符脚本判定
        let scalars = text.unicodeScalars
        if scalars.contains(where: { (0x3040...0x30FF).contains($0.value) }) { return "ja-JP" }
        if scalars.contains(where: { (0xAC00...0xD7AF).contains($0.value) }) { return "ko-KR" }
        if scalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { return "zh-CN" }
        return "en-US"
    }

    private static func bcp47(for lang: TranslationLanguage) -> String {
        switch lang.effectiveLanguage {
        case .zhCN: return "zh-CN"
        case .zhTW: return "zh-TW"
        case .en:   return "en-US"
        case .ja:   return "ja-JP"
        case .ko:   return "ko-KR"
        case .fr:   return "fr-FR"
        case .de:   return "de-DE"
        case .es:   return "es-ES"
        case .ru:   return "ru-RU"
        case .pt:   return "pt-BR"
        case .it:   return "it-IT"
        case .ar:   return "ar-SA"
        case .th:   return "th-TH"
        case .vi:   return "vi-VN"
        case .auto, .systemDefault: return "en-US"
        }
    }

    private static func bcp47(for nlLang: NLLanguage) -> String? {
        switch nlLang {
        case .simplifiedChinese:  return "zh-CN"
        case .traditionalChinese: return "zh-TW"
        case .english:            return "en-US"
        case .japanese:           return "ja-JP"
        case .korean:             return "ko-KR"
        case .french:             return "fr-FR"
        case .german:             return "de-DE"
        case .spanish:            return "es-ES"
        case .russian:            return "ru-RU"
        case .portuguese:         return "pt-BR"
        case .italian:            return "it-IT"
        case .arabic:             return "ar-SA"
        case .thai:               return "th-TH"
        case .vietnamese:         return "vi-VN"
        default:                  return nil
        }
    }

    func setSourceLanguage(_ lang: TranslationLanguage) {
        sourceLanguage = lang
        store.settings.translationSourceLanguage = lang
        store.scheduleSave()
        if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            translateCurrentInput()
        }
    }

    func setTargetLanguage(_ lang: TranslationLanguage) {
        targetLanguage = lang
        store.settings.translationTargetLanguage = lang
        store.scheduleSave()
        if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            translateCurrentInput()
        }
    }

    func swapLanguages() {
        guard canSwapLanguages else { return }
        let previousSource = sourceLanguage
        let resolvedTarget = targetLanguage.effectiveLanguage
        sourceLanguage = resolvedTarget
        targetLanguage = previousSource
        store.settings.translationSourceLanguage = sourceLanguage
        store.settings.translationTargetLanguage = targetLanguage
        store.scheduleSave()

        if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            translateCurrentInput()
        }
    }

    func clearInput() {
        stopSpeaking()
        translateTask?.cancel()
        inputText = ""
        translationResult = nil
        translationError = nil
        lastTranslationError = nil
        isResultExpanded = false
        isTranslating = false
        requestInputFocus()
    }

    func translateFromHistory(_ entry: ClipboardEntry) {
        inputText = entry.text
        requestInputFocus()
        translateCurrentInput()
    }

    func translateCurrentInput() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            translationResult = nil
            let emptyError = TranslationError.emptyInput
            lastTranslationError = emptyError
            translationError = emptyError.errorDescription
            return
        }

        translateTask?.cancel()
        isTranslating = true
        translationError = nil
        lastTranslationError = nil
        let selectedSource = sourceLanguage
        let selectedTarget = targetLanguage

        let aiConfig = store.settings.aiTranslation
        let apiKey: String?
        if aiConfig.enabled {
            let provider = aiConfig.activeProvider
            let storedKey = TranslationKeychainStore.loadAPIKey(for: provider)
            let trimmedModel = aiConfig.activeModel.trimmingCharacters(in: .whitespacesAndNewlines)
            if storedKey == nil || trimmedModel.isEmpty {
                isTranslating = false
                translationResult = nil
                let missingError = TranslationError.aiMissingConfig
                lastTranslationError = missingError
                translationError = missingError.errorDescription
                return
            }
            apiKey = storedKey
        } else {
            apiKey = nil
        }

        translateTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await TranslationService.shared.translate(
                    trimmed,
                    source: selectedSource,
                    target: selectedTarget,
                    aiConfig: aiConfig,
                    apiKey: apiKey
                )
                guard !Task.isCancelled else { return }
                self.isTranslating = false
                self.translationError = nil
                self.lastTranslationError = nil
                self.translationResult = result
                self.clipboard.recordTranslation(source: result.sourceText, translated: result.translatedText)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.isTranslating = false
                self.translationResult = nil
                let resolvedError = (error as? TranslationError) ?? .serviceUnavailable
                self.lastTranslationError = resolvedError
                self.translationError = resolvedError.errorDescription
                    ?? "翻译服务暂时不可用，请稍后重试"
            }
        }
    }

    func copyTranslatedOutput() {
        guard let text = translationResult?.translatedText, !text.isEmpty else { return }
        clipboard.copyToPasteboard(text)
        copiedResultBanner = true
        showTopHint("已复制译文")
        copiedResultResetTask?.cancel()
        copiedResultResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            self?.copiedResultBanner = false
        }
    }

    func markEntryActionFeedback(_ entryID: UUID, label: String) {
        copiedEntryID = entryID
        copiedEntryBadgeText = label

        copiedEntryResetTask?.cancel()
        copiedEntryResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            if self?.copiedEntryID == entryID {
                self?.copiedEntryID = nil
            }
        }
    }

    func handleClearUnpinnedTap() {
        if confirmClearUnpinned {
            clearConfirmResetTask?.cancel()
            confirmClearUnpinned = false
            clipboard.clearUnpinned()
            showTopHint("已清空未置顶条目")
        } else {
            confirmClearUnpinned = true
            clearConfirmResetTask?.cancel()
            clearConfirmResetTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                self?.confirmClearUnpinned = false
            }
        }
    }

    func showTopHint(_ message: String) {
        topStatusHint = message
        hintResetTask?.cancel()
        hintResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.topStatusHint = nil
        }
    }
}

// MARK: - 原生 NSTextView 多行输入封装（100% 支持 ⌘V/⌘C/⌘A/⌘Z 与 ⌘↩ 翻译）

private struct TranslationInputTextView: NSViewRepresentable {
    @Binding var text: String
    var textColor: NSColor
    var accentColor: NSColor
    var focusToken: Int
    var onSubmitShortcut: () -> Void
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let textView = QuickTranslateNSTextView()
        textView.delegate = context.coordinator
        textView.onSubmitShortcut = onSubmitShortcut
        textView.onEscape = onEscape
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        textView.textColor = textColor
        textView.insertionPointColor = accentColor
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 320, height: CGFloat.greatestFiniteMagnitude)
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        textView.onSubmitShortcut = onSubmitShortcut
        textView.onEscape = onEscape
        textView.textColor = textColor
        textView.insertionPointColor = accentColor

        if textView.string != text {
            textView.string = text
        }

        if context.coordinator.lastHandledFocusToken != focusToken {
            context.coordinator.lastHandledFocusToken = focusToken
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TranslationInputTextView
        weak var textView: QuickTranslateNSTextView?
        var lastHandledFocusToken: Int = -1

        init(_ parent: TranslationInputTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
        }
    }
}

private final class QuickTranslateNSTextView: NSTextView {
    var onSubmitShortcut: (() -> Void)?
    var onEscape: (() -> Void)?

    override func paste(_ sender: Any?) {
        // 强制以纯文本粘贴，避免网页富文本破坏莫兰迪字体样式
        pasteAsPlainText(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command && (event.keyCode == 36 || event.keyCode == 76) {
            onSubmitShortcut?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command && (event.keyCode == 36 || event.keyCode == 76) {
            onSubmitShortcut?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - 原生 NSTextView 译文展示区（无截断、平滑滚动、支持完整选中与复制、自动测高）

private struct TranslationOutputTextView: NSViewRepresentable {
    let text: String
    var textColor: NSColor
    @Binding var measuredHeight: CGFloat
    @Binding var hasMoreBelow: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> AutoMeasuringScrollView {
        let scrollView = AutoMeasuringScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.importsGraphics = false
        textView.textContainerInset = NSSize(width: 2, height: 4)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 344, height: CGFloat.greatestFiniteMagnitude)

        scrollView.documentView = textView
        scrollView.onLayoutChanged = { [weak coordinator = context.coordinator] in
            coordinator?.remeasureIfNeeded()
            coordinator?.updateHasMoreBelow()
        }
        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        context.coordinator.observeScroll(clipView: scrollView.contentView)
        context.coordinator.apply(text: text, textColor: textColor, scrollToTop: true)
        return scrollView
    }

    func updateNSView(_ nsView: AutoMeasuringScrollView, context: Context) {
        context.coordinator.parent = self
        let textChanged = context.coordinator.lastText != text
        let colorChanged = context.coordinator.lastColor != textColor
        if textChanged || colorChanged {
            context.coordinator.apply(text: text, textColor: textColor, scrollToTop: textChanged)
        } else {
            context.coordinator.remeasureIfNeeded()
            context.coordinator.updateHasMoreBelow()
        }
    }

    final class Coordinator {
        var parent: TranslationOutputTextView
        weak var scrollView: AutoMeasuringScrollView?
        weak var textView: NSTextView?
        var lastText: String = ""
        var lastColor: NSColor?
        var lastReportedHeight: CGFloat = 0
        var lastReportedHasMore: Bool?
        private var boundsObserver: NSObjectProtocol?

        init(_ parent: TranslationOutputTextView) {
            self.parent = parent
        }

        deinit {
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
            }
        }

        func observeScroll(clipView: NSClipView) {
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
            }
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: clipView,
                queue: .main
            ) { [weak self] _ in
                self?.updateHasMoreBelow()
            }
        }

        private static let outputFont: NSFont = {
            let base = NSFont.systemFont(ofSize: 12.5, weight: .regular)
            if let desc = base.fontDescriptor.withDesign(.rounded),
               let rounded = NSFont(descriptor: desc, size: 12.5) {
                return rounded
            }
            return base
        }()

        func apply(text: String, textColor: NSColor, scrollToTop: Bool) {
            guard let textView else { return }
            lastText = text
            lastColor = textColor

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3.5
            paragraph.lineBreakMode = .byWordWrapping

            let attrs: [NSAttributedString.Key: Any] = [
                .font: Self.outputFont,
                .foregroundColor: textColor,
                .paragraphStyle: paragraph
            ]
            let attributed = NSAttributedString(string: text, attributes: attrs)
            textView.textStorage?.setAttributedString(attributed)

            remeasureIfNeeded()

            if scrollToTop {
                textView.scrollToBeginningOfDocument(nil)
                if let scrollView {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self, weak scrollView] in
                        self?.updateHasMoreBelow()
                        guard let scrollView,
                              let doc = scrollView.documentView,
                              doc.frame.height > scrollView.contentSize.height + 2 else { return }
                        scrollView.flashScrollers()
                    }
                }
            } else {
                updateHasMoreBelow()
            }
        }

        func remeasureIfNeeded() {
            guard let scrollView,
                  let textView,
                  let textContainer = textView.textContainer,
                  let layoutManager = textView.layoutManager else { return }

            let availableWidth = scrollView.contentSize.width > 40 ? scrollView.contentSize.width : 344
            let targetContainerWidth = max(120, availableWidth - textView.textContainerInset.width * 2)
            if abs(textContainer.containerSize.width - targetContainerWidth) > 0.5 {
                textContainer.containerSize = NSSize(width: targetContainerWidth, height: CGFloat.greatestFiniteMagnitude)
            }
            if abs(textView.frame.width - availableWidth) > 0.5 {
                textView.frame.size.width = availableWidth
            }

            layoutManager.ensureLayout(for: textContainer)
            let used = layoutManager.usedRect(for: textContainer)
            let exactHeight = ceil(used.height + textView.textContainerInset.height * 2 + 2)
            let clampedHeight = max(24, exactHeight)

            if abs(textView.frame.height - clampedHeight) > 0.5 {
                textView.frame.size.height = clampedHeight
            }

            if abs(clampedHeight - lastReportedHeight) > 1.0 {
                lastReportedHeight = clampedHeight
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if abs(self.parent.measuredHeight - clampedHeight) > 1.0 {
                        self.parent.measuredHeight = clampedHeight
                    }
                }
            }
        }

        func updateHasMoreBelow() {
            guard let scrollView, let doc = scrollView.documentView else { return }
            let docHeight = doc.frame.height
            let visibleMaxY = scrollView.documentVisibleRect.maxY
            let more = (docHeight - visibleMaxY) > 4.0
            if lastReportedHasMore != more {
                lastReportedHasMore = more
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.parent.hasMoreBelow != more {
                        self.parent.hasMoreBelow = more
                    }
                }
            }
        }
    }
}

private final class AutoMeasuringScrollView: NSScrollView {
    var onLayoutChanged: (() -> Void)?
    private var lastSize: NSSize = .zero

    override func layout() {
        super.layout()
        let size = contentSize
        if abs(size.width - lastSize.width) > 0.5 || abs(size.height - lastSize.height) > 0.5 {
            lastSize = size
            onLayoutChanged?()
        }
    }
}

// MARK: - 菜单栏磨砂主视图

struct StatusPopoverView: View {
    @ObservedObject var viewModel: StatusPopoverViewModel
    @ObservedObject var store: NotesStore
    @ObservedObject var clipboard: ClipboardManager

    var onTogglePin: () -> Void
    var onDraggedWhilePinned: () -> Void
    var onRequestNewNote: (String, String, MorandiPalette?) -> Void
    var onRequestMoreMenu: (NSRect) -> Void
    var onRequestSourceLanguageMenu: (NSRect) -> Void
    var onRequestTargetLanguageMenu: (NSRect) -> Void
    var onRequestDismiss: () -> Void
    var onRequestTranslationSettings: () -> Void
    var onSelectClipboardEntry: (ClipboardEntry) -> Void
    var onToggleAutoPaste: (Bool) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var moreButtonFrame: NSRect = .zero
    @State private var sourceButtonFrame: NSRect = .zero
    @State private var targetButtonFrame: NSRect = .zero
    @State private var resultTextHeight: CGFloat = 24
    @State private var resultHasMoreBelow: Bool = false

    private let resultDefaultMaxHeight: CGFloat = 160
    private let resultExpandedMaxHeight: CGFloat = 340

    private var isDark: Bool { colorScheme == .dark }
    private let palette: MorandiPalette = .oatCream

    private var primaryText: Color { palette.textColor(isDark: isDark) }
    private var secondaryText: Color { palette.secondaryTextColor(isDark: isDark) }
    private var accentColor: Color { MorandiPalette.mistBlue.accentColor(isDark: isDark) }
    private var roseAccent: Color { MorandiPalette.dustyRose.accentColor(isDark: isDark) }
    private var buttonForeground: Color { isDark ? Color(red: 0.11, green: 0.16, blue: 0.21) : .white }
    private var roseButtonForeground: Color { isDark ? Color(red: 0.19, green: 0.12, blue: 0.13) : .white }

    private var filteredEntries: [ClipboardEntry] {
        let query = viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return clipboard.entries }
        return clipboard.entries.filter { entry in
            entry.text.lowercased().contains(query)
                || (entry.translatedText?.lowercased().contains(query) ?? false)
                || (entry.sourceAppName?.lowercased().contains(query) ?? false)
        }
    }

    private var hasUnpinnedEntries: Bool {
        clipboard.entries.contains { !$0.isPinned }
    }

    var body: some View {
        ZStack {
            MorandiGlassBackground(
                palette: palette,
                opacityLevel: isDark ? 0.39 : 0.40,
                cornerRadius: 22,
                showLightOuterHairline: true,
                preset: .noteLuminous
            )

            VStack(spacing: 10) {
                headerBar
                translationSection
                if viewModel.isResultExpanded && viewModel.translationResult != nil {
                    Spacer(minLength: 0)
                } else {
                    dividerLine
                    clipboardSection
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
        }
        .frame(width: 396, height: 572)
        .padding(StatusPanelController.shadowInset)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: viewModel.translationResult != nil)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: viewModel.translationError != nil)
        .animation(.spring(response: 0.26, dampingFraction: 0.88), value: viewModel.isResultExpanded)
        .animation(.easeOut(duration: 0.16), value: viewModel.topStatusHint != nil)
        .animation(.easeOut(duration: 0.15), value: viewModel.isPinned)
        .animation(.easeOut(duration: 0.15), value: store.settings.capsuleVisible)
        .animation(.easeOut(duration: 0.15), value: store.settings.clipboardAutoPaste)
    }

    // MARK: - 顶栏

    private var headerBar: some View {
        HStack(spacing: 7) {
            ZStack(alignment: .leading) {
                if viewModel.isPinned {
                    WindowDragArea(
                        showHandCursor: true,
                        onDragEnded: { _ in
                            onDraggedWhilePinned()
                        }
                    )
                }

                HStack(spacing: 6) {
                    HStack(spacing: 6) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(accentColor.opacity(isDark ? 0.24 : 0.16))
                                .frame(width: 22, height: 22)
                            Image(systemName: "text.bubble.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(accentColor)
                        }

                        Text("速译")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(primaryText)
                    }
                    .allowsHitTesting(false)

                    if let badge = viewModel.activeAIProviderBadge {
                        Button {
                            onRequestTranslationSettings()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 8.5, weight: .semibold))
                                Text(badge)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(accentColor.opacity(isDark ? 0.22 : 0.14))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().strokeBorder(
                                    accentColor.opacity(isDark ? 0.34 : 0.26),
                                    lineWidth: 0.75
                                )
                            )
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .help("AI 翻译已启用（\(badge)）· 点击打开 AI 翻译设置")
                    }

                    Spacer(minLength: 4)

                    if let hint = viewModel.topStatusHint {
                        Text(hint)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(accentColor.opacity(isDark ? 0.22 : 0.14))
                            .clipShape(Capsule())
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(height: 25)

            // 图钉固定按钮
            Button {
                onTogglePin()
            } label: {
                Image(systemName: viewModel.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(viewModel.isPinned ? buttonForeground : secondaryText)
                    .frame(width: 25, height: 25)
                    .background(viewModel.isPinned ? accentColor : surfaceFill(strong: false))
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(
                                viewModel.isPinned ? accentColor.opacity(0.4) : hairlineBorderColor,
                                lineWidth: 0.75
                            )
                    )
            }
            .buttonStyle(.plain)
            .help(viewModel.isPinned ? "取消固定" : "固定窗口（不自动收起）")

            // 闪念胶囊悬浮条显隐开关按钮
            Button {
                AppDelegate.shared?.toggleCapsuleVisibility()
            } label: {
                let isCapsuleOn = store.settings.capsuleVisible
                Image(systemName: isCapsuleOn ? "mic.fill" : "mic")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isCapsuleOn ? roseButtonForeground : secondaryText)
                    .frame(width: 25, height: 25)
                    .background(isCapsuleOn ? roseAccent : surfaceFill(strong: false))
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isCapsuleOn ? roseAccent.opacity(0.4) : hairlineBorderColor,
                                lineWidth: 0.75
                            )
                    )
            }
            .buttonStyle(.plain)
            .help(store.settings.capsuleVisible ? "隐藏闪念胶囊悬浮条" : "显示闪念胶囊悬浮条")

            // 新建莫兰迪便签按钮（统一顶栏四枚图标线宽、明度与细描边）
            Button {
                onRequestNewNote("", "", nil)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(secondaryText)
                    .frame(width: 25, height: 25)
                    .background(surfaceFill(strong: false))
                    .clipShape(Circle())
                    .overlay(
                        Circle().strokeBorder(hairlineBorderColor, lineWidth: 0.75)
                    )
            }
            .buttonStyle(.plain)
            .help("新建莫兰迪便签")

            // 更多功能菜单按钮
            Button {
                onRequestMoreMenu(moreButtonFrame)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(secondaryText)
                    .frame(width: 25, height: 25)
                    .background(surfaceFill(strong: false))
                    .clipShape(Circle())
                    .overlay(
                        Circle().strokeBorder(hairlineBorderColor, lineWidth: 0.75)
                    )
            }
            .buttonStyle(.plain)
            .help("更多便签功能与设置")
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            moreButtonFrame = geo.frame(in: .global)
                        }
                        .onChange(of: geo.frame(in: .global)) { _, newFrame in
                            moreButtonFrame = newFrame
                        }
                }
            )
        }
    }

    // MARK: - 上半区：快速翻译

    private var translationSection: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                ZStack(alignment: .topLeading) {
                    if viewModel.inputText.isEmpty {
                        Text("粘贴或输入要翻译的文字…")
                            .font(.system(size: 12.5, design: .rounded))
                            .foregroundStyle(secondaryText.opacity(0.72))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .allowsHitTesting(false)
                    }

                    TranslationInputTextView(
                        text: $viewModel.inputText,
                        textColor: NSColor(primaryText),
                        accentColor: NSColor(accentColor),
                        focusToken: viewModel.focusToken,
                        onSubmitShortcut: {
                            viewModel.translateCurrentInput()
                        },
                        onEscape: {
                            onRequestDismiss()
                        }
                    )
                    .padding(.leading, 4)
                    .padding(.trailing, viewModel.inputText.isEmpty ? 4 : 22)
                    .padding(.vertical, 3)
                }
                .frame(height: 82)
                .background(surfaceFill(strong: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(hairlineBorderColor, lineWidth: 1)
                )

                if !viewModel.inputText.isEmpty {
                    Button {
                        viewModel.clearInput()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(secondaryText.opacity(0.75))
                            .padding(7)
                    }
                    .buttonStyle(.plain)
                    .help("清空输入")
                }
            }

            // 翻译工具栏（源语言 ⌄ ⇄ 目标语言 ⌄ + 发音 + 翻译）
            HStack(spacing: 6) {
                languageSelectorBar

                Spacer(minLength: 4)

                // 原文朗读：纯图标（与语言胶囊同高）
                let hasInput = !viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let isSpeakingSource = viewModel.speakingRole == .source
                Button {
                    viewModel.toggleSpeakSource()
                } label: {
                    Image(systemName: isSpeakingSource ? "stop.fill" : "speaker.wave.2")
                        .font(.system(size: isSpeakingSource ? 9.5 : 10.5, weight: .semibold))
                        .foregroundStyle(isSpeakingSource ? accentColor : (hasInput ? primaryText.opacity(0.82) : secondaryText.opacity(0.35)))
                        .frame(width: 26, height: 22)
                        .background(isSpeakingSource ? accentColor.opacity(isDark ? 0.22 : 0.14) : surfaceFill(strong: false))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().strokeBorder(isSpeakingSource ? accentColor.opacity(0.35) : hairlineBorderColor, lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!hasInput && !isSpeakingSource)
                .help(isSpeakingSource ? "停止朗读" : "朗读原文")

                Button {
                    viewModel.translateCurrentInput()
                } label: {
                    HStack(spacing: 5) {
                        if viewModel.isTranslating {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(buttonForeground)
                        }
                        Text(viewModel.isTranslating ? "翻译中" : "翻译")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(buttonForeground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(accentColor)
                    )
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(viewModel.isTranslating)
                .help("立即翻译 (⌘↩)")
            }

            // 译文 / 错误结果区
            if let error = viewModel.translationError {
                translationErrorCard(error)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if let result = viewModel.translationResult {
                translationResultCard(result)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var languageSelectorBar: some View {
        HStack(spacing: 3) {
            Button {
                onRequestSourceLanguageMenu(sourceButtonFrame)
            } label: {
                HStack(spacing: 3) {
                    Text(viewModel.sourceLanguage.compactLabel)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(primaryText.opacity(0.9))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(secondaryText.opacity(0.8))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(surfaceFill(strong: false))
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.75)
                )
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help("选择源语言：\(viewModel.sourceLanguage.displayName)")
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { sourceButtonFrame = geo.frame(in: .global) }
                        .onChange(of: geo.frame(in: .global)) { _, f in sourceButtonFrame = f }
                }
            )

            Button {
                viewModel.swapLanguages()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(viewModel.canSwapLanguages ? accentColor : secondaryText.opacity(0.55))
                    .frame(width: 20, height: 22)
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canSwapLanguages)
            .fixedSize(horizontal: true, vertical: false)
            .help(viewModel.canSwapLanguages ? "互换源语言与目标语言" : "源语言为自动识别时不可互换")

            Button {
                onRequestTargetLanguageMenu(targetButtonFrame)
            } label: {
                HStack(spacing: 3) {
                    Text(viewModel.targetLanguage.compactLabel)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(accentColor)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(accentColor.opacity(0.8))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(accentColor.opacity(isDark ? 0.20 : 0.13))
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(accentColor.opacity(isDark ? 0.30 : 0.22), lineWidth: 0.75)
                )
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help("选择目标语言：\(viewModel.targetLanguage.menuLabel)")
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { targetButtonFrame = geo.frame(in: .global) }
                        .onChange(of: geo.frame(in: .global)) { _, f in targetButtonFrame = f }
                }
            )
        }
    }

    private func translationErrorCard(_ message: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(roseAccent)
            Text(message)
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(primaryText.opacity(0.9))
                .lineLimit(2)
            Spacer(minLength: 4)
            if viewModel.lastTranslationError?.shouldSuggestSettings == true {
                Button {
                    onRequestTranslationSettings()
                } label: {
                    Text("翻译设置")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(roseAccent)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(roseAccent.opacity(isDark ? 0.24 : 0.16))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().strokeBorder(roseAccent.opacity(0.36), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help("打开 AI 翻译设置")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(roseAccent.opacity(isDark ? 0.18 : 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(roseAccent.opacity(0.32), lineWidth: 0.8)
        )
    }

    private func translationResultCard(_ result: TranslationResult) -> some View {
        let isOverflowingDefault = resultTextHeight > resultDefaultMaxHeight + 4
        let maxVisibleHeight = viewModel.isResultExpanded ? resultExpandedMaxHeight : resultDefaultMaxHeight
        let viewportHeight = min(max(24, resultTextHeight), maxVisibleHeight)

        return VStack(alignment: .leading, spacing: 7) {
            TranslationOutputTextView(
                text: result.translatedText,
                textColor: NSColor(primaryText),
                measuredHeight: $resultTextHeight,
                hasMoreBelow: $resultHasMoreBelow
            )
            .frame(height: viewportHeight)
            .mask(
                VStack(spacing: 0) {
                    Color.black
                    if resultHasMoreBelow {
                        LinearGradient(
                            colors: [.black, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 16)
                    }
                }
            )
            .onChange(of: resultTextHeight) { _, newHeight in
                if viewModel.isResultExpanded && newHeight <= resultDefaultMaxHeight + 4 {
                    viewModel.isResultExpanded = false
                }
            }

            HStack(spacing: 6) {
                // 复制译文：纯图标
                Button {
                    viewModel.copyTranslatedOutput()
                } label: {
                    Image(systemName: viewModel.copiedResultBanner ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .frame(width: 26, height: 22)
                        .background(accentColor.opacity(isDark ? 0.20 : 0.13))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(viewModel.copiedResultBanner ? "已复制译文" : "复制译文")

                // 朗读译文：纯图标
                let isSpeakingTarget = viewModel.speakingRole == .target
                Button {
                    viewModel.toggleSpeakTarget()
                } label: {
                    Image(systemName: isSpeakingTarget ? "stop.fill" : "speaker.wave.2")
                        .font(.system(size: isSpeakingTarget ? 9.5 : 10.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .frame(width: 26, height: 22)
                        .background(accentColor.opacity(isDark ? 0.20 : 0.13))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(isSpeakingTarget ? "停止朗读" : "朗读译文")

                // 存为便签：纯文字（克制次级胶囊，不抢主翻译按钮权重）
                Button {
                    let noteBody = "\(result.sourceText)\n\n— 译文 —\n\(result.translatedText)"
                    onRequestNewNote("速译笔记", noteBody, .mistBlue)
                } label: {
                    Text("存为便签")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(primaryText.opacity(0.82))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(primaryText.opacity(isDark ? 0.09 : 0.065))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                // 长译文展开 / 收起切换
                if isOverflowingDefault || viewModel.isResultExpanded {
                    Button {
                        viewModel.isResultExpanded.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Text(viewModel.isResultExpanded ? "收起" : "展开")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                            Image(systemName: viewModel.isResultExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(accentColor.opacity(isDark ? 0.20 : 0.13))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.isResultExpanded ? "收起译文，恢复剪贴板列表" : "展开查看完整长译文")
                }

                Spacer(minLength: 4)

                Text(result.directionDisplayText)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(secondaryText.opacity(0.85))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(accentColor.opacity(isDark ? 0.13 : 0.09))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accentColor.opacity(isDark ? 0.28 : 0.22), lineWidth: 0.85)
        )
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(secondaryText.opacity(isDark ? 0.18 : 0.14))
            .frame(height: 0.75)
    }

    // MARK: - 下半区：纯文字剪贴板历史

    private var clipboardSection: some View {
        VStack(spacing: 7) {
            // 第一行：剪贴板标题 + 计数 | 默认粘贴开关 + 清空
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("剪贴板")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(primaryText)

                    Text("\(filteredEntries.count)")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(secondaryText)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(surfaceFill(strong: false))
                        .clipShape(Capsule())
                }

                Spacer(minLength: 4)

                // 默认粘贴紧凑开关（点击条目直接粘贴到当前光标处）
                Button {
                    onToggleAutoPaste(!store.settings.clipboardAutoPaste)
                } label: {
                    let isOn = store.settings.clipboardAutoPaste
                    HStack(spacing: 5) {
                        Text("默认粘贴")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(isOn ? primaryText.opacity(0.92) : secondaryText)

                        ZStack(alignment: isOn ? .trailing : .leading) {
                            Capsule()
                                .fill(isOn ? accentColor : surfaceFill(strong: true))
                                .frame(width: 28, height: 16)
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            isOn ? accentColor.opacity(0.35) : hairlineBorderColor,
                                            lineWidth: 0.75
                                        )
                                )
                            Circle()
                                .fill(Color.white)
                                .frame(width: 12, height: 12)
                                .shadow(color: Color.black.opacity(0.22), radius: 1.5, y: 0.5)
                                .padding(2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(store.settings.clipboardAutoPaste ? "已开启：点击剪贴板条目直接粘贴到当前光标处" : "开启后点击剪贴板条目直接粘贴到当前光标处")

                if hasUnpinnedEntries {
                    Button {
                        viewModel.handleClearUnpinnedTap()
                    } label: {
                        Text(viewModel.confirmClearUnpinned ? "确认清空" : "清空")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(viewModel.confirmClearUnpinned ? roseAccent : secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(
                                    viewModel.confirmClearUnpinned
                                        ? roseAccent.opacity(isDark ? 0.22 : 0.14)
                                        : Color.clear
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .help("清空所有未置顶的剪贴板记录")
                }
            }

            // 第二行：通栏圆角搜索框
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(secondaryText.opacity(0.75))

                TextField("搜索历史…", text: $viewModel.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundStyle(primaryText)

                if !viewModel.searchText.isEmpty {
                    Button {
                        viewModel.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryText.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(surfaceFill(strong: true))
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(hairlineBorderColor, lineWidth: 0.75)
            )

            if filteredEntries.isEmpty {
                emptyHistoryView
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredEntries) { entry in
                            ClipboardEntryRow(
                                entry: entry,
                                now: viewModel.now,
                                isDark: isDark,
                                primaryText: primaryText,
                                secondaryText: secondaryText,
                                accentColor: accentColor,
                                roseAccent: roseAccent,
                                isJustActioned: viewModel.copiedEntryID == entry.id,
                                actionBadgeText: viewModel.copiedEntryBadgeText,
                                forceShowActions: viewModel.previewExpandedEntryID == entry.id,
                                sourceIcon: clipboard.appIcon(for: entry.sourceBundleID),
                                onSelect: {
                                    onSelectClipboardEntry(entry)
                                },
                                onTranslate: {
                                    viewModel.translateFromHistory(entry)
                                },
                                onCreateNote: {
                                    let content: String
                                    let title: String
                                    if entry.isTranslation, let translated = entry.translatedText {
                                        title = "速译笔记"
                                        content = "\(entry.text)\n\n— 译文 —\n\(translated)"
                                    } else {
                                        title = "剪贴手记"
                                        content = entry.text
                                    }
                                    onRequestNewNote(title, content, entry.isTranslation ? .mistBlue : .sageGreen)
                                },
                                onTogglePin: {
                                    clipboard.togglePin(id: entry.id)
                                },
                                onDelete: {
                                    clipboard.delete(id: entry.id)
                                }
                            )
                        }
                    }
                    .padding(.top, 1)
                    .padding(.bottom, 10)
                }
                .mask(
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(
                            colors: [.black, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 16)
                    }
                )
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var emptyHistoryView: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 18)
            Image(systemName: viewModel.searchText.isEmpty ? "clipboard" : "magnifyingglass")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(secondaryText.opacity(0.6))
            Text(viewModel.searchText.isEmpty ? "复制任意文字或完成一次翻译后将显示在这里" : "没有找到匹配的剪贴板记录")
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(secondaryText.opacity(0.8))
                .multilineTextAlignment(.center)
            Spacer(minLength: 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

// MARK: - 单条剪贴板卡片（悬停操作栏位于卡片下方，绝不遮挡正文）

private struct ClipboardEntryRow: View {
    let entry: ClipboardEntry
    let now: Date
    let isDark: Bool
    let primaryText: Color
    let secondaryText: Color
    let accentColor: Color
    let roseAccent: Color
    let isJustActioned: Bool
    let actionBadgeText: String
    let forceShowActions: Bool
    let sourceIcon: NSImage?

    let onSelect: () -> Void
    let onTranslate: () -> Void
    let onCreateNote: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false
    @State private var isHoveringDelete = false

    private var showActionBar: Bool {
        isHovering || forceShowActions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                HStack(alignment: .top, spacing: 11) {
                    leadingBadge

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(entry.text)
                            .font(.system(size: 12, weight: .regular, design: .rounded))
                            .foregroundStyle(primaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if entry.isTranslation, let translated = entry.translatedText {
                            Text(translated)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(accentColor)
                                .lineLimit(1)
                        }

                        HStack(spacing: 4) {
                            if entry.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(accentColor)
                            }
                            Text(Self.relativeTimeText(from: entry.createdAt, now: now))
                            Text("·")
                            Text("\(entry.charCount) 字符")
                            if entry.isTranslation {
                                Text("·")
                                Text("翻译")
                                    .foregroundStyle(accentColor.opacity(0.9))
                            } else if let appName = entry.sourceAppName, !appName.isEmpty {
                                Text("·")
                                Text(appName)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            if isJustActioned {
                                Text(actionBadgeText)
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(accentColor.opacity(isDark ? 0.24 : 0.16))
                                    .clipShape(Capsule())
                            }
                        }
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(secondaryText.opacity(0.82))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onSelect()
                }

                // 右侧常驻直接删除按钮（无需等悬停展开）
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isHoveringDelete ? roseAccent : secondaryText.opacity(isHovering ? 0.80 : 0.56))
                        .frame(width: 24, height: 24)
                        .background(
                            Circle().fill(
                                isHoveringDelete
                                    ? roseAccent.opacity(isDark ? 0.22 : 0.14)
                                    : Color.clear
                            )
                        )
                }
                .buttonStyle(.plain)
                .help("删除此条")
                .onHover { hovering in
                    isHoveringDelete = hovering
                }
            }
            .padding(.leading, 9)
            .padding(.trailing, 6)
            .padding(.vertical, 8)

            if showActionBar {
                Rectangle()
                    .fill(secondaryText.opacity(isDark ? 0.16 : 0.13))
                    .frame(height: 0.6)
                    .padding(.horizontal, 9)

                bottomActionBar
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(cardBorderColor, lineWidth: entry.isPinned ? 1.0 : 0.75)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }

    private var leadingBadge: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(
                        entry.isTranslation
                            ? accentColor.opacity(isDark ? 0.24 : 0.16)
                            : (isDark ? Color.white.opacity(0.09) : Color.white.opacity(0.55))
                    )
                    .frame(width: 28, height: 28)

                Text(entry.isTranslation ? "译" : "文")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(entry.isTranslation ? accentColor : secondaryText)
            }

            if let sourceIcon {
                Image(nsImage: sourceIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 13, height: 13)
                    .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isDark ? Color(white: 0.16, opacity: 0.88) : Color.white.opacity(0.78))
                            .padding(-0.8)
                    )
                    .offset(x: 2, y: 2)
            }
        }
        .padding(.top, 1)
    }

    private var bottomActionBar: some View {
        HStack(spacing: 6) {
            bottomTextButton(
                label: "翻译",
                tint: accentColor,
                action: onTranslate
            )

            bottomTextButton(
                label: "存便签",
                tint: primaryText,
                action: onCreateNote
            )

            Spacer(minLength: 4)

            // 置顶：纯图标
            Button(action: onTogglePin) {
                Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(entry.isPinned ? accentColor : secondaryText)
                    .frame(width: 24, height: 22)
                    .background(
                        Capsule().fill(
                            entry.isPinned
                                ? accentColor.opacity(isDark ? 0.18 : 0.13)
                                : primaryText.opacity(isDark ? 0.08 : 0.06)
                        )
                    )
            }
            .buttonStyle(.plain)
            .help(entry.isPinned ? "取消置顶" : "置顶此条")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
    }

    private func bottomTextButton(
        label: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(tint.opacity(0.92))
                .padding(.horizontal, 8.5)
                .padding(.vertical, 3.5)
                .background(tint.opacity(isDark ? 0.14 : 0.10))
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var cardBackground: Color {
        if isJustActioned {
            return accentColor.opacity(isDark ? 0.18 : 0.12)
        }
        if showActionBar {
            return isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.62)
        }
        if entry.isPinned {
            return isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.54)
        }
        return isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.42)
    }

    private var cardBorderColor: Color {
        if entry.isPinned {
            return accentColor.opacity(isDark ? 0.35 : 0.32)
        }
        return Color.white.opacity(isDark ? 0.10 : 0.58)
    }

    private static func relativeTimeText(from date: Date, now: Date) -> String {
        let interval = max(0, now.timeIntervalSince(date))
        if interval < 45 {
            return "刚刚"
        }
        if interval < 3600 {
            let mins = Int(interval / 60)
            return "\(max(1, mins))分钟前"
        }
        if interval < 86400 {
            let hours = Int(interval / 3600)
            return "\(max(1, hours))小时前"
        }
        if interval < 172800 {
            return "昨天"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        return formatter.string(from: date)
    }
}
