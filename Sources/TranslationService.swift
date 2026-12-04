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

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 10
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    /// 执行多语言翻译（自动优先主线路，失败时自动切换兜底线路）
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
            var result = try await translateWithGoogle(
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
                    result = try await translateWithGoogle(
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
                return try await translateWithMyMemory(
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

    // MARK: - 主线路：Google 免费翻译接口

    private func translateWithGoogle(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage
    ) async throws -> TranslationResult {
        let sourceCode = (source == .auto) ? "auto" : source.googleCode
        let targetCode = target.googleCode

        let request: URLRequest
        if text.utf8.count <= 1200,
           let url = buildGoogleGETURL(text: text, sourceCode: sourceCode, targetCode: targetCode) {
            var req = URLRequest(url: url, timeoutInterval: 10)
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
            var req = URLRequest(url: url, timeoutInterval: 10)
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

        let parsed = try Self.parseGoogleResponse(data: data)
        return TranslationResult(
            sourceText: text,
            translatedText: parsed.translatedText,
            detectedSourceLanguage: parsed.detectedLang ?? (source == .auto ? nil : sourceCode),
            sourceLanguage: source,
            targetLanguage: target,
            usedFallback: false
        )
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

    // MARK: - 兜底线路：MyMemory 免费翻译接口

    private func translateWithMyMemory(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage
    ) async throws -> TranslationResult {
        let clipped = text.count > 480 ? String(text.prefix(480)) : text
        let sourceCode = source.myMemoryCode
        let targetCode = target.myMemoryCode

        var components = URLComponents(string: "https://api.mymemory.translated.net/get")
        components?.queryItems = [
            URLQueryItem(name: "q", value: clipped),
            URLQueryItem(name: "langpair", value: "\(sourceCode)|\(targetCode)")
        ]
        guard let url = components?.url else {
            throw TranslationError.serviceUnavailable
        }

        var request = URLRequest(url: url, timeoutInterval: 10)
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
        return TranslationResult(
            sourceText: text,
            translatedText: translated,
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

    private static func formURLEncoded(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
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
