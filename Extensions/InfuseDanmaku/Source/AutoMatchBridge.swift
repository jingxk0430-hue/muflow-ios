import Foundation
import Security

@objc(IFDAutoMatchBridge)
final class IFDAutoMatchBridge: NSObject {
    private static let account = "minimax-api"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.muflow.infusedanmaku.ai", kSecAttrAccount as String: account]
    }
    private static func apiKey() -> String? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    @objc static func hasAPIKey() -> Bool { !(apiKey() ?? "").isEmpty }
    @objc(saveAPIKey:)
    static func saveAPIKey(_ input: String) -> Bool {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.utf8.count <= 4096 else { return false }
        if key.isEmpty { let result = SecItemDelete(query as CFDictionary); return result == errSecSuccess || result == errSecItemNotFound }
        let attributes: [String: Any] = [kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        return SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }
    @objc static func modelName() -> String {
        UserDefaults.standard.string(forKey: "IFDMiniMaxModel") ?? "MiniMax-M3.1-Flash"
    }
    @objc(saveModelName:)
    static func saveModelName(_ value: String) -> Bool {
        guard value.hasPrefix("MiniMax-"), value.count <= 80,
              value.range(of: #"^[A-Za-z0-9.\-]+$"#, options: .regularExpression) != nil else { return false }
        UserDefaults.standard.set(value, forKey: "IFDMiniMaxModel"); return true
    }

    @objc(loadMetadata:completion:)
    static func loadMetadata(_ metadata: [String: String], completion: @escaping ([String: Any]?, NSError?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        let key = apiKey() ?? "", model = modelName()
        let task = Task {
            do {
                let matcher = IFDAutoMatcher(key: key, model: model)
                let (identity, candidate) = try await matcher.match(metadata)
                var payload: [String: Any]?, failure: Error?
                // Try at most four real source links. Never ask AI to invent a URL.
                for site in ["qq", "qiyi", "youku", "bilibili1"] where candidate.links[site] != nil {
                    try Task.checkCancellation()
                    do {
                        let url = try await matcher.episodeURL(identity, candidate: candidate, site: site)
                        var result = try await IFDOnlineSourceBridge.sourcePayload(url.absoluteString)
                        result["autoMatch"] = ["title": candidate.title, "year": candidate.year,
                            "season": identity.season ?? 0, "episode": identity.episode ?? 0,
                            "source": site, "url": url.absoluteString, "model": model]
                        payload = result; break
                    } catch { failure = error }
                }
                try Task.checkCancellation()
                guard let result = payload else { throw failure ?? IFDAutoError.message("已识别剧集，但未取得可用弹幕。可粘贴其他来源的单集链接。") }
                await MainActor.run { progress.completedUnitCount = 1; progress.cancellationHandler = nil; completion(result, nil) }
            } catch {
                let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
                let message = cancelled ? "已取消自动匹配。" : ((error as? IFDAutoError)?.localizedDescription
                    ?? "已识别或搜索到候选，但未取得可用弹幕。请检查网络或改用单集链接。")
                let failure = NSError(domain: "InfuseDanmaku.AutoMatch", code: cancelled ? -999 : 1,
                    userInfo: [NSLocalizedDescriptionKey: message])
                await MainActor.run { progress.cancellationHandler = nil; completion(nil, failure) }
            }
        }
        progress.cancellationHandler = { task.cancel() }
        return progress
    }
}
