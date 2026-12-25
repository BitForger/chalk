#if DEBUG
import ChalkCore
import SwiftUI

/// Every figure at its start, middle and end, to check them by eye. Opened with `-figure-gallery`.
struct FigureGalleryView: View {
    var body: some View {
        List(FigureLibrary.exerciseIDs, id: \.self) { id in
            if let figure = FigureLibrary.figure(for: id) {
                VStack(alignment: .leading) {
                    Text(verbatim: ExerciseCatalog.bundled[id]?.name ?? id).font(.headline)
                    HStack {
                        ForEach([0, 0.5, 1], id: \.self) { progress in
                            FigureCanvas(figure: figure, progress: progress).frame(height: 150)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

#Preview {
    FigureGalleryView()
}
#endif
