import Foundation

/// 全球常用翻译语言（支持自动识别与系统默认语言自适应）
enum TranslationLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "auto"
    case systemDefault = "system"
    case zhCN = "zh-CN"
    case zhTW = "zh-TW"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case fr = "fr"
    case de = "de"
    case es = "es"
    case ru = "ru"
    case pt = "pt"
    case it = "it"
    case ar = "ar"
    case th = "th"
    case vi = "vi"

    var id: String { rawValue }

    /// 供源语言与目标语言共同选择的具体语言列表
    static let concreteLanguages: [TranslationLanguage] = [
        .zhCN, .zhTW, .en, .ja, .ko, .fr, .de, .es, .ru, .pt, .it, .ar, .th, .vi
    ]

    static let sourceOptions: [TranslationLanguage] = [.auto] + concreteLanguages
    static let targetOptions: [TranslationLanguage] = [.systemDefault] + concreteLanguages

    var displayName: String {
        switch self {
        case .auto:          return "自动识别"
        case .systemDefault: return "跟随系统（\(Self.resolvedSystemLanguage().displayName)）"
        case .zhCN:          return "简体中文"
        case .zhTW:          return "繁体中文"
        case .en:            return "英语"
        case .ja:            return "日语"
        case .ko:            return "韩语"
        case .fr:            return "法语"
        case .de:            return "德语"
        case .es:            return "西班牙语"
        case .ru:            return "俄语"
        case .pt:            return "葡萄牙语"
        case .it:            return "意大利语"
        case .ar:            return "阿拉伯语"
        case .th:            return "泰语"
        case .vi:            return "越南语"
        }
    }

    /// 胶囊下拉按钮的紧凑展示名称
    var compactLabel: String {
        switch self {
        case .systemDefault:
            return Self.resolvedSystemLanguage().displayName
        default:
            return displayName
        }
    }

    /// 下拉菜单内展示名称
    var menuLabel: String {
        switch self {
        case .systemDefault:
            return "跟随系统语言（\(Self.resolvedSystemLanguage().displayName)）"
        default:
            return displayName
        }
    }

    /// 实际请求翻译接口使用的语言代码
    var effectiveLanguage: TranslationLanguage {
        switch self {
        case .systemDefault:
            return Self.resolvedSystemLanguage()
        default:
            return self
        }
    }

    var googleCode: String {
        effectiveLanguage.rawValue
    }

    /// 根据当前系统首选语言映射为最匹配的目标语言（兜底英语）
    static func resolvedSystemLanguage(preferredLanguages: [String] = Locale.preferredLanguages) -> TranslationLanguage {
        guard let first = preferredLanguages.first?.lowercased(), !first.isEmpty else {
            return .en
        }
        if first.hasPrefix("zh") {
            if first.contains("hant") || first.contains("tw") || first.contains("hk") || first.contains("mo") {
                return .zhTW
            }
            return .zhCN
        }
        let prefixMap: [(String, TranslationLanguage)] = [
            ("en", .en),
            ("ja", .ja),
            ("ko", .ko),
            ("fr", .fr),
            ("de", .de),
            ("es", .es),
            ("ru", .ru),
            ("pt", .pt),
            ("it", .it),
            ("ar", .ar),
            ("th", .th),
            ("vi", .vi)
        ]
        for (prefix, lang) in prefixMap where first.hasPrefix(prefix) {
            return lang
        }
        return .en
    }

    /// 将接口返回的语言代码归一化为 `TranslationLanguage`
    static func from(apiCode: String?) -> TranslationLanguage? {
        guard let raw = apiCode?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("zh") {
            if raw.contains("tw") || raw.contains("hant") || raw.contains("hk") {
                return .zhTW
            }
            return .zhCN
        }
        let codeMap: [(String, TranslationLanguage)] = [
            ("en", .en),
            ("ja", .ja),
            ("ko", .ko),
            ("fr", .fr),
            ("de", .de),
            ("es", .es),
            ("ru", .ru),
            ("pt", .pt),
            ("it", .it),
            ("ar", .ar),
            ("th", .th),
            ("vi", .vi)
        ]
        for (prefix, lang) in codeMap where raw == prefix || raw.hasPrefix("\(prefix)-") || raw.hasPrefix("\(prefix)_") {
            return lang
        }
        return nil
    }
}

/// 翻译结果
struct TranslationResult: Equatable, Sendable {
    let sourceText: String
    let translatedText: String
    let detectedSourceLanguage: String?
    let sourceLanguage: TranslationLanguage
    let targetLanguage: TranslationLanguage
    let usedFallback: Bool
    let engineDisplayName: String?

