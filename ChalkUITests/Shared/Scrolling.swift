import XCTest

extension XCUIApplication {
    enum ScrollDirection { case down, up }

    /// Scrolls until the element can be tapped and is clear of the bars at the bottom.
    /// Rows far off screen do not exist yet, so `direction` says where to look for them.
    @MainActor
    func reveal(_ element: XCUIElement, looking direction: ScrollDirection = .down) {
        _ = element.waitForExistence(timeout: 3)
        let height = frame.height
        // An exercise with a long history takes over 30 at the largest text size.
        for _ in 0..<60 {
            guard element.exists else {
                scroll(direction)
                continue
            }
            let before = element.frame
            let isHittable = element.isHittable
            if isHittable && before.maxY < height * 0.75 { return }
            scroll(before.midY < height * 0.25 ? .up : .down)
            // The end of the list: it will not get any clearer than this.
            if isHittable && element.exists && element.frame == before { return }
        }
    }

    /// Scrolls without the momentum of a swipe, which can carry past a row on a small screen.
    /// Stays in the upper half: at the largest text size on an iPhone SE the rest bar fills the lower one.
    /// Stays near the left edge: a slow drag on a chart picks a day, and one on the right moves the scroll bar.
    @MainActor
    private func scroll(_ direction: ScrollDirection) {
        let (start, end) = direction == .down ? (0.45, 0.2) : (0.2, 0.45)
        coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: start)).press(
            forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: end)),
            withVelocity: .slow, thenHoldForDuration: 0.1)
    }
}
