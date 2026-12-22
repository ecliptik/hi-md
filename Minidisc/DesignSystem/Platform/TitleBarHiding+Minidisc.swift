#if os(iOS)
import SwiftUI

extension View {
    /// Slides the title bar away as this page scrolls down, as the tab bar and mini player shrink,
    /// and brings it back on scrolling up. Put it on the page itself: around a `NavigationStack` it
    /// does nothing. Pass `false` while the bar holds buttons the page can't do without.
    @ViewBuilder
    func hidesTitleBarOnScroll(_ hides: Bool = true) -> some View {
        let page = toolbarMinimizationBehavior(hides ? .onScrollDown : .never, for: .navigationBar)
        if #available(iOS 27.1, *) {
            // Where height is short, keep the tab bar and mini player over the page's own buttons.
            page.toolbarVerticalCompressionBehavior(.prefersTabBar)
        } else {
            page
        }
    }
}
#endif