    init(
        sourceText: String,
        translatedText: String,
        detectedSourceLanguage: String?,
        sourceLanguage: TranslationLanguage,
        targetLanguage: TranslationLanguage,
        usedFallback: Bool,
        engineDisplayName: String? = nil
    ) {
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.detectedSourceLanguage = detectedSourceLanguage
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.usedFallback = usedFallback
        self.engineDisplayName = engineDisplayName
    }

    /// 用于译文卡片右下角展示的语言方向说明
    var directionDisplayText: String {
        let resolvedSource: TranslationLanguage? = {
            if sourceLanguage != .auto {
                return sourceLanguage.effectiveLanguage
            }
            return TranslationLanguage.from(apiCode: detectedSourceLanguage)
        }()

        let targetName = targetLanguage.effectiveLanguage.displayName
        let base: String
        if let resolvedSource {
            base = "\(resolvedSource.displayName) → \(targetName)"
        } else {
            base = "译为\(targetName)"
        }

        if let engine = engineDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines), !engine.isEmpty {
            return "\(base) · \(engine)"
        }
        if usedFallback {
            return "\(base) · 免费备用"
        }
        return base
    }
}

/// 翻译错误（全部提供清晰易懂的中文提示，不暴露底层错误码）
enum TranslationError: LocalizedError, Equatable, Sendable {
    case emptyInput
    case networkUnavailable
    case rateLimited
    case aiMissingConfig
    case aiAuthFailed
    case aiModelOrEndpointInvalid(String)
    case aiServiceError(String)
    case serviceUnavailable

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入或粘贴要翻译的文字"
        case .networkUnavailable:
            return "网络请求失败，请检查网络连接或代理后重试"
        case .rateLimited:
            return "当前网络触发了翻译接口限流，请稍后再试或配置 AI 翻译"
        case .aiMissingConfig:
            return "尚未填写 API Key 或模型名称，请先完成 AI 翻译设置"
        case .aiAuthFailed:
            return "API Key 无效或无权限，请检查 AI 翻译设置"
        case .aiModelOrEndpointInvalid(let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "接口地址或模型无效" : "接口地址或模型无效：\(trimmed)"
        case .aiServiceError(let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "AI 翻译异常" : "AI 翻译异常：\(trimmed)"
        case .serviceUnavailable:
            return "翻译服务暂时不可用，请稍后重试"
        }
    }

    var shouldSuggestSettings: Bool {
        switch self {
        case .emptyInput, .networkUnavailable:
            return false
        case .rateLimited,
             .aiMissingConfig,
             .aiAuthFailed,
             .aiModelOrEndpointInvalid,
             .aiServiceError,
             .serviceUnavailable:
            return true
        }
    }
}

/// 翻译服务（AI OpenAI 兼容主链路 + 加固后的免费在线三阶接力线路，0 第三方依赖）
final class TranslationService: Sendable {
    static let shared = TranslationService()

    private let session: URLSession

    /// Google 单次请求安全 UTF-8 字节上限（分段翻译避免长文触发上游截断或超时）
    static let googleChunkMaxUTF8Bytes = 2400
    /// AI 单次请求安全 UTF-8 字节上限
    static let aiChunkMaxUTF8Bytes = 6000

