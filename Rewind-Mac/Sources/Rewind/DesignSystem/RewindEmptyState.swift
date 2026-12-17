import SwiftUI

// Blueprint 02: the one empty state. Icon, one line, optional detail line,
// optional CTA, optional voice hint rendered italic as: say: "Rewind, ..."
// Replaces every hand-rolled Spacer/Image/Text/Spacer stack in the PIM tabs.
struct RewindEmptyState: View {
    let icon: String
    let line: String
    var detail: String? = nil
    var ctaTitle: String? = nil
    var ctaAction: (() -> Void)? = nil
    var voiceHint: String? = nil
    /// Narrow list columns use the compact scale (smaller icon + caption line).
    var compact: Bool = false
    /// Override for permission/warning states (e.g. RewindTheme.warnAmber).
    var iconColor: Color? = nil

    var body: some View {
        VStack(spacing: RewindSpacing.s) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: compact ? 22 : 28))
                .foregroundStyle(iconColor ?? RewindTheme.textTertiary)
            Text(line)
                .font(compact ? RewindType.caption : RewindType.body)
                .foregroundStyle(RewindTheme.textSecondary)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(RewindType.caption)
                    .foregroundStyle(RewindTheme.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 360)
            }
            if let ctaTitle, let ctaAction {
                Button(ctaTitle, action: ctaAction)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(RewindTheme.accentPrimary)
                    .padding(.top, RewindSpacing.xs)
            }
            if let voiceHint {
                Text("say: \"\(voiceHint)\"")
                    .font(RewindType.caption)
                    .italic()
                    .foregroundStyle(RewindTheme.textTertiary)
                    .padding(.top, RewindSpacing.xs)
            }
            Spacer()
        }
        .padding(.horizontal, RewindSpacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
