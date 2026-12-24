import Foundation

extension String {
    func matches(_ pattern: String) -> Bool {
        range(of: pattern, options: .regularExpression) == (startIndex..<endIndex)
    }
}

enum Evidence: Sendable, Equatable {
    case click(String)
    case referral(String)

    static func parse(_ url: URL, host: String?, key: String, test: Bool) -> Evidence? {
        guard url.absoluteString.utf8.count <= 4096,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https",
              let domain = parts.percentEncodedHost?.lowercased(),
              parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        let merchant = domain == host && parts.percentEncodedPath == "/sm/" + key
        let preview = test && domain == "api.supermacaw.com" && parts.percentEncodedPath == "/api/mobile/r/" + key
        guard merchant || preview else { return nil }
        let values = parts.queryItems?.filter { $0.name == "ref" || $0.name == "sm_click" }
        guard values?.count == 1, let item = values?.first, let value = item.value else { return nil }
        if item.name == "ref", value.matches("[a-zA-Z0-9_-]{2,128}") { return .referral(value) }
        if item.name == "sm_click", UUID(uuidString: value) != nil { return .click(value) }
        return nil
    }
}