    private static let browserUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private static let browserAcceptLanguage = "zh-CN,zh;q=0.9,en;q=0.8"

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    /// 执行多语言翻译（启用 AI 时优先 AI 主链路，异常按配置回落免费在线；长文按段落/句子智能分段）
    func translate(
        _ text: String,
        source: TranslationLanguage = .auto,
        target: TranslationLanguage = .systemDefault,
        aiConfig: AITranslationConfig? = nil,
        apiKey: String? = nil
    ) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.emptyInput
        }

        let effectiveSource = (source == .systemDefault) ? .auto : source
        let systemDefaultTarget = (target == .systemDefault)
        var targetLang = target.effectiveLanguage

        // 智能防“翻了个寂寞”：仅当源语言为自动识别且目标语言为跟随系统默认时触发
        if effectiveSource == .auto && systemDefaultTarget {
            if let heuristic = Self.detectLanguageHeuristically(for: trimmed),
               Self.isSameLanguageFamily(heuristic, targetLang) {
                targetLang = (targetLang == .en) ? .zhCN : .en
            }
        }

        if let aiConfig, aiConfig.enabled {
            let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let trimmedModel = aiConfig.activeModel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty, !trimmedModel.isEmpty else {
                throw TranslationError.aiMissingConfig
            }

            do {
                return try await translateWithAIChunked(
                    text: trimmed,
                    source: effectiveSource,
                    target: targetLang,
                    systemDefaultTarget: systemDefaultTarget,
                    config: aiConfig,
                    model: trimmedModel,
                    apiKey: trimmedKey
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch let aiError as TranslationError {
                switch aiError {
                case .aiAuthFailed, .aiModelOrEndpointInvalid, .aiMissingConfig:
                    throw aiError
                default:
                    guard aiConfig.fallbackToFreeOnline else { throw aiError }
                    return try await runFreeOnlineTranslation(
                        text: trimmed,
                        source: effectiveSource,
                        target: targetLang,
                        systemDefaultTarget: systemDefaultTarget,
                        usedFallback: true
                    )
                }
            }
        }

        return try await runFreeOnlineTranslation(
            text: trimmed,
            source: effectiveSource,
            target: targetLang,
            systemDefaultTarget: systemDefaultTarget,
            usedFallback: false
        )
    }

    /// 测试 AI 翻译连通性，返回一小段译文预览与耗时（毫秒）
    func testAIConnection(
        baseURL: String,
        model: String,
        apiKey: String
    ) async throws -> (preview: String, latencyMs: Int) {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty, !trimmedKey.isEmpty else {
            throw TranslationError.aiMissingConfig
        }
        guard let endpoint = AITranslationConfig.normalizedChatCompletionsURL(from: baseURL) else {
            throw TranslationError.aiModelOrEndpointInvalid("接口地址格式无效")
        }

        let messages: [[String: Any]] = [
            ["role": "system", "content": "你是专业翻译引擎。请将用户提供的文本翻译为简体中文，只输出译文正文，不要添加任何前缀、解释、引号或 Markdown 代码块包裹。"],
            ["role": "user", "content": "Hello, world!"]
        ]
        let startedAt = Date()
        let content = try await performAIChatCompletion(
            endpoint: endpoint,
            model: trimmedModel,
            apiKey: trimmedKey,
            messages: messages
        )
        let latencyMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
        let preview = String(content.prefix(120))
        return (preview, latencyMs)
    }

    // MARK: - 启发式语种识别（用于自动模式防同语种无意义翻译）

    static func isSameLanguageFamily(_ lhs: TranslationLanguage, _ rhs: TranslationLanguage) -> Bool {
        let a = lhs.effectiveLanguage
        let b = rhs.effectiveLanguage
        if a == b { return true }
        if (a == .zhCN || a == .zhTW) && (b == .zhCN || b == .zhTW) {
            return true
        }
        return false
    }

    static func detectLanguageHeuristically(for text: String) -> TranslationLanguage? {
        var hasKana = false
        var hasHangul = false
        var hasCJK = false
        var hasCyrillic = false
        var hasArabic = false
        var hasThai = false
        var hasLatin = false

        for scalar in text.unicodeScalars {
            let v = scalar.value
            switch v {
            case 0x3040...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF:
                hasKana = true
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F:
                hasHangul = true
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x20000...0x2A6DF:
                hasCJK = true
            case 0x0400...0x04FF:
                hasCyrillic = true
            case 0x0600...0x06FF, 0x0750...0x077F:
                hasArabic = true
            case 0x0E00...0x0E7F:
                hasThai = true
            case 0x0041...0x005A, 0x0061...0x007A:
                hasLatin = true
            default:
                break
            }
        }

        if hasKana { return .ja }
        if hasHangul { return .ko }
        if hasCJK { return .zhCN }
        if hasCyrillic { return .ru }
        if hasArabic { return .ar }
        if hasThai { return .th }
        if hasLatin {
            // 纯 ASCII 拉丁文本优先视为英语（如法/德/西等则会经 Google 二次检测精准识别）
            if text.unicodeScalars.allSatisfy({ $0.value < 0x0080 }) {
                return .en
            }
        }
        return nil
    }

    // MARK: - 长文本按段落/句子无损分段

    struct TextChunk: Equatable, Sendable {
        let text: String
        let trailingSeparator: String
    }

    /// 将长文本按 UTF-8 字节上限无损拆分为自然段落/句子块，保留原有段落换行与空白分隔
    static func splitIntoChunks(_ rawText: String, maxUTF8Bytes: Int) -> [TextChunk] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let limit = max(64, maxUTF8Bytes)
        guard normalized.utf8.count > limit else {
            return [TextChunk(text: normalized, trailingSeparator: "")]
        }

        // 先按双换行切分段落（保留连续空行），再逐层细拆超长段落
        let units = tokenizeByNewlines(normalized)
        var fineUnits: [TextChunk] = []
        for unit in units {
            if unit.text.utf8.count <= limit {
                fineUnits.append(unit)
            } else {
                let sub = splitOversizedLine(unit.text, maxUTF8Bytes: limit)
                for (idx, part) in sub.enumerated() {
                    let isLast = (idx == sub.count - 1)
                    fineUnits.append(TextChunk(
                        text: part.text,
                        trailingSeparator: isLast ? unit.trailingSeparator : part.trailingSeparator
                    ))
                }
            }
        }

        // 贪心合并相邻小单元，尽量减少请求次数并保留上下文连贯性
        var merged: [TextChunk] = []
        var bufferText = ""
        var bufferSep = ""

        for unit in fineUnits {
            if bufferText.isEmpty {
                bufferText = unit.text
                bufferSep = unit.trailingSeparator
                continue
            }
            let combinedBytes = bufferText.utf8.count + bufferSep.utf8.count + unit.text.utf8.count
            if combinedBytes <= limit {
                bufferText += bufferSep + unit.text
                bufferSep = unit.trailingSeparator
            } else {
                merged.append(TextChunk(text: bufferText, trailingSeparator: bufferSep))
                bufferText = unit.text
                bufferSep = unit.trailingSeparator
            }
        }
        if !bufferText.isEmpty {
            merged.append(TextChunk(text: bufferText, trailingSeparator: bufferSep))
        }
        return merged.isEmpty ? [TextChunk(text: normalized, trailingSeparator: "")] : merged
    }

    private static func tokenizeByNewlines(_ text: String) -> [TextChunk] {
        var result: [TextChunk] = []
        var index = text.startIndex
        while index < text.endIndex {
            var lineEnd = index
            while lineEnd < text.endIndex && text[lineEnd] != "\n" {
                lineEnd = text.index(after: lineEnd)
            }
            var sepEnd = lineEnd
            while sepEnd < text.endIndex && text[sepEnd] == "\n" {
                sepEnd = text.index(after: sepEnd)
            }
            let content = String(text[index..<lineEnd])
            let sep = String(text[lineEnd..<sepEnd])
            if !content.isEmpty {
                result.append(TextChunk(text: content, trailingSeparator: sep))
            } else if !sep.isEmpty, var last = result.popLast() {
                last = TextChunk(text: last.text, trailingSeparator: last.trailingSeparator + sep)
                result.append(last)
            }
            index = sepEnd
        }
        return result
    }

    private static func splitOversizedLine(_ line: String, maxUTF8Bytes: Int) -> [TextChunk] {
        // 优先按中英文句子边界切分
        let sentences = splitIntoSentences(line)
        var result: [TextChunk] = []
        var current = ""
        var currentSep = ""

        func flushCurrent() {
            if !current.isEmpty {
                result.append(TextChunk(text: current, trailingSeparator: currentSep))
                current = ""
                currentSep = ""
            }
        }

        for sentence in sentences {
            if sentence.text.utf8.count > maxUTF8Bytes {
                flushCurrent()
                let hardParts = splitByWordsOrChars(sentence.text, maxUTF8Bytes: maxUTF8Bytes)
                for (idx, part) in hardParts.enumerated() {
                    let isLast = (idx == hardParts.count - 1)
                    result.append(TextChunk(
                        text: part.text,
                        trailingSeparator: isLast ? sentence.trailingSeparator : part.trailingSeparator
                    ))
                }
                continue
            }

            if current.isEmpty {
                current = sentence.text
                currentSep = sentence.trailingSeparator
            } else if current.utf8.count + currentSep.utf8.count + sentence.text.utf8.count <= maxUTF8Bytes {
                current += currentSep + sentence.text
                currentSep = sentence.trailingSeparator
            } else {
                flushCurrent()
                current = sentence.text
                currentSep = sentence.trailingSeparator
            }
        }
        flushCurrent()
        return result
    }

    private static func splitIntoSentences(_ line: String) -> [TextChunk] {
        let cjkEndings: Set<Character> = ["。", "！", "？", "；"]
        let asciiEndings: Set<Character> = [".", "!", "?", ";"]

        var result: [TextChunk] = []
        var start = line.startIndex
        var idx = start

        while idx < line.endIndex {
            let ch = line[idx]
            let nextIdx = line.index(after: idx)

            if cjkEndings.contains(ch) {
                let piece = String(line[start..<nextIdx])
                result.append(TextChunk(text: piece, trailingSeparator: ""))
                start = nextIdx
                idx = nextIdx
                continue
            }

            if asciiEndings.contains(ch), nextIdx < line.endIndex, line[nextIdx] == " " {
                var spaceEnd = nextIdx
                while spaceEnd < line.endIndex && line[spaceEnd] == " " {
                    spaceEnd = line.index(after: spaceEnd)
                }
                let piece = String(line[start..<nextIdx])
                let sep = String(line[nextIdx..<spaceEnd])
                result.append(TextChunk(text: piece, trailingSeparator: sep))
                start = spaceEnd
                idx = spaceEnd
                continue
            }

            idx = nextIdx
        }

        if start < line.endIndex {
            result.append(TextChunk(text: String(line[start..<line.endIndex]), trailingSeparator: ""))
        }
        return result
    }

    private static func splitByWordsOrChars(_ text: String, maxUTF8Bytes: Int) -> [TextChunk] {
        var result: [TextChunk] = []
        var start = text.startIndex

        while start < text.endIndex {
            var end = start
            var byteCount = 0
            var lastSpaceEnd: String.Index? = nil

            while end < text.endIndex {
                let ch = text[end]
                let chBytes = String(ch).utf8.count
                if byteCount + chBytes > maxUTF8Bytes {
                    break
                }
                byteCount += chBytes
                let nextEnd = text.index(after: end)
                if ch == " " || ch == "\t" {
                    lastSpaceEnd = end
                }
                end = nextEnd
            }

            if end == start {
                // 极端情况：单字符超限，强制前进一步防止死循环
                end = text.index(after: start)
            }

            if end < text.endIndex, let spaceIdx = lastSpaceEnd, spaceIdx > start {
                var afterSpaces = spaceIdx
                while afterSpaces < text.endIndex && (text[afterSpaces] == " " || text[afterSpaces] == "\t") {
                    afterSpaces = text.index(after: afterSpaces)
                }
                result.append(TextChunk(
                    text: String(text[start..<spaceIdx]),
                    trailingSeparator: String(text[spaceIdx..<afterSpaces])
                ))
                start = afterSpaces
            } else {
                result.append(TextChunk(text: String(text[start..<end]), trailingSeparator: ""))
                start = end
            }
        }
        return result
    }

    // MARK: - AI 主链路（OpenAI Chat Completions 兼容）

    static func buildAISystemPrompt(target: TranslationLanguage, autoPairMode: Bool) -> String {
        var prompt = """
        你是专业翻译引擎。请将用户提供的文本翻译为\(target.displayName)。

        要求：
        - 只输出译文正文，不要添加任何前缀、解释、注释、引号或 Markdown 代码块包裹。
        - 准确保留原文的换行、段落、列表、代码、URL、数字和专有名词。
        """
        if autoPairMode {
            prompt += "\n- 当前为自动识别源语言且目标语言跟随系统：如果原文本身已经是目标语言，请不要原样返回，而是自动改为互译——中文译为英语，英语译为简体中文；其他语言默认译为简体中文。"
        }
        return prompt
    }

    private func translateWithAIChunked(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage,
        systemDefaultTarget: Bool,
        config: AITranslationConfig,
        model: String,
        apiKey: String
    ) async throws -> TranslationResult {
        let rawBase = config.baseURL(for: config.activeProvider)
        guard let endpoint = AITranslationConfig.normalizedChatCompletionsURL(from: rawBase) else {
            throw TranslationError.aiModelOrEndpointInvalid("接口地址格式无效")
        }

        let systemPrompt = Self.buildAISystemPrompt(
            target: target,
            autoPairMode: source == .auto && systemDefaultTarget
        )
        let chunks = Self.splitIntoChunks(text, maxUTF8Bytes: Self.aiChunkMaxUTF8Bytes)
        var assembled = ""

        for chunk in chunks {
            try Task.checkCancellation()
            let trimmedChunk = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedChunk.isEmpty {
                assembled += chunk.text + chunk.trailingSeparator
                continue
            }

            let messages: [[String: Any]] = [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": chunk.text]
            ]
            let translated = try await performAIChatCompletion(
                endpoint: endpoint,
                model: model,
                apiKey: apiKey,
                messages: messages
            )
            try Task.checkCancellation()
            assembled += translated + chunk.trailingSeparator
        }

        let finalTranslated = assembled.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalTranslated.isEmpty else {
            throw TranslationError.aiServiceError("返回内容为空")
        }

        let detected: String?
        if source == .auto {
            detected = Self.detectLanguageHeuristically(for: text)?.rawValue
        } else {
            detected = source.googleCode
        }

        return TranslationResult(
            sourceText: text,
            translatedText: finalTranslated,
            detectedSourceLanguage: detected,
            sourceLanguage: source,
            targetLanguage: target,
            usedFallback: false,
            engineDisplayName: config.activeProvider.shortName
        )
    }

    private func performAIChatCompletion(
        endpoint: URL,
        model: String,
        apiKey: String,
        messages: [[String: Any]]
    ) async throws -> String {
        // 严格遵守 OpenAI Chat Completions 协议：仅传 model / messages / stream，不传采样参数
        let payload: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": false
        ]
        let bodyData: Data
        do {
            bodyData = try JSONSerialization.data(withJSONObject: payload, options: [])
        } catch {
            throw TranslationError.aiServiceError("请求构造失败")
        }

        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        if endpoint.host?.lowercased().contains("openrouter.ai") == true {
            request.setValue("MorandiNotes", forHTTPHeaderField: "X-Title")
        }
        request.httpBody = bodyData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain {
                switch nsError.code {
                case NSURLErrorCancelled:
                    throw CancellationError()
                case NSURLErrorTimedOut:
                    throw TranslationError.aiServiceError("请求超时")
                default:
                    throw TranslationError.networkUnavailable
                }
            }
            throw TranslationError.aiServiceError("请求失败")
        }

        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.aiServiceError("响应异常")
        }

        switch http.statusCode {
        case 200...299:
            return try Self.parseAIChatCompletion(data: data)
        case 401, 403:
            throw TranslationError.aiAuthFailed
        case 400, 404:
            let detail = Self.extractAIErrorMessage(data: data) ?? "HTTP \(http.statusCode)"
            throw TranslationError.aiModelOrEndpointInvalid(Self.briefDetail(detail))
        case 429:
            throw TranslationError.aiServiceError("请求过于频繁（HTTP 429）")
        default:
            let codeText = "HTTP \(http.statusCode)"
            if let detail = Self.extractAIErrorMessage(data: data) {
                throw TranslationError.aiServiceError("\(Self.briefDetail(detail))（\(codeText)）")
            }
            throw TranslationError.aiServiceError("服务异常（\(codeText)）")
        }
    }

    static func parseAIChatCompletion(data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            throw TranslationError.aiServiceError("响应解析失败")
        }

        if let choices = root["choices"] as? [[String: Any]], let first = choices.first {
            if let message = first["message"] as? [String: Any] {
                if let contentString = message["content"] as? String {
                    let cleaned = cleanAIContent(contentString)
                    if !cleaned.isEmpty { return cleaned }
                } else if let contentParts = message["content"] as? [Any] {
                    var pieces: [String] = []
                    for part in contentParts {
                        if let text = part as? String {
                            pieces.append(text)
                        } else if let dict = part as? [String: Any] {
                            if let text = dict["text"] as? String {
                                pieces.append(text)
                            } else if let text = dict["content"] as? String {
                                pieces.append(text)
                            }
                        }
                    }
                    let cleaned = cleanAIContent(pieces.joined())
                    if !cleaned.isEmpty { return cleaned }
                }
            }
            if let fallbackText = first["text"] as? String {
                let cleaned = cleanAIContent(fallbackText)
                if !cleaned.isEmpty { return cleaned }
            }
        }

        if let detail = extractAIErrorMessage(data: data) {
            throw TranslationError.aiServiceError(briefDetail(detail))
        }
        throw TranslationError.aiServiceError("响应解析失败")
    }

    static func cleanAIContent(_ raw: String) -> String {
        var text = raw.replacingOccurrences(
            of: "(?is)<think>.*?</think>",
            with: "",
            options: .regularExpression
        )
        if let openRange = text.range(of: "<think>", options: [.caseInsensitive]) {
            text = String(text[..<openRange.lowerBound])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractAIErrorMessage(data: Data) -> String? {
        if let root = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
            if let errorDict = root["error"] as? [String: Any],
               let message = errorDict["message"] as? String, !message.isEmpty {
                return message
            }
            if let message = root["error"] as? String, !message.isEmpty {
                return message
            }
            if let message = root["message"] as? String, !message.isEmpty {
                return message
            }
            if let detail = root["detail"] as? String, !detail.isEmpty {
                return detail
            }
            return nil
        }
        if let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            return text
        }
        return nil
    }

    static func briefDetail(_ raw: String, maxLength: Int = 120) -> String {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if collapsed.count <= maxLength {
            return collapsed
        }
        return String(collapsed.prefix(maxLength)) + "…"
    }

    // MARK: - 免费在线加固线路（三阶接力）

    private func runFreeOnlineTranslation(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage,
        systemDefaultTarget: Bool,
        usedFallback: Bool
    ) async throws -> TranslationResult {
        var result = try await translateWithFreeOnlineChunked(
            text: text,
            source: source,
            target: target,
            usedFallback: usedFallback
        )

        // 二次智能防同语种无意义翻译（覆盖法/德/西/意等拉丁字母语种）
        if source == .auto && systemDefaultTarget,
           let detected = TranslationLanguage.from(apiCode: result.detectedSourceLanguage),
           Self.isSameLanguageFamily(detected, target) {
            let redirectedTarget: TranslationLanguage = (target == .en) ? .zhCN : .en
            if redirectedTarget != target {
                result = try await translateWithFreeOnlineChunked(
                    text: text,
                    source: source,
                    target: redirectedTarget,
                    usedFallback: usedFallback
                )
            }
        }
        return result
    }

    private func translateWithFreeOnlineChunked(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage,
        usedFallback: Bool
    ) async throws -> TranslationResult {
        let chunks = Self.splitIntoChunks(text, maxUTF8Bytes: Self.googleChunkMaxUTF8Bytes)
        let targetCode = target.googleCode
        var activeSourceCode = (source == .auto) ? "auto" : source.googleCode
        var firstDetectedLang: String? = (source == .auto) ? nil : source.googleCode
        var assembled = ""

        for (index, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            let trimmedChunk = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedChunk.isEmpty {
                assembled += chunk.text + chunk.trailingSeparator
                continue
            }

            let parsed = try await translateWithFreeRelaySingleChunk(
                text: chunk.text,
                sourceCode: activeSourceCode,
                targetCode: targetCode
            )

            if index == 0, source == .auto, let detected = parsed.detectedLang, !detected.isEmpty {
                firstDetectedLang = detected
                // 锁定首段识别出的源语言，保证后续分块译文语种一致
                activeSourceCode = detected
            }

            assembled += parsed.translatedText + chunk.trailingSeparator
        }

        let finalTranslated = assembled.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalTranslated.isEmpty else {
            throw TranslationError.serviceUnavailable
        }

        return TranslationResult(
            sourceText: text,
            translatedText: finalTranslated,
            detectedSourceLanguage: firstDetectedLang,
            sourceLanguage: source,
            targetLanguage: target,
            usedFallback: usedFallback,
            engineDisplayName: nil
        )
    }

    /// 单块三阶接力：gtx → clients5 dict-chrome-ex → 延迟 0.6s 后 at
    private func translateWithFreeRelaySingleChunk(
        text: String,
        sourceCode: String,
        targetCode: String
    ) async throws -> (translatedText: String, detectedLang: String?) {
        var recordedErrors: [TranslationError] = []

        do {
            return try await requestGoogleSingleChunk(
                text: text,
                sourceCode: sourceCode,
                targetCode: targetCode,
                client: "gtx"
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TranslationError {
            recordedErrors.append(error)
        }

        do {
            return try await requestGoogleClients5Chunk(
                text: text,
                sourceCode: sourceCode,
                targetCode: targetCode
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TranslationError {
            recordedErrors.append(error)
        }

        try Task.checkCancellation()
        try? await Task.sleep(nanoseconds: 600_000_000)
        try Task.checkCancellation()

        do {
            return try await requestGoogleSingleChunk(
                text: text,
                sourceCode: sourceCode,
                targetCode: targetCode,
                client: "at"
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TranslationError {
            recordedErrors.append(error)
        }

        if recordedErrors.contains(.rateLimited) {
            throw TranslationError.rateLimited
        }
        if let networkError = recordedErrors.first(where: { $0 == .networkUnavailable }) {
            throw networkError
        }
        throw recordedErrors.last ?? TranslationError.serviceUnavailable
    }

    private func requestGoogleSingleChunk(
        text: String,
        sourceCode: String,
        targetCode: String,
        client: String
    ) async throws -> (translatedText: String, detectedLang: String?) {
        let useGET = text.utf8.count <= 450 && !text.contains("+")
        let request: URLRequest

        if useGET {
            var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
            components?.queryItems = [
                URLQueryItem(name: "client", value: client),
                URLQueryItem(name: "sl", value: sourceCode),
                URLQueryItem(name: "tl", value: targetCode),
                URLQueryItem(name: "dt", value: "t"),
                URLQueryItem(name: "q", value: text)
            ]
            guard let url = components?.url else {
                throw TranslationError.serviceUnavailable
            }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "GET"
            applyBrowserHeaders(to: &req)
            request = req
        } else {
            var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
            components?.queryItems = [
                URLQueryItem(name: "client", value: client),
                URLQueryItem(name: "sl", value: sourceCode),
                URLQueryItem(name: "tl", value: targetCode),
                URLQueryItem(name: "dt", value: "t")
            ]
            guard let url = components?.url else {
                throw TranslationError.serviceUnavailable
            }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            applyBrowserHeaders(to: &req)
            req.httpBody = "q=\(Self.formURLEncoded(text))".data(using: .utf8)
            request = req
        }

        let data = try await performFreeRequest(request)
        return try Self.parseGoogleResponse(data: data)
    }

    private func requestGoogleClients5Chunk(
        text: String,
        sourceCode: String,
        targetCode: String
    ) async throws -> (translatedText: String, detectedLang: String?) {
        let useGET = text.utf8.count <= 450 && !text.contains("+")
        let request: URLRequest

        if useGET {
            var components = URLComponents(string: "https://clients5.google.com/translate_a/t")
            components?.queryItems = [
                URLQueryItem(name: "client", value: "dict-chrome-ex"),
                URLQueryItem(name: "sl", value: sourceCode),
                URLQueryItem(name: "tl", value: targetCode),
                URLQueryItem(name: "q", value: text)
            ]
            guard let url = components?.url else {
                throw TranslationError.serviceUnavailable
            }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "GET"
            applyBrowserHeaders(to: &req)
            request = req
        } else {
            var components = URLComponents(string: "https://clients5.google.com/translate_a/t")
            components?.queryItems = [
                URLQueryItem(name: "client", value: "dict-chrome-ex")
            ]
            guard let url = components?.url else {
                throw TranslationError.serviceUnavailable
            }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            applyBrowserHeaders(to: &req)
            let body = "sl=\(Self.formURLEncoded(sourceCode))&tl=\(Self.formURLEncoded(targetCode))&q=\(Self.formURLEncoded(text))"
            req.httpBody = body.data(using: .utf8)
            request = req
        }

        let data = try await performFreeRequest(request)
        return try Self.parseGoogleClients5Response(data: data)
    }

    private func applyBrowserHeaders(to request: inout URLRequest) {
        request.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(Self.browserAcceptLanguage, forHTTPHeaderField: "Accept-Language")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
    }

    private func performFreeRequest(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                throw CancellationError()
            }
            if Self.isLikelyNetworkError(error) {
                throw TranslationError.networkUnavailable
            }
            throw TranslationError.serviceUnavailable
        }

        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.serviceUnavailable
        }
        if http.statusCode == 429 {
            throw TranslationError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            throw TranslationError.serviceUnavailable
        }
        return data
    }

    static func parseGoogleResponse(data: Data) throws -> (translatedText: String, detectedLang: String?) {
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let root = json as? [Any],
              let segments = root.first as? [Any] else {
            throw TranslationError.serviceUnavailable
        }

        var chunks: [String] = []
        for item in segments {
            if let seg = item as? [Any], let piece = seg.first as? String {
                chunks.append(piece)
            }
        }

        let merged = chunks.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merged.isEmpty else {
            throw TranslationError.serviceUnavailable
        }

        var detectedLang: String?
        if root.count > 2, let lang = root[2] as? String, !lang.isEmpty {
            detectedLang = lang
        }
        return (merged, detectedLang)
    }

    /// 兼容 `[["译文", "en"]]`、`["译文"]` 及多句嵌套数组
    static func parseGoogleClients5Response(data: Data) throws -> (translatedText: String, detectedLang: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: []),
              let rootArray = root as? [Any] else {
            throw TranslationError.serviceUnavailable
        }

        var pieces: [String] = []
        var detectedLang: String?

        func collectLeaf(_ leaf: [Any]) {
            guard let first = leaf.first as? String else { return }
            if leaf.count >= 2,
               detectedLang == nil,
               let candidate = leaf[1] as? String,
               TranslationLanguage.from(apiCode: candidate) != nil {
                detectedLang = candidate
            }
            if !first.isEmpty {
                pieces.append(first)
            }
        }

        func walk(_ node: Any) {
            guard let array = node as? [Any], !array.isEmpty else { return }
            let hasNestedArray = array.contains { $0 is [Any] }
            if hasNestedArray {
                for child in array where child is [Any] {
                    walk(child)
                }
            } else if array.first is String {
                collectLeaf(array)
            } else {
                for child in array {
                    if let str = child as? String, !str.isEmpty {
                        pieces.append(str)
                    }
                }
            }
        }

        walk(rootArray)

        let merged = pieces.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merged.isEmpty else {
            throw TranslationError.serviceUnavailable
        }
        return (merged, detectedLang)
    }

    // MARK: - Helpers

    private static let rfc3986Unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func formURLEncoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: rfc3986Unreserved) ?? value
    }

    private static func isLikelyNetworkError(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else { return false }
        switch nsError.code {
        case NSURLErrorTimedOut,
             NSURLErrorCannotFindHost,
             NSURLErrorCannotConnectToHost,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorDNSLookupFailed,
             NSURLErrorNotConnectedToInternet,
             NSURLErrorSecureConnectionFailed:
            return true
        default:
            return false
        }
    }
}
