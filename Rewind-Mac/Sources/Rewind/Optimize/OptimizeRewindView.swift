import SwiftUI
import AppKit

/// Whether the Optimize Rewind panel is open, shared so the command palette can
/// open it as well as the button.
@MainActor
final class OptimizeState: ObservableObject {
    static let shared = OptimizeState()
    @Published var isOpen = false
}

/// The copy the panel and the first-run flow share, so they cannot drift.
enum OptimizeCopy {
    static let title = "Optimize Rewind"
    static let subtitle = "Say what you want Rewind to do differently. Rewind writes a work order, your coding agent builds it, and you approve it at three points."
    static let placeholder = "Make the accent red. Add a timer to Today. Hide Meetings."
    static let pasteHint = "Paste it into Claude Code, Codex, Cursor or any coding agent."
    static func copied(_ id: String) -> String { "Copied \(id). Paste it into your coding agent." }
    /// The Change it box takes screenshots by drop or paste.
    static let removeScreenshot = "Remove screenshot"
    static func screenshot(_ n: Int) -> String { "Screenshot \(n)" }
    /// An order with no new line for `WorkOrderStore.quietAfter`.
    static let waitingTitle = "Waiting for your agent"
    static let waitingLine = "No word for 30 minutes. Paste it again, or remove it."
}

/// Under the REWIND OS wordmark: not a rail row, so the row count does not move.
struct OptimizeRewindButton: View {
    @ObservedObject private var store = WorkOrderStore.shared
    @ObservedObject private var state = OptimizeState.shared

    var body: some View {
        Button { state.isOpen.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 10, weight: .semibold))
                Text(OptimizeCopy.title)
                    .font(.caption.weight(.semibold))
                if store.waitingOnYou > 0 {
                    Circle().fill(RewindTheme.warnAmber).frame(width: 6, height: 6)
                        .accessibilityLabel("\(store.waitingOnYou) waiting on your review")
                }
            }
            .foregroundStyle(RewindTheme.accentPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(RewindTheme.accentPrimary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help(OptimizeCopy.subtitle)
        .rewindPopover(isPresented: $state.isOpen, arrowEdge: .trailing) {
            OptimizeRewindPanel(store: store, state: state)
        }
        // Keeps the dot honest while an agent is working, without a timer
        // anywhere else: this view is on screen whenever the sidebar is.
        .task { await store.pollWhileActive() }
    }
}

struct OptimizeRewindPanel: View {
    @ObservedObject var store: WorkOrderStore
    @ObservedObject var state: OptimizeState
    @State private var request = ""
    @State private var confirmation = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(OptimizeCopy.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(RewindTheme.textPrimary)
            Text(OptimizeCopy.subtitle)
                .font(.caption)
                .foregroundStyle(RewindTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $request)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 78)
                    .background(RoundedRectangle(cornerRadius: 10).fill(RewindTheme.textTertiary.opacity(0.10)))
                    .accessibilityLabel("What should Rewind do differently")
                if request.isEmpty {
                    Text(OptimizeCopy.placeholder)
                        .font(.body)
                        .foregroundStyle(RewindTheme.textTertiary)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .allowsHitTesting(false)
                }
            }

            HStack(spacing: 10) {
                Button("Copy work order") { copyNew() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(WorkOrderPrompt.clean(request) == nil)
                Text(confirmation.isEmpty ? OptimizeCopy.pasteHint : confirmation)
                    .font(.caption)
                    .foregroundStyle(confirmation.isEmpty ? RewindTheme.textTertiary : RewindTheme.successMint)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !store.orders.isEmpty {
                Divider()
                Text("WORK ORDERS")
                    .font(RewindTheme.Font.microCaps)
                    .foregroundStyle(RewindTheme.textTertiary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.orders) { order in
                            WorkOrderRow(order: order, store: store) { confirmation = OptimizeCopy.copied(order.id) }
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(18)
        .frame(width: 440)
        .tint(RewindTheme.accentPrimary)
        // No poll here: the store watches every order's files and publishes
        // each line the moment the agent writes it.
        .onAppear { store.reload() }
    }

    private func copyNew() {
        guard let order = store.createAndCopy(request) else { return }
        confirmation = OptimizeCopy.copied(order.id)
        request = ""
    }
}

enum OptimizeClipboard {
    static func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}

struct WorkOrderRow: View {
    let order: WorkOrderStore.Order
    let store: WorkOrderStore
    let onCopy: () -> Void

    var body: some View {
        // The station moves the moment the agent writes, through the store's
        // watcher. The clock only moves the quiet state, so once a minute is
        // plenty.
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            content(waiting: order.isWaiting(now: timeline.date))
        }
    }

    private func content(waiting: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(order.request)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(RewindTheme.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(order.updated, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(RewindTheme.textTertiary)
            }
            WorkOrderLine(stage: order.progress.stage)
            if waiting {
                Text(OptimizeCopy.waitingTitle)
                    .font(RewindType.body)
                    .foregroundStyle(RewindTheme.warnAmber)
                Text(OptimizeCopy.waitingLine)
                    .font(RewindType.caption)
                    .foregroundStyle(RewindTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(statusLine)
                    .font(.caption)
                    .foregroundStyle(order.progress.stage.isReview ? RewindTheme.warnAmber : RewindTheme.textSecondary)
                    .lineLimit(2)
            }
            HStack(spacing: 14) {
                Button("Copy again") {
                    if let text = store.workOrderText(order) {
                        OptimizeClipboard.copy(text)
                        store.copiedAgain(order.id)
                        onCopy()
                    }
                }
                if !waiting {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([order.workOrderFile]) }
                }
                DestructiveButton("Remove",
                                  question: "Remove this work order?",
                                  detail: "Deletes its folder under ~/.rewind/work-orders, including your agent's progress notes. Anything the agent already changed in Rewind stays changed.",
                                  confirmLabel: "Remove") { store.remove(order.id) }
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
    }

    private var statusLine: String {
        let stage = order.progress.stage
        let note = order.progress.note
        if stage.isReview { return "\(stage.title). Answer your agent. \(note)".trimmingCharacters(in: .whitespaces) }
        return note.isEmpty ? stage.title : "\(stage.title): \(note)"
    }
}

/// The twelve stations and three reviews, fifteen stops, as one line of
/// marks filled up to where the agent last reported. Reviews are diamonds,
/// because they are the person's.
struct WorkOrderLine: View {
    let stage: WorkOrderStage

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(WorkOrderStage.line.enumerated()), id: \.offset) { index, station in
                mark(station, reached: index < stage.position,
                     current: !stage.isFinished && index == stage.position - 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stage.title), \(stage.position) of \(WorkOrderStage.line.count)")
    }

    @ViewBuilder
    private func mark(_ station: WorkOrderStage, reached: Bool, current: Bool) -> some View {
        let color: Color = stage == .stopped ? RewindTheme.textTertiary
            : current && station.isReview ? RewindTheme.warnAmber
            : reached ? RewindTheme.accentPrimary : RewindTheme.textTertiary.opacity(0.35)
        if station.isReview {
            Rectangle().fill(color).frame(width: 7, height: 7).rotationEffect(.degrees(45))
        } else {
            Circle().fill(color).frame(width: current ? 8 : 6, height: current ? 8 : 6)
        }
    }
}
