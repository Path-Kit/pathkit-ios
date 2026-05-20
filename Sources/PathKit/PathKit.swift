// PathKit iOS SDK — deferred deep links + attribution + native share.
//
// Usage:
//   import PathKit
//   try await PathKit.shared.configure(apiKey: "pk_live_app_...", appId: "app_...")
//   PathKit.shared.onDeepLink { link in /* link.code, link.data, link.source */ }
//   let match = try await PathKit.shared.matchInstall()
//   try await PathKit.shared.share(.init(title: "…", description: "…", canonicalUrl: URL(...)))
//   try await PathKit.shared.track("add_to_cart", props: ["sku": "r42"])
//
// In SwiftUI / UIKit lifecycle code, also forward `onContinueUserActivity`
// and `onOpenURL` to `PathKit.shared.handle(url:)`:
//
//   .onOpenURL { url in PathKit.shared.handle(url: url, source: .directDeepLink) }
//   .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { ua in
//       if let url = ua.webpageURL { PathKit.shared.handle(url: url, source: .directDeepLink) }
//   }

import Foundation
#if canImport(UIKit)
import UIKit
#endif

public final class PathKit: @unchecked Sendable {

    public static let shared = PathKit()

    private var http: HTTPClient?
    private var appId: String?
    private var deepLinkHandlers: [(DeepLinkEvent) -> Void] = []
    private let queue = DispatchQueue(label: "dev.pathkit.sdk", qos: .userInitiated)
    private let firstLaunchKey = "pk_first_launch_done"
    private let installIdKey = "pk_install_id"

    /// Configure the SDK. Idempotent — subsequent calls update the auth + appId.
    public func configure(apiKey: String, appId: String, baseURL: URL = URL(string: "https://pathkit.dev")!) {
        queue.sync {
            self.http = HTTPClient(apiKey: apiKey, baseURL: baseURL)
            self.appId = appId
        }
    }

    /// Register a handler for deep-link events from any source (UL, AL, clipboard, fingerprint).
    /// Returns a token; pass it to `removeHandler(_:)` to deregister.
    @discardableResult
    public func onDeepLink(_ handler: @escaping (DeepLinkEvent) -> Void) -> UUID {
        let token = UUID()
        queue.sync { self.deepLinkHandlers.append(handler) }
        return token
    }

    /// Forward a Universal Link URL from the app delegate / SwiftUI scene.
    public func handle(url: URL, source: DeepLinkSource = .directDeepLink) {
        guard let code = UniversalLinks.extractCode(from: url) else { return }
        // Fire-and-forget delivery confirmation
        Task { try? await resolve(code: code, source: source) }
        notify(.init(code: code, source: source, data: nil, destWeb: nil))
    }

    // ------------------------------------------------------------------- match

    /// First-launch deferred deep-link resolver. Tries clipboard, then IP match.
    /// Call once on first launch (e.g. from `AppDelegate.didFinishLaunching` or
    /// `@main`'s `init`). Idempotent across launches via UserDefaults flag.
    @discardableResult
    public func matchInstall(force: Bool = false) async throws -> MatchResult {
        guard let http = http, let appId = appId else { throw PathKitError.notConfigured }

        if !force {
            if UserDefaults.standard.object(forKey: firstLaunchKey) != nil {
                return MatchResult(found: false, source: "not_first_launch")
            }
        }

        #if canImport(UIKit)
        // 1. Clipboard fallback — PathKit's resolve page seeds the clipboard with
        // `pkXXXXXXXX://<code>` just before redirecting to the App Store.
        let text = UIPasteboard.general.string ?? ""
        if let code = UniversalLinks.extractCode(from: text) {
            try? await resolve(code: code, source: .clipboard)
            notify(.init(code: code, source: .clipboard, data: nil, destWeb: nil))
            markLaunched()
            return MatchResult(found: true, source: "clipboard", code: code)
        }
        #endif

        // 2. IP-based deferred match
        do {
            let body: [String: Any] = ["app_id": appId, "install_id": installId()]
            let json: MatchResponse = try await http.post("/v1/match", body: body)
            if json.found, let code = json.code {
                try? await resolve(code: code, source: .fingerprint)
                notify(.init(code: code, source: .fingerprint, data: json.data, destWeb: json.destWeb))
                markLaunched()
                return MatchResult(found: true, source: "fingerprint", code: code, data: json.data)
            }
        } catch {
            // Network failures must not block app startup.
        }
        markLaunched()
        return MatchResult(found: false, source: "no_match")
    }

    // ------------------------------------------------------------------- share

    public struct ShareContent: Sendable {
        public var title: String?
        public var description: String?
        public var imageURL: URL?
        public var canonicalURL: URL?
        public var data: [String: AnyEncodable]?
        public init(title: String? = nil, description: String? = nil, imageURL: URL? = nil,
                    canonicalURL: URL? = nil, data: [String: AnyEncodable]? = nil) {
            self.title = title; self.description = description
            self.imageURL = imageURL; self.canonicalURL = canonicalURL; self.data = data
        }
    }

