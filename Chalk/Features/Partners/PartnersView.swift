import ChalkCore
import SwiftUI

/// Everyone the user follows, to choose one. For History, which shows the workouts.
struct PartnersView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        List(app.following.partners, selection: $router.chosenPartner) { partner in
            NavigationLink(value: partner.id) { PartnerRow(partner: partner) }
        }
        .listStyle(.plain)
        .overlay {
            if app.following.partners.isEmpty {
                ContentUnavailableView(
                    "No Training Partners", systemImage: "person.2",
                    description: Text("Partners who share their workouts with you appear here."))
            }
        }
        .refreshable { await app.following.refresh(force: true) }
        .task { await app.following.refresh() }
        .navigationTitle("Training Partners")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The name of a partner and when they last trained.
struct PartnerRow: View {
    let partner: FollowedPartner

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(partner.displayName)
            Group {
                if let last = partner.workouts.first {
                    Text("Last workout: \(last.startedAt.recentDay)")
                } else {
                    Text("No workouts yet")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }
}
