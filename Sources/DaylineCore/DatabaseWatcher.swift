import Foundation
import Darwin

public final class DatabaseWatcher {
    private let store: DatabaseStore
    private let onChange: (Int) -> Void
    private var dirSource: DispatchSourceFileSystemObject?
    private var dirFD: Int32 = -1
    private var timer: DispatchSourceTimer?
    private var lastSeq: Int
    private let queue = DispatchQueue(label: "com.dayline.dbwatcher")

    public init(store: DatabaseStore, onChange: @escaping (Int) -> Void) {
        self.store = store
        self.onChange = onChange
        self.lastSeq = store.currentChangeSeq()
    }

    public func start() {
        stop()
        lastSeq = store.currentChangeSeq()

        let dirPath = URL(fileURLWithPath: store.path).deletingLastPathComponent().path
        dirFD = open(dirPath, O_EVTONLY)
        if dirFD >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: dirFD,
                eventMask: [.write, .rename, .attrib],
                queue: queue
            )
            source.setEventHandler { [weak self] in
                self?.checkSequence()
            }
            source.setCancelHandler { [weak self] in
                guard let self, self.dirFD >= 0 else { return }
                close(self.dirFD)
                self.dirFD = -1
            }
            source.resume()
            dirSource = source
        }

        // Lightweight fallback poll so WAL writes that touch `-wal` are always caught promptly
        let pollTimer = DispatchSource.makeTimerSource(queue: queue)
        pollTimer.schedule(deadline: .now() + 1.0, repeating: 1.0, leeway: .milliseconds(250))
        pollTimer.setEventHandler { [weak self] in
            self?.checkSequence()
        }
        pollTimer.resume()
        timer = pollTimer
    }

    public func syncKnownSeq(_ seq: Int) {
        queue.async { [weak self] in
            self?.lastSeq = seq
        }
    }

    public func stop() {
        if let source = dirSource {
            dirSource = nil
            source.cancel()
        } else if dirFD >= 0 {
            close(dirFD)
            dirFD = -1
        }
        timer?.cancel()
        timer = nil
    }

    private func checkSequence() {
        let current = store.currentChangeSeq()
        guard current != lastSeq else { return }
        lastSeq = current
        DispatchQueue.main.async { [weak self] in
            self?.onChange(current)
        }
    }

    deinit {
        stop()
    }
}
