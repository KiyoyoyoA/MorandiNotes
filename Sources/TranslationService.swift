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

    var myMemoryCode: String {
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
        return usedFallback ? "\(base) · 备用" : base
    }
}

/// 翻译错误（全部提供清晰易懂的中文提示，不暴露底层错误码）
enum TranslationError: LocalizedError {
    case emptyInput
    case networkUnavailable
    case serviceUnavailable

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入或粘贴要翻译的文字"
        case .networkUnavailable:
            return "网络请求失败，请检查网络连接或代理后重试"
        case .serviceUnavailable:
            return "翻译服务暂时不可用，请稍后重试"
        }
    }
}

/// 免费在线翻译服务（支持多语言互译，主线路 Google 翻译 + 兜底 MyMemory，0 第三方依赖）
final class TranslationService: Sendable {
    static let shared = TranslationService()

    private let session: URLSession

    /// Google 单次请求安全 UTF-8 字节上限（分段翻译避免长文触发上游截断或超时）
    static let googleChunkMaxUTF8Bytes = 2400
    /// MyMemory 免费接口单次查询限制为 500 字节，保留余量避免触发截断或报错
    static let myMemoryChunkMaxUTF8Bytes = 420

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    /// 执行多语言翻译（自动优先主线路，失败时自动切换兜底线路；长文按段落/句子智能分段避免截断）
    func translate(
        _ text: String,
        source: TranslationLanguage = .auto,
        target: TranslationLanguage = .systemDefault
    ) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.emptyInput
        }

        let effectiveSource = (source == .systemDefault) ? .auto : source
        var targetLang = target.effectiveLanguage

        // 智能防“翻了个寂寞”：仅当源语言为自动识别且目标语言为跟随系统默认时触发
        if effectiveSource == .auto && target == .systemDefault {
            if let heuristic = Self.detectLanguageHeuristically(for: trimmed),
               Self.isSameLanguageFamily(heuristic, targetLang) {
                targetLang = (targetLang == .en) ? .zhCN : .en
            }
        }

        do {
            var result = try await translateWithGoogleChunked(
                text: trimmed,
                source: effectiveSource,
                target: targetLang
            )

            // 二次智能防同语种无意义翻译（覆盖法/德/西/意等拉丁字母语种）
            if effectiveSource == .auto && target == .systemDefault,
               let detected = TranslationLanguage.from(apiCode: result.detectedSourceLanguage),
               Self.isSameLanguageFamily(detected, targetLang) {
                let redirectedTarget: TranslationLanguage = (targetLang == .en) ? .zhCN : .en
                if redirectedTarget != targetLang {
                    result = try await translateWithGoogleChunked(
                        text: trimmed,
                        source: effectiveSource,
                        target: redirectedTarget
                    )
                }
            }
            return result
        } catch {
            let fallbackSource: TranslationLanguage = {
                if effectiveSource != .auto {
                    return effectiveSource.effectiveLanguage
                }
                return Self.detectLanguageHeuristically(for: trimmed) ?? (targetLang == .en ? .zhCN : .en)
            }()

            let fallbackTarget: TranslationLanguage = {
                if effectiveSource == .auto && target == .systemDefault && Self.isSameLanguageFamily(fallbackSource, targetLang) {
                    return (targetLang == .en) ? .zhCN : .en
                }
                return targetLang
            }()

            do {
                return try await translateWithMyMemoryChunked(
                    text: trimmed,
                    source: fallbackSource,
                    target: fallbackTarget
                )
            } catch let fallbackError as TranslationError {
                throw fallbackError
            } catch {
                if Self.isLikelyNetworkError(error) {
                    throw TranslationError.networkUnavailable
                }
                throw TranslationError.serviceUnavailable
            }
        }
    }

    // MARK: - 启发式语种识别（用于自动模式防同语种无意义翻译与 MyMemory 兜底）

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

    // MARK: - 主线路：Google 免费翻译接口（长文本自动分段翻译）

    private func translateWithGoogleChunked(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage
    ) async throws -> TranslationResult {
        let chunks = Self.splitIntoChunks(text, maxUTF8Bytes: Self.googleChunkMaxUTF8Bytes)
        let targetCode = target.googleCode
        var activeSourceCode = (source == .auto) ? "auto" : source.googleCode
        var firstDetectedLang: String? = (source == .auto) ? nil : activeSourceCode
        var assembled = ""

        for (index, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            let trimmedChunk = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedChunk.isEmpty {
                assembled += chunk.text + chunk.trailingSeparator
                continue
            }

            let parsed = try await translateWithGoogleSingleChunkWithRetry(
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
            usedFallback: false
        )
    }

    private func translateWithGoogleSingleChunkWithRetry(
        text: String,
        sourceCode: String,
        targetCode: String
    ) async throws -> (translatedText: String, detectedLang: String?) {
        var lastError: Error?
        for attempt in 0..<2 {
            try Task.checkCancellation()
            do {
                return try await translateWithGoogleSingleChunk(
                    text: text,
                    sourceCode: sourceCode,
                    targetCode: targetCode
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
            }
        }
        throw lastError ?? TranslationError.serviceUnavailable
    }

    private func translateWithGoogleSingleChunk(
        text: String,
        sourceCode: String,
        targetCode: String
    ) async throws -> (translatedText: String, detectedLang: String?) {
        let request: URLRequest
        if text.utf8.count <= 450,
           !text.contains("+"),
           let url = buildGoogleGETURL(text: text, sourceCode: sourceCode, targetCode: targetCode) {
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "GET"
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            request = req
        } else {
            var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
            comps?.queryItems = [
                URLQueryItem(name: "client", value: "gtx"),
                URLQueryItem(name: "sl", value: sourceCode),
                URLQueryItem(name: "tl", value: targetCode),
                URLQueryItem(name: "dt", value: "t")
            ]
            guard let url = comps?.url else {
                throw TranslationError.serviceUnavailable
            }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            let encoded = Self.formURLEncoded(text)
            req.httpBody = "q=\(encoded)".data(using: .utf8)
            request = req
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Self.isLikelyNetworkError(error) {
                throw TranslationError.networkUnavailable
            }
            throw TranslationError.serviceUnavailable
        }

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw TranslationError.serviceUnavailable
        }

        return try Self.parseGoogleResponse(data: data)
    }

    private func buildGoogleGETURL(text: String, sourceCode: String, targetCode: String) -> URL? {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: sourceCode),
            URLQueryItem(name: "tl", value: targetCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        return components?.url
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

    // MARK: - 兜底线路：MyMemory 免费翻译接口（按 420 字节自动分段，不再硬截断 480 字符）

    private func translateWithMyMemoryChunked(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage
    ) async throws -> TranslationResult {
        let chunks = Self.splitIntoChunks(text, maxUTF8Bytes: Self.myMemoryChunkMaxUTF8Bytes)
        let sourceCode = source.myMemoryCode
        let targetCode = target.myMemoryCode
        var assembled = ""

        for chunk in chunks {
            try Task.checkCancellation()
            let trimmedChunk = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedChunk.isEmpty {
                assembled += chunk.text + chunk.trailingSeparator
                continue
            }

            var components = URLComponents(string: "https://api.mymemory.translated.net/get")
            components?.queryItems = [
                URLQueryItem(name: "q", value: chunk.text),
                URLQueryItem(name: "langpair", value: "\(sourceCode)|\(targetCode)")
            ]
            guard let url = components?.url else {
                throw TranslationError.serviceUnavailable
            }

            var request = URLRequest(url: url, timeoutInterval: 15)
            request.httpMethod = "GET"

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                if Self.isLikelyNetworkError(error) {
                    throw TranslationError.networkUnavailable
                }
                throw TranslationError.serviceUnavailable
            }

            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw TranslationError.serviceUnavailable
            }

            let translated = try Self.parseMyMemoryResponse(data: data)
            assembled += translated + chunk.trailingSeparator
        }

        let finalTranslated = assembled.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalTranslated.isEmpty else {
            throw TranslationError.serviceUnavailable
        }

        return TranslationResult(
            sourceText: text,
            translatedText: finalTranslated,
            detectedSourceLanguage: sourceCode,
            sourceLanguage: source,
            targetLanguage: target,
            usedFallback: true
        )
    }

    static func parseMyMemoryResponse(data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            throw TranslationError.serviceUnavailable
        }

        if let status = root["responseStatus"] as? Int, status != 200 {
            throw TranslationError.serviceUnavailable
        }
        if let statusStr = root["responseStatus"] as? String, Int(statusStr) != 200 {
            throw TranslationError.serviceUnavailable
        }

        guard let responseData = root["responseData"] as? [String: Any],
              let text = responseData["translatedText"] as? String else {
            throw TranslationError.serviceUnavailable
        }

        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned.uppercased().contains("MYMEMORY WARNING") {
            throw TranslationError.serviceUnavailable
        }
        return cleaned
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
