import SwiftUI

/// The same choices in the menu of the set on screen, within reach once the card has made room for the picture.
struct AdjustTodayMenu: View {
    let adjust: AdjustToday

    var body: some View {
        Menu("Adjust Today", systemImage: "slider.horizontal.3") {
            Toggle("Go Lighter", isOn: Binding(get: { adjust.isLighter }, set: adjust.setLighter))
            adjust.timePicker
            if adjust.editor.adjustment != nil {
                Button("Undo Adjustments", systemImage: "arrow.uturn.backward", action: adjust.undo)
            }
        }
    }
}
