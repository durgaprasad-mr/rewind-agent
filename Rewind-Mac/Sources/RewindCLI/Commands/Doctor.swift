import ArgumentParser
import Foundation
import RewindSetupCore

// MARK: - rewind doctor

struct Doctor: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "What this Mac has. Asks for nothing and changes nothing.")

    /// Accepted by every command, and it means one thing on all of
    /// them. See InputPolicy.
    @OptionGroup var input: InputPolicy

    func run() throws {
        let frame = Frame()
        let r = frame.renderer
        let client = ControlClient()
        frame.open(.look, "Nothing on this screen asks you for anything.")

        let app = FileManager.default.fileExists(atPath: "/Applications/Rewind.app")
        print(r.row(state: app ? .satisfied : .needed,
                    label: "Rewind.app", detail: "/Applications/Rewind.app", labelWidth: 22))

        let running = client.isAvailable
        print(r.row(state: running ? .satisfied : .optional,
                    label: "Control socket", detail: client.socketPath, labelWidth: 22))

        let statusResult = SetupStatusReader.read()
        switch statusResult {
        case .success(let s):
            let age = SetupStatusReader.age(of: s).map(Status.ago) ?? "unknown age"
            print(r.row(state: .satisfied, label: "Setup status",
                        detail: "schema \(s.schema), \(age)", labelWidth: 22))
            print(r.row(state: .satisfied, label: "Rewind version",
                        detail: s.appVersion, labelWidth: 22))
        case .failure:
            print(r.row(state: .needed, label: "Setup status",
                        detail: SetupStatusReader.defaultURL.path, labelWidth: 22))
        }

        print("")
        print(r.legend([.satisfied, .needed, .optional]))
        print("")

        // Doctor's whole job is to name the next action, so it ends by naming one.
        if !app {
            print(r.prose("Rewind is not installed at /Applications/Rewind.app. Nothing else here "
                          + "can be true until it is."))
            leave(.waitingOnYou)
        }
        if !running {
            print(r.prose("Rewind is not running, so nothing can recompute the setup status or "
                          + "act on your behalf. Open it and run this again."))
            leave(.waitingOnYou)
        }
        guard case .success(let status) = statusResult else {
            if case .failure(let e) = statusResult { leave(frame.explain(e)) }
            leave(.failed)
        }
        // THE SAME ANSWER `rewind next` GIVES. Doctor said "in order" on a Mac where next named
        // Mail server as blocking Mailbox, because it only checked that Rewind runs. It now
        // asks the one decision both commands share, and points at next for the remedy.
        switch NextStep.pick(status, signInExpired: ClaudeSignIn.expired()) {
        case .chooseFeatures:
            print(r.prose("Rewind runs, and nothing is turned on yet. rewind next says where to "
                          + "start."))
            leave(.waitingOnYou)
        case .unblock(let cap, let blocking, let orUnblocks):
            print(r.prose("Rewind runs, and \(cap.label) is still missing: "
                          + NextStep.unblockClauses(blocking: blocking.map(\.label),
                                                    orUnblocks: orUnblocks.map(\.label),
                                                    list: r.list)
                          + ". rewind next says what to do."))
            leave(.waitingOnYou)
        case .chooseOne(let options, let needed, let blocking):
            let n = blocking.count
            print(r.prose("Rewind runs, and none of \(r.either(options.map(\.label))) is set up: "
                          + "\(n) feature\(n == 1 ? "" : "s") you turned on cannot run until "
                          + (needed == 1 ? "one of them is" : "\(needed) of them are")
                          + ", namely "
                          + r.list(blocking.map(\.label)) + ". rewind next says what to do."))
            leave(.waitingOnYou)
        case .turnOn(let needs, let feature):
            let names = needs.map { id in status.features.first { $0.id == id }?.label ?? id }
            print(r.prose("Rewind runs, and \(feature.label) needs \(r.list(names)), which "
                          + (names.count == 1 ? "is" : "are") + " off. rewind next says what "
                          + "to do."))
            leave(.waitingOnYou)
        case .signIn(let blocking):
            print(r.prose("Rewind runs, and Claude's sign-in has expired: "
                          + ClaudeSignIn.blockedPhrase(blocking.map(\.label), list: r.list)
                          + " until you sign in. rewind next says what to do."))
            leave(.waitingOnYou)
        case .nothingRequired:
            print(r.prose("Everything this command can check is in order."))
            leave(.done)
        }
    }
}
