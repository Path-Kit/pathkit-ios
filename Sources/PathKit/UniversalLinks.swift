import Foundation

/// Helpers for extracting PathKit codes from Universal Link URLs, custom
/// scheme URLs (`pkXXXXXXXX://<code>`), and clipboard strings.
public enum UniversalLinks {

    /// Extract a PathKit short code from a URL or arbitrary string.
    /// Recognises:
    ///   https://go.pathkit.dev/<code>
    ///   https://<custom-domain>/<code>
    ///   pk<bundleTail>://<code>
    ///   pathkit://<code>
    public static func extractCode(from input: String?) -> String? {
        guard let input = input, !input.isEmpty else { return nil }
        // Custom scheme — pk… or pathkit
        if let r = input.range(of: #"(?:pathkit|pk[a-z0-9]+)://(?:[a-z]+/)?([A-Za-z0-9\-]{3,64})"#,
                               options: [.regularExpression, .caseInsensitive]) {
            return matchGroup(input: input, range: r, pattern: #"://(?:[a-z]+/)?([A-Za-z0-9\-]{3,64})"#)
        }
        // HTTPS short URL — last path segment
        if let url = URL(string: input), let host = url.host, host.contains("."), !url.path.isEmpty {
            let comps = url.path.split(separator: "/")
            if let last = comps.last, last.count >= 3, last.count <= 64,
               last.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) {
                return String(last)
            }
        }
        return nil
    }

    /// Extract a code from a URL passed by the OS.
    public static func extractCode(from url: URL?) -> String? {
        guard let url = url else { return nil }
        return extractCode(from: url.absoluteString)
    }

    private static func matchGroup(input: String, range: Range<String.Index>, pattern: String) -> String? {
        let sub = String(input[range])
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: sub, range: NSRange(sub.startIndex..., in: sub)),
              m.numberOfRanges >= 2,
              let r = Range(m.range(at: 1), in: sub) else { return nil }
        return String(sub[r])
    }
}
