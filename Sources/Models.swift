import SwiftUI
import AppKit

/// 莫兰迪色系主题枚举（每款均针对 Light / Dark 日夜模式精细调校）
enum MorandiPalette: String, Codable, CaseIterable, Identifiable {
    case oatCream      // 燕麦奶霜
    case mistBlue      // 雾霭灰蓝
    case dustyRose     // 干枯玫瑰
    case sageGreen     // 鼠尾草绿
    case warmTaupe     // 焦糖奶咖
    case mutedLavender // 烟雨暮紫

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .oatCream: return "燕麦奶霜"
        case .mistBlue: return "雾霭灰蓝"
        case .dustyRose: return "干枯玫瑰"
        case .sageGreen: return "鼠尾草绿"
        case .warmTaupe: return "焦糖奶咖"
        case .mutedLavender: return "烟雨暮紫"
        }
    }

    /// 色块指示器纯色
    var swatchColor: Color {
        switch self {
        case .oatCream:      return Color(red: 0.87, green: 0.84, blue: 0.78)
        case .mistBlue:      return Color(red: 0.65, green: 0.73, blue: 0.79)
        case .dustyRose:     return Color(red: 0.82, green: 0.68, blue: 0.69)
        case .sageGreen:     return Color(red: 0.68, green: 0.75, blue: 0.69)
        case .warmTaupe:     return Color(red: 0.76, green: 0.69, blue: 0.63)
        case .mutedLavender: return Color(red: 0.73, green: 0.70, blue: 0.79)
        }
    }

    /// 磨砂毛玻璃之上叠加的莫兰迪氛围层颜色（随日夜模式切换，兼容旧版 macOS 回退）
    func tintColor(isDark: Bool) -> Color {
        if isDark {
            switch self {
            case .oatCream:      return Color(red: 0.24, green: 0.22, blue: 0.19)
            case .mistBlue:      return Color(red: 0.16, green: 0.21, blue: 0.26)
            case .dustyRose:     return Color(red: 0.26, green: 0.18, blue: 0.20)
            case .sageGreen:     return Color(red: 0.17, green: 0.23, blue: 0.19)
            case .warmTaupe:     return Color(red: 0.24, green: 0.20, blue: 0.17)
            case .mutedLavender: return Color(red: 0.21, green: 0.19, blue: 0.26)
            }
        } else {
            switch self {
            case .oatCream:      return Color(red: 0.94, green: 0.91, blue: 0.86)
            case .mistBlue:      return Color(red: 0.82, green: 0.87, blue: 0.91)
            case .dustyRose:     return Color(red: 0.92, green: 0.83, blue: 0.84)
            case .sageGreen:     return Color(red: 0.83, green: 0.88, blue: 0.84)
            case .warmTaupe:     return Color(red: 0.89, green: 0.84, blue: 0.79)
            case .mutedLavender: return Color(red: 0.87, green: 0.85, blue: 0.91)
            }
        }
    }

    /// 专供 macOS 26+ NSGlassEffectView(.clear) 的光学染色（去白粉灰感，透出干净彩色琉璃光）
    func opticalGlassTintColor(isDark: Bool) -> NSColor {
        if isDark {
            switch self {
            case .oatCream:      return NSColor(red: 0.44, green: 0.39, blue: 0.31, alpha: 1.0)
            case .mistBlue:      return NSColor(red: 0.24, green: 0.41, blue: 0.56, alpha: 1.0)
            case .dustyRose:     return NSColor(red: 0.54, green: 0.31, blue: 0.35, alpha: 1.0)
            case .sageGreen:     return NSColor(red: 0.28, green: 0.45, blue: 0.33, alpha: 1.0)
            case .warmTaupe:     return NSColor(red: 0.47, green: 0.36, blue: 0.28, alpha: 1.0)
            case .mutedLavender: return NSColor(red: 0.39, green: 0.33, blue: 0.54, alpha: 1.0)
            }
        } else {
            switch self {
            case .oatCream:      return NSColor(red: 0.87, green: 0.81, blue: 0.72, alpha: 1.0)
            case .mistBlue:      return NSColor(red: 0.50, green: 0.68, blue: 0.82, alpha: 1.0)
            case .dustyRose:     return NSColor(red: 0.83, green: 0.59, blue: 0.62, alpha: 1.0)
            case .sageGreen:     return NSColor(red: 0.56, green: 0.73, blue: 0.59, alpha: 1.0)
            case .warmTaupe:     return NSColor(red: 0.77, green: 0.66, blue: 0.56, alpha: 1.0)
            case .mutedLavender: return NSColor(red: 0.68, green: 0.63, blue: 0.82, alpha: 1.0)
            }
        }
    }

    /// 专供 macOS 26+ NSGlassEffectView(.regular) 的莫兰迪轻薄柔光罩色（低饱和奶雾质感，不闷不灰）
    func luminousGlazeColor(isDark: Bool) -> Color {
        if isDark {
            switch self {
            case .oatCream:      return Color(red: 0.26, green: 0.23, blue: 0.19)
            case .mistBlue:      return Color(red: 0.15, green: 0.23, blue: 0.31)
            case .dustyRose:     return Color(red: 0.29, green: 0.18, blue: 0.21)
            case .sageGreen:     return Color(red: 0.17, green: 0.25, blue: 0.20)
            case .warmTaupe:     return Color(red: 0.27, green: 0.21, blue: 0.17)
            case .mutedLavender: return Color(red: 0.22, green: 0.19, blue: 0.30)
            }
        } else {
            switch self {
            case .oatCream:      return Color(red: 0.95, green: 0.91, blue: 0.85)
            case .mistBlue:      return Color(red: 0.79, green: 0.86, blue: 0.92)
            case .dustyRose:     return Color(red: 0.93, green: 0.82, blue: 0.84)
            case .sageGreen:     return Color(red: 0.81, green: 0.88, blue: 0.82)
            case .warmTaupe:     return Color(red: 0.90, green: 0.84, blue: 0.78)
            case .mutedLavender: return Color(red: 0.86, green: 0.84, blue: 0.93)
            }
        }
    }

    /// 主文字颜色（针对液态玻璃背景优化对比度）
    func textColor(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.95, green: 0.95, blue: 0.96)
            : Color(red: 0.14, green: 0.15, blue: 0.19)
    }

    /// 次级辅助文字 / 图标颜色
    func secondaryTextColor(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.75, green: 0.76, blue: 0.80)
            : Color(red: 0.36, green: 0.38, blue: 0.44)
    }

    /// 强调色（用于光标、高亮按钮、吸附把手条指示点）
    func accentColor(isDark: Bool) -> Color {
        if isDark {
            switch self {
            case .oatCream:      return Color(red: 0.85, green: 0.79, blue: 0.68)
            case .mistBlue:      return Color(red: 0.62, green: 0.76, blue: 0.86)
            case .dustyRose:     return Color(red: 0.86, green: 0.66, blue: 0.68)
            case .sageGreen:     return Color(red: 0.66, green: 0.80, blue: 0.69)
            case .warmTaupe:     return Color(red: 0.82, green: 0.71, blue: 0.62)
            case .mutedLavender: return Color(red: 0.76, green: 0.71, blue: 0.87)
            }
        } else {
            switch self {
            case .oatCream:      return Color(red: 0.58, green: 0.50, blue: 0.39)
            case .mistBlue:      return Color(red: 0.34, green: 0.49, blue: 0.61)
            case .dustyRose:     return Color(red: 0.66, green: 0.42, blue: 0.45)
            case .sageGreen:     return Color(red: 0.37, green: 0.52, blue: 0.40)
            case .warmTaupe:     return Color(red: 0.56, green: 0.45, blue: 0.36)
            case .mutedLavender: return Color(red: 0.49, green: 0.43, blue: 0.61)
            }
        }
    }
}

