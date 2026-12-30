import Foundation
import ManagedSettings

/// Something being blocked: an app, a whole category of apps, or a website.
///
/// Screen Time never tells us which app is which (for privacy). It gives out opaque tokens,
/// which we save as text IDs so the bank can track minutes for each one.
enum BlockedItem: Hashable {
    case app(ApplicationToken)
    case category(ActivityCategoryToken)
    case web(WebDomainToken)

    var id: String {
        switch self {
        case .app(let token): "app:" + Self.encode(token)
        case .category(let token): "cat:" + Self.encode(token)
        case .web(let token): "web:" + Self.encode(token)
        }
    }

    init?(id: String) {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "app": guard let t: ApplicationToken = Self.decode(parts[1]) else { return nil }; self = .app(t)
        case "cat": guard let t: ActivityCategoryToken = Self.decode(parts[1]) else { return nil }; self = .category(t)
        case "web": guard let t: WebDomainToken = Self.decode(parts[1]) else { return nil }; self = .web(t)
        default: return nil
        }
    }

    private static func encode<T: Encodable>(_ token: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(token))?.base64EncodedString() ?? ""
    }

    private static func decode<T: Decodable>(_ text: String) -> T? {
        guard let data = Data(base64Encoded: text) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

extension Array where Element == String {
    /// The blocked items these IDs stand for, skipping any that can't be read.
    var blockedItems: [BlockedItem] { compactMap(BlockedItem.init(id:)) }
}
