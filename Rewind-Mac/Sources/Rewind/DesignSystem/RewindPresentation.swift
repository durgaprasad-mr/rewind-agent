import SwiftUI
import AppKit

// D2: every popover and sheet Rewind shows goes through here.
//
// Rewind paints its own dark base everywhere, and `RewindTheme.textPrimary` is a fixed
// near-white. A SwiftUI popover or sheet sits on the system's own material, which
// follows NSApp.appearance, so with Rewind set to Light (or Auto on a light Mac) the
// Approvals tray, Optimize Rewind, the chat threads list and every sheet drew
// near-white titles on a near-white material. One door for both, and a scan test
// (`RewindPresentationTests`) keeps every `.popover(` and `.sheet(` behind it.

extension View {
    /// A popover drawn on Rewind's own dark surface in every appearance.
    func rewindPopover<Content: View>(
        isPresented: Binding<Bool>,
        arrowEdge: Edge = .top,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        popover(isPresented: isPresented, arrowEdge: arrowEdge) {
            content().rewindPresentationSurface()
        }
    }

    /// A sheet drawn on Rewind's own dark surface in every appearance.
    func rewindSheet<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        sheet(isPresented: isPresented) {
            content().rewindPresentationSurface()
        }
    }

    /// A sheet drawn on Rewind's own dark surface in every appearance.
    func rewindSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        sheet(item: item) { value in
            content(value).rewindPresentationSurface()
        }
    }

    /// Dark controls and colors inside, Rewind's base painted under the content (a
    /// headless capture drops the system material, so the base is what it reads),
    /// and the presenting window itself (the popover's arrow, the sheet's frame)
    /// in dark aqua. Only the presentation's own window: the main window keeps
    /// whatever ThemeConfig set.
    func rewindPresentationSurface() -> some View {
        self
            .environment(\.colorScheme, .dark)
            .background(RewindTheme.base)
            .background(DarkPresentationWindow())
    }
}

/// Sets the window it lands in to dark aqua: a popover's own window or a sheet's,
/// never the window that presented it.
private struct DarkPresentationWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
