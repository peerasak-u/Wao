import Foundation

public struct CodexModel: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let efforts: [String]

    public static func catalog(_ json: String) -> [Self] {
        struct Catalog: Decodable {
            struct Entry: Decodable {
                struct Level: Decodable { let effort: String }
                let slug: String
                let displayName: String?
                let visibility: String?
                let supportedReasoningLevels: [Level]?
            }
            let models: [Entry]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let catalog = try? decoder.decode(Catalog.self, from: Data(json.utf8)) else { return [] }
        var seen = Set<String>()
        return catalog.models.compactMap { entry in
            guard entry.visibility == "list", !entry.slug.isEmpty, seen.insert(entry.slug).inserted else { return nil }
            let levels = entry.supportedReasoningLevels?.map(\.effort) ?? []
            return Self(id: entry.slug, title: entry.displayName ?? entry.slug, efforts: levels)
        }
    }
}

extension PolishSettings {
    public func codexEffort(in catalog: [CodexModel]) -> String? {
        let id = model(for: .codex)
        let preferred = codexEfforts[id] ?? "low"
        guard let model = catalog.first(where: { $0.id == id }) else { return preferred }
        if model.efforts.contains(preferred) { return preferred }
        return model.efforts.contains("low") ? "low" : model.efforts.first
    }
}
