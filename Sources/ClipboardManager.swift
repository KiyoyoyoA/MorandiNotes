import AppKit
import ApplicationServices
import Carbon
import Foundation

/// 辅助功能权限检查与向当前光标应用发送 ⌘V 的自动粘贴助手
enum AutoPasteHelper {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func sendCommandV() {
        DispatchQueue.global(qos: .userInteractive).async {
            let source = CGEventSource(stateID: .hidSystemState)
                ?? CGEventSource(stateID: .combinedSessionState)
            guard let source else { return }
            let commandKey = CGKeyCode(kVK_Command)
            let vKey = CGKeyCode(kVK_ANSI_V)
            guard let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: true),
                  let vDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
                  let vUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false),
                  let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: false) else {
                return
            }
            vDown.flags = .maskCommand
            vUp.flags = .maskCommand
            cmdUp.flags = []

            cmdDown.post(tap: .cghidEventTap)
            usleep(12_000)
            vDown.post(tap: .cghidEventTap)
            usleep(15_000)
            vUp.post(tap: .cghidEventTap)
            usleep(12_000)
            cmdUp.post(tap: .cghidEventTap)
        }
    }
}

/// 纯文字剪贴板历史条目（含普通文本与翻译记录）
struct ClipboardEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var text: String
    var translatedText: String?
    var isTranslation: Bool
    var sourceAppName: String?
    var sourceBundleID: String?
    var isPinned: Bool
    var createdAt: Date

    var charCount: Int { text.count }

    enum CodingKeys: String, CodingKey {
        case id, text, translatedText, isTranslation
        case sourceAppName, sourceBundleID, isPinned, createdAt
    }

    init(
        id: UUID = UUID(),
        text: String,
        translatedText: String? = nil,
        isTranslation: Bool = false,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        isPinned: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.translatedText = translatedText
        self.isTranslation = isTranslation
        self.sourceAppName = sourceAppName
        self.sourceBundleID = sourceBundleID
        self.isPinned = isPinned
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        translatedText = try c.decodeIfPresent(String.self, forKey: .translatedText)
        isTranslation = try c.decodeIfPresent(Bool.self, forKey: .isTranslation) ?? false
        sourceAppName = try c.decodeIfPresent(String.self, forKey: .sourceAppName)
        sourceBundleID = try c.decodeIfPresent(String.self, forKey: .sourceBundleID)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

/// 纯文字剪贴板管理器（轻量轮询 NSPasteboard.general.changeCount，支持自定义持久化保留条数）
@MainActor
final class ClipboardManager: ObservableObject {
    static let shared = ClipboardManager()
    static let availableLimits: [Int] = [30, 50, 80, 150, 300]

    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var maxEntryCount: Int

    private let maxCharacterLimit = 20_000
    private let storageURL: URL
    private let isPreviewOnly: Bool

    private var pollTimer: Timer?
    private var lastChangeCount: Int = 0
    private var ignoredChangeCount: Int?
    private var iconCache: [String: NSImage] = [:]

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MorandiNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("clipboard.json")
        self.isPreviewOnly = false
        self.maxEntryCount = Self.clampedLimit(NotesStore.shared.settings.clipboardMaxCount)
        self.lastChangeCount = NSPasteboard.general.changeCount
        load()
    }

    private init(previewEntries: [ClipboardEntry]) {
        self.storageURL = FileManager.default.temporaryDirectory.appendingPathComponent("morandi_preview_clipboard.json")
        self.isPreviewOnly = true
        self.maxEntryCount = 80
        self.entries = previewEntries
        normalizeAndTrim()
    }

    private static func clampedLimit(_ value: Int) -> Int {
        min(max(value, 10), 500)
    }

    func updateMaxEntryCount(_ newLimit: Int) {
        maxEntryCount = Self.clampedLimit(newLimit)
        normalizeAndTrim()
        save()
    }

    static func makePreview(entries: [ClipboardEntry]) -> ClipboardManager {
        ClipboardManager(previewEntries: entries)
    }

    // MARK: - 剪贴板监听

    func startMonitoring() {
        guard pollTimer == nil else { return }
        lastChangeCount = NSPasteboard.general.changeCount

        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollPasteboard()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func pollPasteboard() {
        let pb = NSPasteboard.general
        let currentCount = pb.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount

        // 跳过本 App 主动写入的剪贴板更新，避免克隆重复条目
        if let ignored = ignoredChangeCount, ignored == currentCount {
            ignoredChangeCount = nil
            return
        }

        guard let text = extractPureText(from: pb) else { return }
        let frontApp = NSWorkspace.shared.frontmostApplication
        captureExternalText(
            text,
            sourceAppName: frontApp?.localizedName,
            sourceBundleID: frontApp?.bundleIdentifier
        )
    }

    /// 供监听与自测共用的纯文本入库逻辑
    func captureExternalText(
        _ rawText: String,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil
    ) {
        let normalized = sanitizeText(rawText)
        guard !normalized.isEmpty else { return }

        // 若新复制的文字与已有某条非翻译文本完全相同，将其移至顶部更新时间戳与来源 App
        if let idx = entries.firstIndex(where: { !$0.isTranslation && $0.text == normalized }) {
            var item = entries[idx]
            item.createdAt = Date()
            if let sourceAppName, !sourceAppName.isEmpty {
                item.sourceAppName = sourceAppName
            }
            if let sourceBundleID, !sourceBundleID.isEmpty {
                item.sourceBundleID = sourceBundleID
            }
            entries[idx] = item
        } else {
            let entry = ClipboardEntry(
                text: normalized,
                translatedText: nil,
                isTranslation: false,
                sourceAppName: sourceAppName,
                sourceBundleID: sourceBundleID,
                isPinned: false,
                createdAt: Date()
            )
            entries.insert(entry, at: 0)
        }

        normalizeAndTrim()
        save()
    }

    // MARK: - 对外操作

    func copyToPasteboard(_ text: String, promoteEntryID: UUID? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        let newCount = pb.changeCount
        lastChangeCount = newCount
        ignoredChangeCount = newCount

        if let promoteEntryID,
           let idx = entries.firstIndex(where: { $0.id == promoteEntryID }) {
            var item = entries[idx]
            item.createdAt = Date()
            entries[idx] = item
            normalizeAndTrim()
            save()
        }
    }

    func recordTranslation(source: String, translated: String) {
        let cleanSource = sanitizeText(source)
        let cleanTranslated = sanitizeText(translated)
        guard !cleanSource.isEmpty, !cleanTranslated.isEmpty else { return }

        // 优先更新已存在的同原文翻译条目，其次升级同原文普通条目，并清理同原文冗余普通条目避免重复刷屏
        if let idx = entries.firstIndex(where: { $0.isTranslation && $0.text == cleanSource }) {
            var item = entries[idx]
            item.translatedText = cleanTranslated
            item.createdAt = Date()
            entries[idx] = item
            entries.removeAll { !$0.isTranslation && $0.text == cleanSource }
        } else if let idx = entries.firstIndex(where: { !$0.isTranslation && $0.text == cleanSource }) {
            var item = entries[idx]
            item.isTranslation = true
            item.translatedText = cleanTranslated
            item.createdAt = Date()
            entries[idx] = item
        } else {
            let entry = ClipboardEntry(
                text: cleanSource,
                translatedText: cleanTranslated,
                isTranslation: true,
                sourceAppName: "MorandiNotes",
                sourceBundleID: Bundle.main.bundleIdentifier ?? "com.local.MorandiNotes",
                isPinned: false,
                createdAt: Date()
            )
            entries.insert(entry, at: 0)
        }

        normalizeAndTrim()
        save()
    }

    func togglePin(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].isPinned.toggle()
        normalizeAndTrim()
        save()
    }

    func delete(id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    func clearUnpinned() {
        entries.removeAll { !$0.isPinned }
        save()
    }

    func currentPasteboardString() -> String? {
        extractPureText(from: NSPasteboard.general)
    }

    func appIcon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = iconCache[bundleID] {
            return cached
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        icon.size = NSSize(width: 16, height: 16)
        iconCache[bundleID] = icon
        return icon
    }

    // MARK: - 纯文字过滤与持久化

    private func extractPureText(from pasteboard: NSPasteboard) -> String? {
        let types = pasteboard.types ?? []
        // 拒绝文件 URL / 纯图片剪贴板，避免 Finder 复制文件或截图污染纯文字列表
        if types.contains(.fileURL) {
            return nil
        }
        let imageOnlyTypes: [NSPasteboard.PasteboardType] = [
            .png,
            .tiff,
            NSPasteboard.PasteboardType("public.jpeg")
        ]
        let hasImage = imageOnlyTypes.contains(where: { types.contains($0) })
        let hasText = types.contains(.string) || types.contains(NSPasteboard.PasteboardType("public.utf8-plain-text"))
        if hasImage && !hasText {
            return nil
        }
        guard let raw = pasteboard.string(forType: .string) else {
            return nil
        }
        let clean = sanitizeText(raw)
        return clean.isEmpty ? nil : clean
    }

    private func sanitizeText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.count > maxCharacterLimit {
            return String(trimmed.prefix(maxCharacterLimit))
        }
        return trimmed
    }

    private func normalizeAndTrim() {
        // 置顶项在前，同组按时间倒序排列
        entries.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.createdAt > rhs.createdAt
        }

        if entries.count > maxEntryCount {
            let pinned = entries.filter { $0.isPinned }
            let unpinned = entries.filter { !$0.isPinned }
            let allowedUnpinned = max(0, maxEntryCount - pinned.count)
            entries = Array(pinned.prefix(maxEntryCount)) + Array(unpinned.prefix(allowedUnpinned))
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([ClipboardEntry].self, from: data) {
            self.entries = decoded
            normalizeAndTrim()
        }
    }

    func save() {
        guard !isPreviewOnly else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