/// 窗口吸附方向
enum DockEdge: String, Codable {
    case none
    case left
    case right
    case top
    case bottom
}

/// 日夜外观偏好
enum AppAppearanceMode: String, Codable, CaseIterable {
    case system
    case light
    case dark

    var displayName: String {
        switch self {
        case .system: return "跟随系统日夜模式"
        case .light:  return "始终浅色"
        case .dark:   return "始终深色"
        }
    }
}

/// 单张便签附带的本地图片记录
struct NoteImageAttachment: Identifiable, Codable, Equatable {
    var id: UUID
    var filename: String
    var label: String
    var createdAt: Date

    init(id: UUID = UUID(), filename: String, label: String, createdAt: Date = Date()) {
        self.id = id
        self.filename = filename
        self.label = label
        self.createdAt = createdAt
    }
}

/// 便签图片本地文件与内存缓存管理器（存储在 Application Support/MorandiNotes/images）
@MainActor
final class NoteImageStore {
    static let shared = NoteImageStore()

    private let cache = NSCache<NSString, NSImage>()
    let imagesDir: URL

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport
            .appendingPathComponent("MorandiNotes", isDirectory: true)
            .appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.imagesDir = dir
        cache.countLimit = 80
    }

    func fileURL(for attachment: NoteImageAttachment) -> URL {
        imagesDir.appendingPathComponent(attachment.filename)
    }

    func loadImage(for attachment: NoteImageAttachment) -> NSImage? {
        let key = attachment.filename as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let url = fileURL(for: attachment)
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func saveImage(_ image: NSImage, label: String = "截图") -> NoteImageAttachment? {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        let id = UUID()
        let filename = "\(id.uuidString).png"
        let dest = imagesDir.appendingPathComponent(filename)
        do {
            try pngData.write(to: dest, options: .atomic)
            cache.setObject(image, forKey: filename as NSString)
            let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
            return NoteImageAttachment(
                id: id,
                filename: filename,
                label: cleanLabel.isEmpty ? "图片" : cleanLabel
            )
        } catch {
            return nil
        }
    }

    func saveImageData(_ data: Data, label: String = "图片") -> NoteImageAttachment? {
        guard let image = NSImage(data: data) else { return nil }
        return saveImage(image, label: label)
    }

    func saveImageFile(from sourceURL: URL) -> NoteImageAttachment? {
        guard let image = NSImage(contentsOf: sourceURL) else { return nil }
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        return saveImage(image, label: baseName.isEmpty ? "图片" : baseName)
    }

    func deleteImage(for attachment: NoteImageAttachment) {
        cache.removeObject(forKey: attachment.filename as NSString)
        try? FileManager.default.removeItem(at: fileURL(for: attachment))
    }

    nonisolated static func isImageFileURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "tiff", "tif", "bmp"].contains(ext)
    }
}