    /// Create a shareable link + (on iOS) present the share sheet from the
    /// supplied view controller. Returns the created link's short URL.
    @discardableResult
    public func share(_ content: ShareContent, from presenter: AnyObject? = nil) async throws -> ShareResult {
        guard let http = http, let appId = appId else { throw PathKitError.notConfigured }
        var body: [String: Any] = ["app_id": appId]
        if let t = content.title { body["title"] = t }
        if let d = content.description { body["description"] = d }
        if let i = content.imageURL { body["image"] = i.absoluteString }
        if let u = content.canonicalURL { body["canonical_url"] = u.absoluteString }
        if let data = content.data {
            var enc: [String: Any] = [:]
            for (k, v) in data { enc[k] = v.value }
            body["data"] = enc
        }
        body["channel"] = "share"
        body["feature"] = "share"

        let resp: ShareResponse = try await http.post("/v1/share", body: body)
        let shortURL = URL(string: resp.url) ?? URL(string: "https://pathkit.dev")!

        #if canImport(UIKit)
        if let vc = presenter as? UIViewController {
            await MainActor.run {
                let items: [Any] = {
                    var arr: [Any] = [shortURL]
                    if let t = resp.share.title { arr.insert(t, at: 0) }
                    return arr
                }()
                let act = UIActivityViewController(activityItems: items, applicationActivities: nil)
                vc.present(act, animated: true)
            }
        }
        #endif

        return ShareResult(url: shortURL, code: resp.code, share: resp.share)
    }

    // ------------------------------------------------------------------- track

    /// Track a custom analytics event.
    @discardableResult
    public func track(_ event: String, props: [String: AnyEncodable] = [:]) async throws -> Void {
        guard let http = http else { throw PathKitError.notConfigured }
        var propsAny: [String: Any] = [:]
        for (k, v) in props { propsAny[k] = v.value }
        let body: [String: Any] = [
            "name": event,
            "props": propsAny,
            "install_id": installId()
        ]
        let _: EmptyResponse = try await http.post("/v1/events", body: body)
    }

    /// Confirm in-app delivery of a deep link (idempotent within the minute).
    /// Usually called automatically by `handle(url:source:)` and `matchInstall()`.
    public func resolve(code: String, source: DeepLinkSource) async throws {
        guard let http = http else { throw PathKitError.notConfigured }
        let body: [String: Any] = [
            "code": code,
            "source": source.rawValue,
            "install_id": installId()
        ]
        let _: EmptyResponse = try await http.post("/v1/resolve", body: body)
    }

    // ---------------------------------------------------------------- private

    private func notify(_ evt: DeepLinkEvent) {
        let handlers = queue.sync { self.deepLinkHandlers }
        for h in handlers { h(evt) }
    }

    private func markLaunched() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: firstLaunchKey)
    }

    /// Stable install ID stored in UserDefaults. Not a device ID — just a
    /// per-install salt so PathKit can stitch deep-link events across an
    /// install's lifetime. See PrivacyInfo.xcprivacy.
    private func installId() -> String {
        if let id = UserDefaults.standard.string(forKey: installIdKey) {
            return id
        }
        let id = "iid_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(28)
        UserDefaults.standard.set(String(id), forKey: installIdKey)
        return String(id)
    }
}

// MARK: - Public types

public enum DeepLinkSource: String, Sendable {
    case directDeepLink = "direct_deeplink"
    case clipboard      = "clipboard"
    case fingerprint    = "fingerprint"
    case inApp          = "in_app"
}

public struct DeepLinkEvent: Sendable {
    public let code: String
    public let source: DeepLinkSource
    public let data: [String: AnyDecodable]?
    public let destWeb: String?
}

public struct MatchResult: Sendable {
    public let found: Bool
    public let source: String
    public var code: String? = nil
    public var data: [String: AnyDecodable]? = nil
}

public struct ShareResult: Sendable {
    public let url: URL
    public let code: String
    public let share: SharePayload
}

public struct SharePayload: Sendable, Codable {
    public let title: String?
    public let text: String
    public let url: String
}

public enum PathKitError: Error, LocalizedError, Sendable {
    case notConfigured
    case http(status: Int, code: String?, message: String?)
    case decoding(String)
    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "PathKit.shared.configure(apiKey:appId:) must be called before use"
        case .http(let s, let c, let m): return "PathKit HTTP \(s) \(c ?? "")\(m.map { ": \($0)" } ?? "")"
        case .decoding(let s): return "PathKit decoding error: \(s)"
        }
    }
}

/// Type-erased Encodable for the `data` and `props` bags. Lets callers pass
/// strings / numbers / nested dicts without us needing to fully type the JSON.
public struct AnyEncodable: @unchecked Sendable, Encodable {
    public let value: Any
    public init(_ v: Any) { self.value = v }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch value {
        case let v as String: try c.encode(v)
        case let v as Int: try c.encode(v)
        case let v as Double: try c.encode(v)
        case let v as Bool: try c.encode(v)
        case let v as [Any]: try c.encode(v.map(AnyEncodable.init))
        case let v as [String: Any]: try c.encode(v.mapValues(AnyEncodable.init))
        case is NSNull: try c.encodeNil()
        default: try c.encodeNil()
        }
    }
}

/// Type-erased Decodable for free-form `data` payloads coming back from the server.
public struct AnyDecodable: @unchecked Sendable, Decodable {
    public let value: Any
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = NSNull(); return }
        if let s = try? c.decode(String.self) { value = s; return }
        if let b = try? c.decode(Bool.self) { value = b; return }
        if let i = try? c.decode(Int.self) { value = i; return }
        if let d = try? c.decode(Double.self) { value = d; return }
        if let arr = try? c.decode([AnyDecodable].self) { value = arr.map(\.value); return }
        if let obj = try? c.decode([String: AnyDecodable].self) { value = obj.mapValues(\.value); return }
        value = NSNull()
    }
}
