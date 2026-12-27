import SwiftUI

extension View {
    /// For a page that shows its name large at the top. The navigation bar repeats it only once that has scrolled away.
    func navigationTitleWhenScrolled(_ title: String, past distance: Double) -> some View {
        modifier(NavigationTitleWhenScrolled(title: title, distance: distance))
    }
}

private struct NavigationTitleWhenScrolled: ViewModifier {
    let title: String
    let distance: Double

    @State private var isScrolled = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentOffset.y + $0.contentInsets.top > distance
            } action: { _, new in
                isScrolled = new
            }
            // Still names the page for the back button's menu.
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                        .opacity(isScrolled ? 1 : 0)
                        .animation(Motion.fade, value: isScrolled)
                        // The page's own title is the one to read.
                        .accessibilityHidden(true)
                }
            }
    }
}
