import SwiftUI

struct HistoryView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("History", systemImage: "calendar")
                .navigationTitle("History")
        }
    }
}

#Preview(traits: .sampleData) {
    HistoryView()
}
