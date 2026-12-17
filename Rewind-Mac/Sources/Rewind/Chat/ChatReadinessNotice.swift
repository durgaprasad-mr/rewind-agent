import SwiftUI

/// The bar above the composer when chat has nothing to talk to.
///
/// NOT AN ERROR BANNER, and the difference is the whole point. No send has
/// failed, and none will be attempted, so it carries no status code and offers
/// no retry. The thing it replaces did the opposite: it let the turn go to the
/// network with an empty key and then reported whatever the provider said,
/// which is how a missing model came to be described as a conversation that had
/// grown too long.
///
/// It names BOTH ways out. Running a local model needs no key and no account,
/// and next to "add your API key" that free path would otherwise be invisible.
///
/// Takes its state as a parameter rather than reading `ChatReadiness.current()`,
/// so it can be rendered in the not-ready state on a machine that has a key.
struct ChatReadinessNotice: View {
    let readiness: ChatReadiness
    var openSettings: () -> Void

    var body: some View {
        if !readiness.canSend {
            HStack(alignment: .top, spacing: RewindSpacing.s) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(RewindTheme.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(readiness.headline)
                        .font(RewindTheme.Font.body.weight(.semibold))
                        .foregroundStyle(RewindTheme.textPrimary)
                    Text(readiness.detail)
                        .font(RewindTheme.Font.caption)
                        .foregroundStyle(RewindTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: RewindSpacing.s)
                Button("Open Settings", action: openSettings)
                    .buttonStyle(.plain)
                    .font(RewindTheme.Font.caption.weight(.semibold))
                    .foregroundStyle(RewindTheme.accentPrimary)
            }
            .padding(.horizontal, RewindSpacing.l)
            .padding(.vertical, RewindSpacing.s)
        }
    }
}