/// 单张便签的数据模型
struct StickyNote: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var content: String
    var palette: MorandiPalette
    var isPinned: Bool
    var opacityLevel: Double       // 莫兰迪底色不透明度 (0.25 ~ 0.88)，其余由原生磨砂毛玻璃填充
    var fontSize: Double
    var frameX: Double
    var frameY: Double
    var frameWidth: Double
    var frameHeight: Double
    var dockedEdge: DockEdge
    var isChecklistMode: Bool
    var images: [NoteImageAttachment]
    var createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, content, palette, isPinned, opacityLevel, fontSize
        case frameX, frameY, frameWidth, frameHeight, dockedEdge
        case isChecklistMode, images, createdAt, updatedAt
    }

    init(
        id: UUID = UUID(),
        title: String = "",
        content: String = "",
        palette: MorandiPalette = .mistBlue,
        isPinned: Bool = true,
        opacityLevel: Double = 0.52,
        fontSize: Double = 14,
        frameX: Double = 220,
        frameY: Double = 260,
        frameWidth: Double = 280,
        frameHeight: Double = 320,
        dockedEdge: DockEdge = .none,
        isChecklistMode: Bool = false,
        images: [NoteImageAttachment] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.palette = palette
        self.isPinned = isPinned
        self.opacityLevel = opacityLevel
        self.fontSize = fontSize
        self.frameX = frameX
        self.frameY = frameY
        self.frameWidth = frameWidth
        self.frameHeight = frameHeight
        self.dockedEdge = dockedEdge
        self.isChecklistMode = isChecklistMode
        self.images = images
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        palette = try c.decodeIfPresent(MorandiPalette.self, forKey: .palette) ?? .mistBlue
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? true
        opacityLevel = try c.decodeIfPresent(Double.self, forKey: .opacityLevel) ?? 0.52
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 14
        frameX = try c.decodeIfPresent(Double.self, forKey: .frameX) ?? 220
        frameY = try c.decodeIfPresent(Double.self, forKey: .frameY) ?? 260
        frameWidth = try c.decodeIfPresent(Double.self, forKey: .frameWidth) ?? 280
        frameHeight = try c.decodeIfPresent(Double.self, forKey: .frameHeight) ?? 320
        dockedEdge = try c.decodeIfPresent(DockEdge.self, forKey: .dockedEdge) ?? .none
        isChecklistMode = try c.decodeIfPresent(Bool.self, forKey: .isChecklistMode) ?? false
        images = try c.decodeIfPresent([NoteImageAttachment].self, forKey: .images) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    var rect: NSRect {
        get { NSRect(x: frameX, y: frameY, width: frameWidth, height: frameHeight) }
        set {
            frameX = newValue.origin.x
            frameY = newValue.origin.y
            frameWidth = max(210, newValue.size.width)
            frameHeight = max(170, newValue.size.height)
        }
    }
}

