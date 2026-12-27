import SwiftUI

/// A row that opens a page in the browser.
struct WebLink<Title: View>: View {
    private let url: String
    private let title: Title

    init(url: String, @ViewBuilder title: () -> Title) {
        self.url = url
        self.title = title()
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
                    title
                }
            }
        }
    }
}

extension WebLink where Title == Label<Text, Image> {
    init(_ title: LocalizedStringKey, systemImage: String, url: String) {
        self.init(url: url) { Label(title, systemImage: systemImage) }
    }
}
