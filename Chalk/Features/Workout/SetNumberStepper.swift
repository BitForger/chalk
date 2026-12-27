import ChalkCore
import SwiftUI
import UIKit

/// The numbers of the set on screen, large enough to change with a tired hand.
struct SetNumbers: View {
    let set: WorkoutSet
    let position: Int
    let style: TrackingStyle
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Side by side, the numbers of larger sizes would not fit between their buttons.
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            ForEach(SetEntryValue.shown(for: style), id: \.self) { value in
                SetNumberStepper(
                    value: value, set: set,
                    name: editor.format.accessibilityName(for: value, style: style),
                    unit: editor.format.unit(for: value, style: style), position: position, editor: editor, focus: focus)
            }
        }
    }
}

/// One number of a set between its minus and plus buttons. A tap on the number opens the keyboard.
private struct SetNumberStepper: View {
    let value: SetEntryValue
    let set: WorkoutSet
    /// `Weight in lb`, for VoiceOver.
    let name: String
    /// `lb`
    let unit: String
    let position: Int
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Between the two buttons.
    @State private var width: Double?

    var body: some View {
        HStack(spacing: 0) {
            stepButton("minus", String(localized: "Decrease, \(name)"), up: false)
            VStack(spacing: 0) {
                field
                Text(unit)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .contentShape(.rect)
            .onTapGesture { focus.wrappedValue = .set(set.id, value) }
            stepButton("plus", String(localized: "Increase, \(name)"), up: true)
        }
        .padding(.vertical, 6)
        .background(.fill.tertiary, in: .rect(cornerRadius: 18))
        .overlay {
            if editor.focused == .set(set.id, value) {
                RoundedRectangle(cornerRadius: 18).strokeBorder(.tint, lineWidth: 2)
            }
        }
    }

    private func stepButton(_ symbol: String, _ label: String, up: Bool) -> some View {
        Button { editor.step(value, of: set, up: up) } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 44)
                .frame(minHeight: 52, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .buttonRepeatBehavior(.enabled)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel(label)
    }

    private var field: some View {
        let field = WorkoutEntryField.set(set.id, value)
        let format = editor.format
        let text = editor.text(for: field, stored: format.text(editor.number(value, of: set), for: value))
        let suggested = format.text(editor.suggestion(for: value, in: set), for: value)
        let isFocused = editor.focused == field
        // The setter also runs while focus is leaving, when the text already belongs to another field.
        let binding = Binding(get: { text }, set: { if focus.wrappedValue == field { editor.type($0, in: field) } })
        let label = String(localized: "Set \(position), \(name)")
        // A suggestion looks like a number that was typed, because it is what gets logged.
        let prompt = Text(verbatim: suggested.isEmpty ? "–" : suggested)
            // Not the hierarchical styles, which are shades of the prompt's own grey.
            .foregroundStyle(Color(isFocused || suggested.isEmpty ? .placeholderText : .label))
        return TextField(label, text: binding, prompt: prompt)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .multilineTextAlignment(.center)
            // Longer numbers get smaller. Not `minimumScaleFactor`: on iOS 27 it can send the layout of a text
            // field into an endless loop.
            .font(.system(NumberSize.largest(
                for: text.isEmpty ? suggested : text, in: width, typeSize: min(typeSize, Self.largestTypeSize))).bold())
            .monospacedDigit()
            .dynamicTypeSize(...Self.largestTypeSize)
            .focused(focus, equals: field)
            .onChange(of: text) { editor.tidyDraft() }
            .accessibilityLabel(label)
            .accessibilityHint(suggested.isEmpty ? "" : String(localized: "Suggested: \(suggested)"))
    }

    private static let largestTypeSize = DynamicTypeSize.accessibility3

    /// On iPad the number pads open in a popover that swallows the next tap, such as ticking the set.
    private var keyboard: UIKeyboardType {
        if UIDevice.current.userInterfaceIdiom == .pad { return .numbersAndPunctuation }
        return value == .weight || value == .distance ? .decimalPad : .numberPad
    }
}

/// Finds the text style in which a whole number fits. A number that is cut off could be read as another weight.
enum NumberSize {
    private static let styles: [(style: Font.TextStyle, uiStyle: UIFont.TextStyle)] = [
        (.title, .title1), (.title2, .title2), (.title3, .title3), (.callout, .callout), (.footnote, .footnote),
        (.caption2, .caption2),
    ]

    /// `width` is `nil` until the first layout.
    static func largest(for text: String, in width: Double?, typeSize: DynamicTypeSize) -> Font.TextStyle {
        guard let width else { return .title }
        // Leaves room for the cursor.
        return styles.first { self.width(of: text, in: $0.uiStyle, typeSize: typeSize) + 6 <= width }?.style ?? .caption2
    }

    static func width(of text: String, in style: UIFont.TextStyle, typeSize: DynamicTypeSize) -> Double {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
        return (text as NSString).size(withAttributes: [.font: font]).width
    }
}
