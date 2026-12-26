import XCTest

extension XCUIApplication {
    enum ScrollDirection { case down, up }

    /// Scrolls until the element can be tapped and is clear of the bars at the bottom.
    /// Rows far off screen do not exist yet, so `direction` says where to look for them.
    @MainActor
    func reveal(_ element: XCUIElement, looking direction: ScrollDirection = .down, atMost scrolls: Int = 60) {
        if !element.exists { _ = element.waitForExistence(timeout: 3) }
        let height = frame.height
        // An exercise with a long history takes over 30 at the largest text size.
        for _ in 0..<scrolls {
            guard element.exists else {
                scroll(direction)
                continue
            }
            let before = element.frame
            if element.isHittable && before.maxY < height * 0.75 && !isUnderNavigationBar(element) { return }
            // Nothing covers this part of the screen, but iOS 18 calls a menu in plain sight not hittable.
            // It is as tall as one scroll, so the element cannot jump over it.
            if (height * 0.25...height * 0.5).contains(before.midY) { return }
            scroll(before.midY < height * 0.25 ? .up : .down)
            // The end of the list: it will not get any clearer than this.
            if element.exists && element.frame == before { return }
        }
    }

    /// Such a row counts as hittable, but the bar can take the tap. The bar's own buttons are not under it.
    @MainActor
    private func isUnderNavigationBar(_ element: XCUIElement) -> Bool {
        let bar = navigationBars.firstMatch
        guard bar.exists, bar.frame.intersects(element.frame) else { return false }
        let same = NSPredicate(format: "label == %@", element.label)
        return !bar.descendants(matching: .any).matching(same).firstMatch.exists
    }

    /// Scrolls without the momentum of a swipe, which can carry past a row, and a tap on a moving list only stops it.
    /// Stays in the upper half: at the largest text size on an iPhone SE the rest bar fills the lower one.
    /// Stays near the left edge: a slow drag on a chart picks a day, and one on the right moves the scroll bar.
    /// On iPad that is the edge of the last column or of the sheet, which is where its navigation bar starts.
    @MainActor
    private func scroll(_ direction: ScrollDirection) {
        var x = 0.06
        if frame.width > 500, let bar = navigationBars.allElementsBoundByIndex.last(where: \.isHittable) {
            x = (bar.frame.minX + 23) / frame.width
        }
        let (start, end) = direction == .down ? (0.45, 0.2) : (0.2, 0.45)
        coordinate(withNormalizedOffset: CGVector(dx: x, dy: start)).press(
            forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: x, dy: end)),
            withVelocity: .slow, thenHoldForDuration: 0.1)
    }
}
