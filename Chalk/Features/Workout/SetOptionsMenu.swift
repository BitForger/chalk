import ChalkCore
import SwiftUI

/// The set's number or type letter. Opens type, effort, plates and delete.
struct SetOptionsMenu: View {
    let set: WorkoutSet
    let position: Int
    let number: Int
    let usesPlates: Bool
    let editor: WorkoutEditor
    let onShowPlates: () -> Void
    let onDelete: () -> Void

    private static let efforts = Array(stride(from: 10.0, through: 1, by: -0.5))

    var body: some View {
        let kind = Binding(get: { set.kind }, set: { editor.setKind($0, of: set) })
        let rpe = Binding(get: { set.rpe }, set: { editor.setRPE($0, of: set) })
        Menu {
            Picker("Set Type", selection: kind) {
                ForEach(SetKind.allCases) { Text(Self.name(of: $0)).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("RPE", systemImage: "gauge.with.needle", selection: rpe) {
                Text("None").tag(Double?.none)
                ForEach(Self.efforts, id: \.self) { Text($0.formatted()).tag(Double?.some($0)) }
            }
            .pickerStyle(.menu)
            if usesPlates {
                Button("Plate Calculator", systemImage: "circle.circle", action: onShowPlates)
            }
            Button("Delete Set", systemImage: "trash", role: .destructive, action: onDelete)
        } label: {
            Text(badge)
                .font(.body.bold())
                .foregroundStyle(color)
                .frame(minWidth: SetRowMetrics.badge, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Set \(position), \(Self.name(of: set.kind))")
        .accessibilityHint("Opens set options")
    }

    private var badge: String {
        switch set.kind {
        case .working: number.formatted()
        case .warmUp: String(localized: "W", comment: "One letter for a warm-up set")
        case .drop: String(localized: "D", comment: "One letter for a drop set")
        case .failure: String(localized: "F", comment: "One letter for a set to failure")
        }
    }

    private var color: Color {
        switch set.kind {
        case .working: .primary
        case .warmUp: .orange
        case .drop: .purple
        case .failure: .red
        }
    }

    private static func name(of kind: SetKind) -> String {
        switch kind {
        case .working: String(localized: "Working Set")
        case .warmUp: String(localized: "Warm-Up")
        case .drop: String(localized: "Drop Set")
        case .failure: String(localized: "To Failure")
        }
    }
}