/// 持久化配置（包括外观偏好、闪念胶囊位置、录音模式、翻译语言偏好等）
struct AppSettings: Codable {
    var appearanceMode: AppAppearanceMode = .system
    var capsuleX: Double?
    var capsuleY: Double?
    var capsuleVisible: Bool = true
    var capsuleCollapsed: Bool = false
    var voiceCreatesNewNote: Bool = true
    var translationSourceLanguage: TranslationLanguage = .auto
    var translationTargetLanguage: TranslationLanguage = .systemDefault
    var aiTranslation: AITranslationConfig = AITranslationConfig()
    var clipboardMaxCount: Int = 80
    var clipboardAutoPaste: Bool = false

    enum CodingKeys: String, CodingKey {
        case appearanceMode
        case capsuleX
        case capsuleY
        case capsuleVisible
        case capsuleCollapsed
        case voiceCreatesNewNote
        case translationSourceLanguage
        case translationTargetLanguage
        case aiTranslation
        case clipboardMaxCount
        case clipboardAutoPaste
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appearanceMode = try c.decodeIfPresent(AppAppearanceMode.self, forKey: .appearanceMode) ?? .system
        capsuleX = try c.decodeIfPresent(Double.self, forKey: .capsuleX)
        capsuleY = try c.decodeIfPresent(Double.self, forKey: .capsuleY)
        capsuleVisible = try c.decodeIfPresent(Bool.self, forKey: .capsuleVisible) ?? true
        capsuleCollapsed = try c.decodeIfPresent(Bool.self, forKey: .capsuleCollapsed) ?? false
        voiceCreatesNewNote = try c.decodeIfPresent(Bool.self, forKey: .voiceCreatesNewNote) ?? true
        translationSourceLanguage = try c.decodeIfPresent(TranslationLanguage.self, forKey: .translationSourceLanguage) ?? .auto
        translationTargetLanguage = try c.decodeIfPresent(TranslationLanguage.self, forKey: .translationTargetLanguage) ?? .systemDefault
        aiTranslation = try c.decodeIfPresent(AITranslationConfig.self, forKey: .aiTranslation) ?? AITranslationConfig()
        let rawLimit = try c.decodeIfPresent(Int.self, forKey: .clipboardMaxCount) ?? 80
        clipboardMaxCount = min(max(rawLimit, 10), 500)
        clipboardAutoPaste = try c.decodeIfPresent(Bool.self, forKey: .clipboardAutoPaste) ?? false
    }
}

