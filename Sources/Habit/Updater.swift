import AppKit
import Combine

/// Self-update for source installs. build.sh stamps the app with the checkout it
/// was built from; we compare that commit to the branch's upstream, and updating
/// means `git pull` + `./build.sh install` + relaunch.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle
        case available(Int)
        case updating
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    private let sourceDir: URL?
    private let builtCommit: String?
    private var timer: Timer?

    init() {
        let info = Bundle.main.infoDictionary
        sourceDir = (info?["HabitSourceDir"] as? String).map { URL(fileURLWithPath: $0) }
        builtCommit = info?["HabitCommit"] as? String
        guard canUpdate else { return }
        Task { await check() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { await self?.check() }
        }
    }

    var canUpdate: Bool {
        guard let dir = sourceDir, let commit = builtCommit, !commit.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path)
    }

    /// Returns how many commits upstream is ahead of this build, or nil if the check failed.
    @discardableResult
    func check() async -> Int? {
        guard canUpdate, state != .updating, let dir = sourceDir, let commit = builtCommit else { return nil }
        guard await Self.run(["git", "fetch", "--quiet"], in: dir).ok else { return nil }
        let r = await Self.run(["git", "rev-list", "--count", "\(commit)..@{u}"], in: dir)
        guard r.ok, let n = Int(r.out.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        state = n > 0 ? .available(n) : .idle
        return n
    }

    /// Menu command: checks now and always reports the result.
    func checkManually() {
        Task {
            guard canUpdate else {
                return alert("Updates unavailable", "This copy wasn\u{2019}t built from a git checkout with ./build.sh.")
            }
            switch await check() {
            case nil: alert("Couldn\u{2019}t check for updates", "Make sure you\u{2019}re online and the source folder still exists.")
            case 0: alert("Habit is up to date", "")
            default: break // banner shows
            }
        }
    }

    func update() {
        guard canUpdate, let dir = sourceDir else { return }
        state = .updating
        Task {
            let pull = await Self.run(["git", "pull", "--ff-only", "--quiet"], in: dir)
            guard pull.ok else { return state = .failed(pull.out) }
            let build = await Self.run(["./build.sh", "install"], in: dir)
            guard build.ok else { return state = .failed(build.out) }
            relaunch()
        }
    }

    func showFailure() {
        guard case .failed(let log) = state else { return }
        alert("Update failed", String(log.suffix(1500)))
        state = .idle
    }

    private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open /Applications/Habit.app"]
        try? p.run()
        NSApp.terminate(nil)
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    private static func run(_ args: [String], in dir: URL) async -> (ok: Bool, out: String) {
        await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = args
            p.currentDirectoryURL = dir
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
            env["GIT_TERMINAL_PROMPT"] = "0"
            p.environment = env
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            do { try p.run() } catch { return (false, error.localizedDescription) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self))
        }.value
    }
}
