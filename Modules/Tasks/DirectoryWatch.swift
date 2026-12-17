import Foundation

public final class DirectoryWatch {
    private let source: DispatchSourceFileSystemObject

    /// Watches `todos.json` and, when `alerts` is given, `alerts.json` through one directory event source.
    /// Producers should replace files atomically (write a temporary file, then rename).
    public init(
        folder: URL, update: @escaping @Sendable ([Todo]) -> Void,
        alerts: (@Sendable ([Alert]) -> Void)? = nil
    ) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let queue = DispatchQueue(label: "atoll.todos", qos: .userInitiated)
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete], queue: queue)
        let file = folder.appendingPathComponent("todos.json")
        let notices = folder.appendingPathComponent(AlertFile.name)
        let reload: @Sendable () -> Void = {
            do {
                if let tasks = TodoFile.decode(try Data(contentsOf: file)) { update(tasks) }
            } catch CocoaError.fileReadNoSuchFile {
                update([])
            } catch {
                // Keep the last valid state across a transient read failure.
            }
            guard let alerts else { return }
            do {
                if let list = AlertFile.decode(try Data(contentsOf: notices)) { alerts(list) }
            } catch CocoaError.fileReadNoSuchFile {
                alerts([])
            } catch {
                // Same rule as todos: a half-written or locked file keeps the previous state.
            }
        }
        source.setEventHandler(handler: reload)
        source.setCancelHandler { close(descriptor) }
        source.activate()
        queue.async(execute: reload)
    }

    deinit { source.cancel() }
}