/// 数据仓库，负责便签及设置的实时加载与保存
@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()

    @Published var notes: [StickyNote] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var activeEditingNoteID: UUID?
    @Published var recordingNoteID: UUID?
    @Published var aiKeyConfiguredProviders: Set<AITranslationProvider> = []

    var activeAIProviderBadge: String? {
        let config = settings.aiTranslation
        guard config.enabled else { return nil }
        guard aiKeyConfiguredProviders.contains(config.activeProvider) else { return nil }
        return config.activeProvider.shortName
    }

    func updateAIKeyPresence(_ present: Bool, for provider: AITranslationProvider) {
        if present {
            aiKeyConfiguredProviders.insert(provider)
        } else {
            aiKeyConfiguredProviders.remove(provider)
        }
    }

    func syncAIKeyPresence(for provider: AITranslationProvider) {
        let present = TranslationKeychainStore.hasAPIKey(for: provider)
        updateAIKeyPresence(present, for: provider)
    }

    private let notesFileURL: URL
    private let settingsFileURL: URL
    private var saveWorkItem: DispatchWorkItem?

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MorandiNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.notesFileURL = dir.appendingPathComponent("notes.json")
        self.settingsFileURL = dir.appendingPathComponent("settings.json")
        load()
    }

    func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: settingsFileURL),
           let loadedSettings = try? decoder.decode(AppSettings.self, from: data) {
            self.settings = loadedSettings
        }
        if settings.aiTranslation.enabled {
            syncAIKeyPresence(for: settings.aiTranslation.activeProvider)
        }

        if let data = try? Data(contentsOf: notesFileURL),
           let loadedNotes = try? decoder.decode([StickyNote].self, from: data),
           !loadedNotes.isEmpty {
            self.notes = loadedNotes
        } else {
            // 首次打开：创建一张优雅的欢迎引导便签
            let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let welcome = StickyNote(
                title: "莫兰迪手记",
                content: """
                欢迎使用 MorandiNotes ✨

                • 磨砂通透：拖动顶部滑块调节毛玻璃通透度
                • 日夜随行：自动配合 macOS 深浅外观切换
                • 边缘吸附：拖到屏幕左/右/上边缘自动收起，悬停即现
                • 置顶悬浮：点右上角图钉📌可永远浮在最前
                • 闪念胶囊：点击底部胶囊麦克风（或按 ⌥Space）随时语音记灵感
                """,
                palette: .mistBlue,
                isPinned: true,
                opacityLevel: 0.50,
                fontSize: 13.5,
                frameX: screenFrame.midX - 155,
                frameY: screenFrame.midY - 120,
                frameWidth: 310,
                frameHeight: 310
            )
            self.notes = [welcome]
            saveImmediately()
        }
    }

    func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.saveImmediately()
            }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    func saveImmediately() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        if let data = try? encoder.encode(notes) {
            try? data.write(to: notesFileURL, options: .atomic)
        }
        if let sData = try? encoder.encode(settings) {
            try? sData.write(to: settingsFileURL, options: .atomic)
        }
    }

    func createNote(
        title: String = "",
        content: String = "",
        palette: MorandiPalette? = nil,
        near origin: NSPoint? = nil
    ) -> StickyNote {
        let chosenPalette = palette ?? MorandiPalette.allCases.randomElement() ?? .oatCream
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let offset = Double((notes.count % 6) * 26)
        let x = origin?.x ?? (screenFrame.midX - 140 + offset)
        let y = origin?.y ?? (screenFrame.midY - 140 - offset)

        let note = StickyNote(
            title: title,
            content: content,
            palette: chosenPalette,
            isPinned: true,
            opacityLevel: 0.52,
            fontSize: 14,
            frameX: min(max(screenFrame.minX + 40, x), screenFrame.maxX - 310),
            frameY: min(max(screenFrame.minY + 60, y), screenFrame.maxY - 320),
            frameWidth: 280,
            frameHeight: 300
        )
        notes.append(note)
        saveImmediately()
        return note
    }

    func updateNote(_ note: StickyNote) {
        if let idx = notes.firstIndex(where: { $0.id == note.id }) {
            var updated = note
            updated.updatedAt = Date()
            notes[idx] = updated
            scheduleSave()
        }
    }

    func appendVoiceText(_ text: String, to noteID: UUID) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        var note = notes[idx]
        let lineToAdd = note.isChecklistMode ? "- [ ] \(trimmed)" : trimmed
        if note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            note.content = lineToAdd
        } else {
            note.content += (note.content.hasSuffix("\n") ? "" : "\n") + lineToAdd
        }
        note.updatedAt = Date()
        notes[idx] = note
        saveImmediately()
    }

    func addImageAttachment(_ attachment: NoteImageAttachment, to noteID: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        var note = notes[idx]
        note.images.append(attachment)
        note.updatedAt = Date()
        notes[idx] = note
        saveImmediately()
    }

    func removeImageAttachment(attachmentID: UUID, from noteID: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        var note = notes[idx]
        if let target = note.images.first(where: { $0.id == attachmentID }) {
            NoteImageStore.shared.deleteImage(for: target)
        }
        note.images.removeAll { $0.id == attachmentID }
        note.updatedAt = Date()
        notes[idx] = note
        saveImmediately()
    }

    func deleteNote(id: UUID) {
        if let existing = notes.first(where: { $0.id == id }) {
            for img in existing.images {
                NoteImageStore.shared.deleteImage(for: img)
            }
        }
        notes.removeAll { $0.id == id }
        saveImmediately()
    }
}

