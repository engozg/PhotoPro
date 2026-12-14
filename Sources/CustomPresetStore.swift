import Foundation

/// Kullanıcının kendi kaydettiği özel düzenleme ön ayarı.
public struct CustomPreset: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let createdAt: Date
    public let recipe: EditRecipe

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date(), recipe: EditRecipe) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.recipe = recipe
    }
}

/// Özel ön ayarları yerel JSON dosyasında kalıcı olarak saklayan depo.
public final class CustomPresetStore: @unchecked Sendable {
    public let storageURL: URL

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = appSupport
                .appendingPathComponent("PhotoPro", isDirectory: true)
                .appendingPathComponent("custom-presets.json")
        }
    }

    public func loadAll() -> [CustomPreset] {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([CustomPreset].self, from: data)) ?? []
    }

    @discardableResult
    public func save(name: String, recipe: EditRecipe) throws -> CustomPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Özel Stil" : trimmed

        var storedRecipe = recipe
        // Görsele özel koordinatlı fırça/arka plan maskesi taşımayan stil kısımlarını sakla
        storedRecipe.spotStrokes = []

        let preset = CustomPreset(name: finalName, recipe: storedRecipe)
        var list = loadAll()
        list.insert(preset, at: 0)
        try persist(list)
        return preset
    }

    @discardableResult
    public func delete(id: UUID) throws -> [CustomPreset] {
        var list = loadAll()
        list.removeAll { $0.id == id }
        try persist(list)
        return list
    }

    private func persist(_ list: [CustomPreset]) throws {
        let dir = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(list)
        try data.write(to: storageURL, options: .atomic)
    }
}
