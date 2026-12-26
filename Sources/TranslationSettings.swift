import Foundation
import Security

/// AI 翻译服务商预设
enum AITranslationProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case gemini
    case deepseek
    case openrouter
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gemini:     return "Google Gemini"
        case .deepseek:   return "DeepSeek"
        case .openrouter: return "OpenRouter"
        case .custom:     return "自定义"
        }
    }

    var shortName: String {
        switch self {
        case .gemini:     return "Gemini"
        case .deepseek:   return "DeepSeek"
        case .openrouter: return "OpenRouter"
        case .custom:     return "AI"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .gemini:     return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .deepseek:   return "https://api.deepseek.com/v1"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .custom:     return ""
        }
    }

    var defaultModel: String {
        switch self {
        case .gemini:     return "gemini-3.5-flash-lite"
        case .deepseek:   return "deepseek-flash"
        case .openrouter: return "deepseek/deepseek-v4.1-flash-1214"
        case .custom:     return ""
        }
    }

    struct ModelPreset: Equatable, Hashable, Sendable {
        let label: String
        let modelID: String
    }

    var recommendedModels: [ModelPreset] {
        switch self {
        case .gemini:
            return [
                ModelPreset(label: "3.5 Flash-Lite", modelID: "gemini-3.5-flash-lite"),
                ModelPreset(label: "2.5 Flash-Lite", modelID: "gemini-2.5-flash-lite"),
                ModelPreset(label: "4 Hydrogen", modelID: "gemini-4-hydrogen")
            ]
        case .deepseek:
            return [
                ModelPreset(label: "deepseek-flash", modelID: "deepseek-flash"),
                ModelPreset(label: "deepseek-v4-pro", modelID: "deepseek-v4-pro")
            ]
        case .openrouter:
            return [
                ModelPreset(label: "DS V4.1 Flash", modelID: "deepseek/deepseek-v4.1-flash-1214"),
                ModelPreset(label: "Qwen 3.7 Flash", modelID: "qwen/qwen3.7-flash"),
                ModelPreset(label: "GPT-5 Nano", modelID: "openai/gpt-5-nano")
            ]
        case .custom:
            return []
        }
    }

    var apiKeyPlaceholder: String {
        switch self {
        case .gemini:     return "AIza..."
        case .deepseek:   return "sk-..."
        case .openrouter: return "sk-or-v1-..."
        case .custom:     return "sk-..."
        }
    }
}

struct AITranslationProfile: Codable, Equatable, Sendable {
    var baseURL: String
    var model: String
}

/// 仅保存非敏感配置，API Key 仅存 macOS 钥匙串
struct AITranslationConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var activeProvider: AITranslationProvider = .gemini
    var fallbackToFreeOnline: Bool = true
    var profiles: [String: AITranslationProfile] = [:]

    enum CodingKeys: String, CodingKey {
        case enabled
        case activeProvider
        case fallbackToFreeOnline
        case profiles
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        activeProvider = try c.decodeIfPresent(AITranslationProvider.self, forKey: .activeProvider) ?? .gemini
        fallbackToFreeOnline = try c.decodeIfPresent(Bool.self, forKey: .fallbackToFreeOnline) ?? true
        profiles = try c.decodeIfPresent([String: AITranslationProfile].self, forKey: .profiles) ?? [:]
    }

    func baseURL(for provider: AITranslationProvider) -> String {
        let stored = profiles[provider.rawValue]?.baseURL.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? provider.defaultBaseURL : stored
    }

    func model(for provider: AITranslationProvider) -> String {
        let stored = profiles[provider.rawValue]?.model.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? provider.defaultModel : stored
    }

    mutating func setBaseURL(_ value: String, for provider: AITranslationProvider) {
        var profile = profiles[provider.rawValue] ?? AITranslationProfile(baseURL: "", model: "")
        profile.baseURL = value
        profiles[provider.rawValue] = profile
    }

    mutating func setModel(_ value: String, for provider: AITranslationProvider) {
        var profile = profiles[provider.rawValue] ?? AITranslationProfile(baseURL: "", model: "")
        profile.model = value
        profiles[provider.rawValue] = profile
    }

    var activeBaseURL: String {
        baseURL(for: activeProvider)
    }

    var activeModel: String {
        model(for: activeProvider)
    }

    /// 将用户输入的 Base URL 规范化为 OpenAI 兼容的 `/chat/completions` 端点
    static func normalizedChatCompletionsURL(from raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty,
              let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = comps.host, !host.isEmpty else {
            return nil
        }

        let path = comps.path
        let lowerPath = path.lowercased()
        if lowerPath.hasSuffix("/chat/completions") {
            return comps.url
        }

        let suffix: String
        if lowerPath.hasSuffix("/openai")
            || lowerPath.hasSuffix("/v1")
            || lowerPath.hasSuffix("/v1beta/openai")
            || lowerPath.range(of: "/v\\d+$", options: .regularExpression) != nil {
            suffix = "/chat/completions"
        } else if host.lowercased() == "generativelanguage.googleapis.com" && lowerPath.isEmpty {
            suffix = "/v1beta/openai/chat/completions"
        } else if lowerPath.isEmpty {
            suffix = "/v1/chat/completions"
        } else {
            suffix = "/chat/completions"
        }

        var resolved = comps
        resolved.path = path + suffix
        return resolved.url
    }
}

/// MorandiNotes 专属钥匙串存储（按厂商分账号，互不覆盖）
enum TranslationKeychainStore {
    static let service = "com.local.MorandiNotes.translation-api-key"

    static func account(for provider: AITranslationProvider) -> String {
        "provider.\(provider.rawValue)"
    }

    static func loadAPIKey(for provider: AITranslationProvider) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: provider),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func hasAPIKey(for provider: AITranslationProvider) -> Bool {
        loadAPIKey(for: provider) != nil
    }

    static func saveAPIKey(_ key: String, for provider: AITranslationProvider) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteAPIKey(for: provider)
            return
        }

        let data = Data(trimmed.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: provider)
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw NSError(
                    domain: NSOSStatusErrorDomain,
                    code: Int(addStatus),
                    userInfo: [NSLocalizedDescriptionKey: "无法保存 API Key 到系统钥匙串（\(addStatus)）"]
                )
            }
        } else if updateStatus != errSecSuccess {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(updateStatus),
                userInfo: [NSLocalizedDescriptionKey: "无法更新系统钥匙串中的 API Key（\(updateStatus)）"]
            )
        }
    }

    static func deleteAPIKey(for provider: AITranslationProvider) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: provider)
        ]
        SecItemDelete(query as CFDictionary)
    }
}