/// 从便签正文提取出的可一键打开链接
struct ExtractedNoteLink: Identifiable, Equatable {
    let id: String
    let url: URL
    let label: String
    let rawURLString: String
}

/// 网址智能提取工具（自动识别相邻说明行作为友好名称，否则显示域名）
enum NoteLinkExtractor {
    static func extractLinks(from content: String) -> [ExtractedNoteLink] {
        let lines = content.components(separatedBy: .newlines)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }

        var results: [ExtractedNoteLink] = []
        var seen = Set<String>()

        for (lineIdx, rawLine) in lines.enumerated() {
            let nsLine = rawLine as NSString
            let matches = detector.matches(in: rawLine, options: [], range: NSRange(location: 0, length: nsLine.length))
            for match in matches {
                guard let url = match.url,
                      let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else { continue }

                let rawURL = nsLine.substring(with: match.range)
                let key = url.absoluteString
                if seen.contains(key) { continue }
                seen.insert(key)

                // 优先取同行去除 URL 后的说明文字
                let remainingOnLine = rawLine
                    .replacingOccurrences(of: rawURL, with: "")
                    .replacingOccurrences(of: "- [ ]", with: "")
                    .replacingOccurrences(of: "- [x]", with: "")
                    .replacingOccurrences(of: "- [X]", with: "")
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":：-•·()[]（）")))

                var label = ""
                if !remainingOnLine.isEmpty && remainingOnLine.count <= 26 {
                    label = remainingOnLine
                } else if lineIdx + 1 < lines.count {
                    // 若下一行是简短纯文本说明（不含链接），自动用作链接名称
                    let nextLine = lines[lineIdx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !nextLine.isEmpty && nextLine.count <= 24 && firstURL(in: nextLine) == nil {
                        label = nextLine
                            .replacingOccurrences(of: "- [ ] ", with: "")
                            .replacingOccurrences(of: "- [x] ", with: "")
                            .trimmingCharacters(in: CharacterSet(charactersIn: "# "))
                    }
                }

                if label.isEmpty {
                    let host = (url.host ?? rawURL).replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
                    label = host
                }

                results.append(ExtractedNoteLink(id: key, url: url, label: label, rawURLString: rawURL))
            }
        }
        return results
    }

    static func firstURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let nsText = text as NSString
        let matches = detector.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        for match in matches {
            if let url = match.url,
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                return url
            }
        }
        return nil
    }
}

