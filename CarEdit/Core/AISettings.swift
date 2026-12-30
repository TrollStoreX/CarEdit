import Foundation
import Security
import UIKit

/// User-configured AI image API (OpenAI-compatible `images/edits`) used to
/// generate dark icons. Base URL / model / prompt live in UserDefaults;
/// the API key lives in the Keychain and never enters source or logs.
enum AISettings {
    static let defaultPrompt = "保留图标主体 logo 与品牌色不变，背景改为深灰渐变（上方 #282828、下方 #101010），主体居中并留出适当边距，输出 1024×1024 方图，不要文字、不要水印、不要圆角边框。"

    private static let baseURLKey = "ai.baseURL"
    private static let modelKey = "ai.model"
    private static let promptKey = "ai.prompt"
    private static let keychainService = "com.trollstorex.caredit.ai"
    private static let keychainAccount = "apiKey"

    static var baseURL: String {
        get { UserDefaults.standard.string(forKey: baseURLKey) ?? "https://api.openai.com/v1" }
        set { UserDefaults.standard.set(newValue, forKey: baseURLKey) }
    }

    static var model: String {
        get { UserDefaults.standard.string(forKey: modelKey) ?? "gpt-image-1" }
        set { UserDefaults.standard.set(newValue, forKey: modelKey) }
    }

    static var prompt: String {
        get {
            let saved = UserDefaults.standard.string(forKey: promptKey)
            return (saved?.isEmpty == false) ? saved! : defaultPrompt
        }
        set { UserDefaults.standard.set(newValue, forKey: promptKey) }
    }

    static var apiKey: String {
        get {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: keychainAccount,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data else { return "" }
            return String(data: data, encoding: .utf8) ?? ""
        }
        set {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: keychainAccount,
            ]
            SecItemDelete(query as CFDictionary)
            guard !newValue.isEmpty else { return }
            var add = query
            add[kSecValueData as String] = Data(newValue.utf8)
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespaces).isEmpty
            && !apiKey.isEmpty
            && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func endpoint(_ path: String) -> URL? {
        var base = baseURL.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + path)
    }

    enum AIError: LocalizedError {
        case notConfigured
        case badResponse(String)
        var errorDescription: String? {
            switch self {
            case .notConfigured: return L("还没设置 AI 接口，请到底栏「设置」里填写接口地址、API Key 和模型名")
            case .badResponse(let message): return message
            }
        }
    }

    /// GET /models — verifies address + key without spending image quota.
    static func testConnection() async throws -> String {
        guard isConfigured, let url = endpoint("/models") else { throw AIError.notConfigured }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw AIError.badResponse(String(format: L("连接失败（HTTP %@）：%@"), "\(code)", "\(snippet(data))"))
        }
        return L("连接正常，接口可用")
    }

    /// Sends the light icon to images/edits and returns the generated image.
    static func generateDarkIcon(from light: UIImage) async throws -> UIImage {
        guard isConfigured, let url = endpoint("/images/edits") else { throw AIError.notConfigured }
        guard let png = light.pngData() else { throw AIError.badResponse(L("无法编码当前图标")) }

        let boundary = "CarEdit-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        field("model", model)
        field("prompt", prompt)
        field("size", "1024x1024")
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"image\"; filename=\"icon.png\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/png\r\n\r\n".data(using: .utf8)!)
        body.append(png)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 180

        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw AIError.badResponse(String(format: L("生成失败（HTTP %@）：%@"), "\(code)", "\(snippet(data))"))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["data"] as? [[String: Any]])?.first else {
            throw AIError.badResponse(L("接口返回格式无法识别"))
        }
        if let b64 = first["b64_json"] as? String,
           let imageData = Data(base64Encoded: b64),
           let image = UIImage(data: imageData) {
            return image
        }
        if let urlString = first["url"] as? String, let imageURL = URL(string: urlString) {
            let (imageData, _) = try await URLSession.shared.data(from: imageURL)
            if let image = UIImage(data: imageData) { return image }
        }
        throw AIError.badResponse(L("接口没有返回图片"))
    }

    private static func snippet(_ data: Data) -> String {
        let text = String(data: data, encoding: .utf8) ?? ""
        return String(text.prefix(200))
    }
}
