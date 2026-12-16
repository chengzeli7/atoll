import Foundation

public final class DirectoryWatch {
    private let source: DispatchSourceFileSystemObject

    public init(folder: URL, update: @escaping @Sendable ([Todo]) -> Void) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let queue = DispatchQueue(label: "atoll.todos", qos: .userInitiated)
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete], queue: queue)
        let file = folder.appendingPathComponent("todos.json")
        let reload: @Sendable () -> Void = {
            do {
                if let tasks = TodoFile.decode(try Data(contentsOf: file)) { update(tasks) }
            } catch CocoaError.fileReadNoSuchFile {
                update([])
            } catch {
                // Keep the last valid state across a transient read failure.
            }
        }
        source.setEventHandler(handler: reload)
        source.setCancelHandler { close(descriptor) }
        source.activate()
        queue.async(execute: reload)
    }

    deinit { source.cancel() }
}