/// 开机自启（LaunchAgent）管理器
enum LaunchAtLoginManager {
    static let label = "com.local.MorandiNotes"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        let fm = FileManager.default
        if !enabled {
            try? fm.removeItem(at: plistURL)
            return true
        }

        let installedExec = "/Applications/MorandiNotes.app/Contents/MacOS/MorandiNotes"
        let execPath = fm.fileExists(atPath: installedExec)
            ? installedExec
            : (Bundle.main.executablePath ?? installedExec)

        let plistDict: [String: Any] = [
            "Label": label,
            "ProgramArguments": [execPath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]

        do {
            try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

/// 单行 Markdown 内容解析结构
struct MarkdownNoteLine: Identifiable, Equatable {
    let id: Int
    var isTask: Bool
    var indent: String
    var isChecked: Bool
    var text: String
}

/// Markdown 清单（`- [ ]` / `- [x]`）解析与序列化工具
enum MarkdownChecklistHelper {
    /// 解析文本为逐行结构
    static func parse(_ content: String) -> [MarkdownNoteLine] {
        let rawLines = content.components(separatedBy: "\n")
        return rawLines.enumerated().map { idx, line in
            if let parsed = parseTaskLine(line) {
                return MarkdownNoteLine(
                    id: idx,
                    isTask: true,
                    indent: parsed.indent,
                    isChecked: parsed.checked,
                    text: parsed.body
                )
            } else {
                return MarkdownNoteLine(
                    id: idx,
                    isTask: false,
                    indent: "",
                    isChecked: false,
                    text: line
                )
            }
        }
    }

    /// 序列化回标准 Markdown 字符串
    static func serialize(_ lines: [MarkdownNoteLine]) -> String {
        lines.map { line in
            if line.isTask {
                let mark = line.isChecked ? "x" : " "
                return "\(line.indent)- [\(mark)] \(line.text)"
            } else {
                return line.text
            }
        }.joined(separator: "\n")
    }

    static func hasMarkdownTasks(_ content: String) -> Bool {
        content.components(separatedBy: "\n").contains { parseTaskLine($0) != nil }
    }

    static func progress(in content: String) -> (done: Int, total: Int) {
        let tasks = parse(content).filter { $0.isTask }
        let done = tasks.filter { $0.isChecked }.count
        return (done, tasks.count)
    }

    private static func parseTaskLine(_ line: String) -> (indent: String, checked: Bool, body: String)? {
        // 支持 "- [ ] xxx", "- [x] xxx", "- [X] xxx", "* [ ] xxx" 以及前导空格缩进
        var idx = line.startIndex
        while idx < line.endIndex && (line[idx] == " " || line[idx] == "\t") {
            idx = line.index(after: idx)
        }
        let indent = String(line[..<idx])
        let rest = line[idx...]

        let prefixes: [(String, Bool)] = [
            ("- [ ] ", false),
            ("- [x] ", true),
            ("- [X] ", true),
            ("* [ ] ", false),
            ("* [x] ", true),
            ("* [X] ", true),
            ("- [ ]", false),
            ("- [x]", true),
            ("- [X]", true)
        ]

        for (prefix, checked) in prefixes {
            if rest.hasPrefix(prefix) {
                let body = String(rest.dropFirst(prefix.count))
                return (indent, checked, body)
            }
        }
        return nil
    }
}
