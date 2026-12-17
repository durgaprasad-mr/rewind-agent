import SwiftUI

// Slim persistent activity strip (blueprint section 03). Sits at the bottom
// of the main window content area: live swarm jobs as phase dots, an
// estimated-cost ticker, and a Foundry cycle chip when the governor is mid
// pass. Auto-hides with a smooth height collapse when nothing is alive.
//
// Integration (LaunchRootView): wrap the detail Group in a VStack(spacing: 0)
// and append:
//
//   ActivityStripView { kind in
//       selection = (kind == .foundry) ? .selfUpgrade : .agents
//   }
//
// Clicking a dot or the strip background jumps to the Agents tab; clicking
// the Foundry chip jumps to Self-Upgrade.

struct ActivityStripView: View {

    @ObservedObject private var model = ActivityStripModel.shared

    // Click-through router. The host decides what "open" means (tab
    // selection in LaunchRootView, window open elsewhere).
    var onOpen: (ActivityDot.Kind) -> Void = { _ in }

    static let stripHeight: CGFloat = 28

    var body: some View {
        strip
            .frame(height: model.isVisible ? Self.stripHeight : 0)
            .opacity(model.isVisible ? 1 : 0)
            .clipped()
            .animation(MotionTokens.gated(MotionTokens.easeOutSlow), value: model.isVisible)
            .accessibilityHidden(!model.isVisible)
    }

    private var strip: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: RewindSpacing.s) {
                if let pass = model.foundryPass {
                    foundryChip(pass)
                }
                dotsRow
                Spacer(minLength: RewindSpacing.s)
                if let label = model.costLabel {
                    Text(label)
                        .font(RewindType.microCaps)
                        .kerning(0.8)
                        .foregroundStyle(RewindTheme.textTertiary)
                        .help("Sum of live jobs' token-spend estimates at API-equivalent rates. Never billed; subscription powered.")
                }
            }
            .padding(.horizontal, RewindSpacing.m)
            .frame(maxHeight: .infinity)
        }
        .background(RewindTheme.base)
        .contentShape(Rectangle())
        .onTapGesture { onOpen(.swarm) }
    }

    // MARK: Dots

    private var dotsRow: some View {
        HStack(spacing: RewindSpacing.xs + 2) {
            ForEach(model.dots) { dot in
                Button {
                    onOpen(dot.kind)
                } label: {
                    Circle()
                        .fill(Self.color(for: dot.phase))
                        .frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help(dot.tooltip)
                .accessibilityLabel(dot.tooltip)
            }
        }
    }

    static func color(for phase: ActivityDot.Phase) -> Color {
        switch phase {
        case .queued: return RewindTheme.textTertiary
        case .running: return RewindTheme.accentPrimary
        case .waiting: return RewindTheme.warnAmber
        case .done: return RewindTheme.successMint
        case .failed: return RewindTheme.destructiveRose
        case .cancelled: return RewindTheme.textTertiary.opacity(0.6)
        }
    }

    // MARK: Foundry cycle chip

    private func foundryChip(_ pass: FoundryCyclePass) -> some View {
        Button {
            onOpen(.foundry)
        } label: {
            HStack(spacing: RewindSpacing.xs) {
                Image(systemName: "hammer.fill")
                    .font(.system(size: 8, weight: .bold))
                Text(pass.displayName.uppercased())
                    .font(RewindType.microCaps)
                    .kerning(0.8)
            }
            .foregroundStyle(RewindTheme.accentCo)
            .padding(.horizontal, RewindSpacing.s).padding(.vertical, 3)
            .background(Capsule().fill(RewindTheme.accentCo.opacity(0.12)))
            .overlay(Capsule().stroke(RewindTheme.accentCo.opacity(0.35), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .help("Self-Upgrade \(pass.displayName) in progress. Click to open it.")
    }
}

// MARK: - Orb-adjacent swarm badge

// FoundryStatusBadge-style count of RUNNING swarm jobs, for the sidebar hero
// next to the orb. Integration (LaunchRootView.sidebarHero, beside the
// existing FoundryStatusBadge call):
//
//   ActivitySwarmBadge { selection = .agents }
//
struct ActivitySwarmBadge: View {
    @ObservedObject private var model = ActivityStripModel.shared
    var action: (() -> Void)? = nil

    var body: some View {
        if model.runningCount > 0 {
            Button {
                action?()
            } label: {
                HStack(spacing: RewindSpacing.xs) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text("\(model.runningCount)")
                        .font(RewindType.microCaps)
                        .kerning(0.5)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, RewindSpacing.s).padding(.vertical, RewindSpacing.xs)
                .background(Capsule().fill(RewindTheme.iridescent))
                .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 0.8))
                .shadow(color: RewindTheme.violetGlow(), radius: 6)
            }
            .buttonStyle(.plain)
            .help("\(model.runningCount) swarm \(model.runningCount == 1 ? "job" : "jobs") running")
        }
    }
}
