import SwiftUI

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Settings", systemImage: "gearshape")
                .navigationTitle("Settings")
        }
    }
}

#Preview(traits: .sampleData) {
    SettingsView()
}
