import SwiftUI

struct HomeView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Home", systemImage: "house")
                .navigationTitle("Home")
        }
    }
}

#Preview(traits: .sampleData) {
    HomeView()
}
