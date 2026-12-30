import SwiftUI

extension View {
    /// Sets `isUncovered` once `isWaiting`, as soon as no sheet or other alert is open over this view.
    ///
    /// For alerts that can come at any time. SwiftUI closes an open sheet to show an alert of the view below it, and
    /// what was being typed there would be gone.
    func whenUncovered(isWaiting: Bool, _ isUncovered: Binding<Bool>) -> some View {
        modifier(WhenUncovered(isWaiting: isWaiting, isUncovered: isUncovered))
    }
}

private struct WhenUncovered: ViewModifier {
    let isWaiting: Bool
    @Binding var isUncovered: Bool

    @State private var probe = Probe()

    func body(content: Content) -> some View {
        content
            .background { ProbeView(probe: probe).accessibilityHidden(true) }
            .task(id: isWaiting) {
                isUncovered = false
                guard isWaiting else { return }
                // UIKit does not tell when a sheet has closed.
                while probe.isCovered {
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                }
                isUncovered = true
            }
    }
}

private final class Probe: UIView {
    var isCovered: Bool {
        guard window != nil else { return true }
        let controller = sequence(first: self as UIResponder, next: \.next).first { $0 is UIViewController }
        return (controller as? UIViewController)?.presentedViewController != nil
    }
}

private struct ProbeView: UIViewRepresentable {
    let probe: Probe

    func makeUIView(context: Context) -> Probe { probe }
    func updateUIView(_ view: Probe, context: Context) {}
}
