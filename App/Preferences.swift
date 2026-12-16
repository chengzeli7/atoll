import Foundation

@MainActor final class Preferences {
    private let file: URL
    private let key = "showPlaybackWhenCollapsed"
    private let pauseKey = "pauseNetEaseForExternalMedia"
    private(set) var autoPause = true
    private(set) var showPlayback = true
    var changed: () -> Void = {}

    init(folder: URL) {
        file = folder.appendingPathComponent("config.json")
        let config = try? read()
        showPlayback = config?[key] as? Bool ?? true
        autoPause = config?[pauseKey] as? Bool ?? true
    }

    private func read() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        else { throw CocoaError(.fileReadCorruptFile) }
        return object
    }

    func toggle() throws { try save(key, !showPlayback) }
    func toggleAutoPause() throws { try save(pauseKey, !autoPause) }
    private func save(_ field: String, _ value: Bool) throws {
        var config = try read()
        config[field] = value
        let bytes = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
        showPlayback = config[key] as? Bool ?? true
        autoPause = config[pauseKey] as? Bool ?? true
        changed()
    }
}
