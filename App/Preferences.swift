import Foundation

@MainActor final class Preferences {
    private let file: URL
    private let key = "showPlaybackWhenCollapsed"
    private let pauseKey = "pauseNetEaseForExternalMedia"
    private let memoryKey = "memoryPressureAlerts"
    private(set) var autoPause = true
    /// Raise an alert when the kernel reports memory pressure and little memory is free.
    private(set) var memoryAlerts = true
    private(set) var showPlayback = true
    var changed: () -> Void = {}

    init(folder: URL) {
        file = folder.appendingPathComponent("config.json")
        let config = try? read()
        showPlayback = config?[key] as? Bool ?? true
        autoPause = config?[pauseKey] as? Bool ?? true
        memoryAlerts = config?[memoryKey] as? Bool ?? true
    }

    private func read() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        else { throw CocoaError(.fileReadCorruptFile) }
        return object
    }

    func toggle() throws { try save(key, !showPlayback) }
    func toggleAutoPause() throws { try save(pauseKey, !autoPause) }
    func toggleMemoryAlerts() throws { try save(memoryKey, !memoryAlerts) }
    private func save(_ field: String, _ value: Bool) throws {
        var config = try read()
        config[field] = value
        let bytes = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
        showPlayback = config[key] as? Bool ?? true
        autoPause = config[pauseKey] as? Bool ?? true
        memoryAlerts = config[memoryKey] as? Bool ?? true
        changed()
    }
}
