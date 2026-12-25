import ChalkCore
import SwiftUI

/// Makes a workout from a plan lighter or shorter, and may ask about that once when it starts.
/// Never in the way: logging goes on whether it is used or not, and ticking a set does not change its height.
struct AdjustTodaySection: View {
    let adjust: AdjustToday
    let isCycleOn: Bool

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let isAsking = adjust.prompt.isAsking && isCycleOn
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    // An ignored question leaves its room behind, so the sets below stay under the finger.
                    if adjust.prompt.estimate != .unknown {
                        question.hidden().accessibilityHidden(true)
                    }
                    // Not in the picture the app switcher takes.
                    if isAsking && scenePhase == .active {
                        question
                    } else {
                        Text(title).font(.subheadline.bold())
                    }
                }
                if adjust.editor.adjustment != nil {
                    VStack(alignment: .leading) {
                        changes
                        if adjust.isLighter { Text("This won’t count against your progress.") }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack { buttons(isAsking: isAsking) }.fixedSize()
                    VStack(alignment: .leading) { buttons(isAsking: isAsking) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var question: some View {
        switch adjust.prompt.estimate {
        case .onPeriod: questionText("Looks like you’re on your period. Want to go lighter today?")
        case .periodDueSoon: questionText("Your period may be due soon. How are you feeling?")
        case .unknown: EmptyView()
        }
    }

    private func questionText(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        let parts = [
            adjust.isLighter ? String(localized: "Lighter today") : nil,
            adjust.minutes.map { String(localized: "\($0) minutes") },
        ].compactMap(\.self)
        return parts.isEmpty ? String(localized: "Adjust Today") : parts.joined(separator: " · ")
    }

    private var changes: Text {
        guard let count = adjust.editor.setsTakenOut else { return Text("You can undo this.") }
        return count > 0
            ? Text("^[\(count) set](inflect: true) taken out. You can undo this.")
            : Text("No sets taken out. You can undo this.")
    }

    @ViewBuilder private func buttons(isAsking: Bool) -> some View {
        Button {
            adjust.setLighter(!adjust.isLighter)
        } label: {
            label("Go Lighter", systemImage: adjust.isLighter ? "checkmark" : nil)
        }
        .accessibilityAddTraits(adjust.isLighter ? .isSelected : [])
        .buttonStyle(.borderless)
        if isAsking {
            Button {
                adjust.prompt.answer(.asPlanned)
            } label: {
                label("As Planned")
            }
            .buttonStyle(.borderless)
        } else {
            Menu {
                adjust.timePicker
            } label: {
                label("Less Time", systemImage: adjust.minutes == nil ? "clock" : "checkmark")
            }
            .buttonStyle(.borderless)
            if adjust.editor.adjustment != nil {
                Button(action: adjust.undo) { label("Undo", isPlain: true) }
                    .buttonStyle(.borderless)
            }
        }
    }

    /// Draws its own background: in a list on iOS 27 a bordered menu has none, next to buttons that do.
    private func label(_ title: LocalizedStringKey, systemImage: String? = nil, isPlain: Bool = false) -> some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
            Text(title)
        }
        .font(.subheadline)
        .frame(minWidth: 44, minHeight: 44)
        .padding(.horizontal, isPlain ? 4 : 14)
        .background(.fill.tertiary.opacity(isPlain ? 0 : 1), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
