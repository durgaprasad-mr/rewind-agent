import AppKit
import Foundation

/// Owns the loopback companion process and reopens its URL while it is running.
@MainActor
final class RewindStudio {
    static let shared = RewindStudio()

    private var process: Process?
    private var ready: URL?
    private var pipe: Pipe?
    private var startupBytes = Data()
    private var deadline: Task<Void, Never>?

    func open() {
        if let ready, process?.isRunning == true {
            NSWorkspace.shared.open(ready)
            return
        }
        if process?.isRunning == true { return }
        stop()
        guard let package = Bundle.main.url(forResource: "rewind-agent", withExtension: "pyz") else {
            alert("The Media Studio package is missing. Rebuild Rewind Agent with the macOS bundle script.")
            return
        }

        let child = Process()
        let output = Pipe()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        child.arguments = ["python3", package.path, "--port", "0"]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/Library/Frameworks/Python.framework/Versions/Current/bin:/usr/bin:/bin"
        child.environment = environment
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        child.standardInput = FileHandle.nullDevice
        process = child
        pipe = output

        output.fileHandleForReading.readabilityHandler = { [weak self, weak child] handle in
            let bytes = handle.availableData
            if bytes.isEmpty { handle.readabilityHandler = nil }
            Task { @MainActor in
                guard let child else { return }
                self?.receive(bytes, from: child)
            }
        }
        child.terminationHandler = { [weak self] terminated in
            Task { @MainActor in
                guard let self, self.process === terminated else { return }
                let failedToStart = self.ready == nil
                self.stop()
                if failedToStart {
                    self.alert("Media Studio could not start. Install Python 3.10 or newer, then try again.")
                }
            }
        }
        do {
            try child.run()
        } catch {
            stop()
            alert("Could not launch Media Studio: \(error.localizedDescription)")
            return
        }
        deadline = Task { @MainActor [weak self, weak child] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self, let child, self.process === child, self.ready == nil else { return }
            self.stop()
            self.alert("Media Studio did not start in time. Check your Python installation and try again.")
        }
    }

    func stop() {
        deadline?.cancel()
        deadline = nil
        pipe?.fileHandleForReading.readabilityHandler = nil
        pipe = nil
        let child = process
        process = nil
        ready = nil
        startupBytes.removeAll(keepingCapacity: false)
        child?.terminationHandler = nil
        if child?.isRunning == true { child?.terminate() }
    }

    private func receive(_ data: Data, from child: Process) {
        guard process === child, ready == nil else { return }
        guard !data.isEmpty else { return }
        startupBytes.append(data)
        if startupBytes.count > 1024 {
            stop()
            alert("Media Studio returned an invalid startup address.")
            return
        }
        guard let newline = startupBytes.firstIndex(of: 10) else { return }
        let line = String(decoding: startupBytes[..<newline], as: UTF8.self)
        let prefix = "Rewind Agent: "
        guard line.hasPrefix(prefix),
              var endpoint = URLComponents(string: String(line.dropFirst(prefix.count))),
              endpoint.scheme == "http", endpoint.host == "127.0.0.1",
              let port = endpoint.port, (1...65535).contains(port),
              endpoint.user == nil, endpoint.password == nil, endpoint.query == nil,
              endpoint.path.isEmpty, endpoint.fragment == nil else {
            stop()
            alert("Media Studio returned an invalid startup address.")
            return
        }
        endpoint.path = "/"
        endpoint.fragment = "studio"
        guard let url = endpoint.url else { return }
        ready = url
        deadline?.cancel()
        deadline = nil
        NSWorkspace.shared.open(url)
    }

    private func alert(_ message: String) {
        let notice = NSAlert()
        notice.messageText = "Media Studio"
        notice.informativeText = message
        notice.runModal()
    }
}
