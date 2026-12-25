import SwiftUI

struct AboutView: View {
    @ScaledMetric(relativeTo: .title) private var wordmarkHeight = 28

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    ChalkMark()
                        .padding(8)
                        .frame(width: 96, height: 96)
                        .background(Brand.cobalt, in: .rect(cornerRadius: 22))
                        .accessibilityHidden(true)
                    Image(.wordmark)
                        .resizable()
                        .scaledToFit()
                        .frame(height: wordmarkHeight)
                        .accessibilityLabel("Chalk")
                    Text("Version \(AppVersion.current.version) (\(AppVersion.current.build))")
                        .foregroundStyle(.secondary)
                    Text("Your workouts are stored on this device.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            .listRowBackground(Color.clear)

            Section {
                WebLink("Source Code", systemImage: "chevron.left.forwardslash.chevron.right",
                        url: "https://github.com/BitForger/chalk")
                WebLink("Report a Problem", systemImage: "exclamationmark.bubble",
                        url: "https://github.com/BitForger/chalk/issues")
            } footer: {
                Text("Problems are reported as issues on GitHub, where anyone can read them.")
            }

            Section {
                WebLink("free-exercise-db", systemImage: "list.bullet",
                        url: "https://github.com/yuhonas/free-exercise-db")
            } header: {
                Text("Exercise Data")
            } footer: {
                Text("Exercise names and instructions come from free-exercise-db (The Unlicense), based on exercises.json by wrkout.")
            }

            Section {
                WebLink("Plan File Guide", systemImage: "doc.text",
                        url: "https://github.com/BitForger/openset-yaml")
                NavigationLink {
                    LicenseView()
                } label: {
                    Label("Licenses", systemImage: "text.page")
                }
            } header: {
                Text("Plan Files")
            } footer: {
                Text("Shared plans are text files that follow OpenSet, an open format for workouts, written as YAML. Chalk reads and writes them with Yams.")
            }

            Section {
                WebLink("Iron", systemImage: "dumbbell", url: "https://github.com/karimknaebel/Iron")
            } header: {
                Text("Inspiration")
            } footer: {
                Text("Chalk is inspired by Iron, a workout tracker by Karim Abou Zeid.")
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A row that opens a page in the browser.
private struct WebLink: View {
    private let title: LocalizedStringKey
    private let systemImage: String
    private let url: String

    init(_ title: LocalizedStringKey, systemImage: String, url: String) {
        self.title = title
        self.systemImage = systemImage
        self.url = url
    }

    var body: some View {
        if let url = URL(string: url) {
            Link(destination: url) {
                LabeledContent {
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.bold())
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                } label: {
                    Label(title, systemImage: systemImage)
                }
            }
        }
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { AboutView() }
}
