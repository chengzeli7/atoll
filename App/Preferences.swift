import Foundation

@MainActor final class Preferences {
    private let file: URL
    private let key = "showPlaybackWhenCollapsed"
    private(set) var showPlayback = true
    var changed: () -> Void = {}

    init(folder: URL) {
        file = folder.appendingPathComponent("config.json")
        showPlayback = (try? read()[key] as? Bool) ?? true
    }

    private func read() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        else { throw CocoaError(.fileReadCorruptFile) }
        return object
    }

    func toggle() throws {
        var config = try read()
        config[key] = !showPlayback
        let bytes = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
        showPlayback.toggle()
        changed()
    }
}
