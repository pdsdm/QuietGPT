import SwiftUI

struct PageThumbnail: View {
    let library: LocalLibrary
    let file: LibraryFile
    var page = 0
    let width: CGFloat

    @Environment(\.palette) private var palette
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var unreadable = false

    private var pixels: Int { Int((width * displayScale).rounded()) }

    var body: some View {
        Color.white
            .frame(width: width, height: width * PageStore.paper)
            .overlay {
                if let image = image ?? ThumbnailCache.shared.image(id: file.id, page: page, width: pixels) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else if unreadable {
                    Image(systemName: "doc.text")
                        .font(.system(size: width * 0.28, weight: .light))
                        .foregroundStyle(Palette.light.text2)
                }
            }
            .clipShape(.rect(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(palette.line, lineWidth: 1) }
            .accessibilityHidden(true)
            .task(id: "\(file.id)/\(page)/\(pixels)") {
                guard pixels > 0 else { return }
                let made = await PageStore.shared.thumbnail(of: file, original: library.original(file), page: page, width: pixels)
                guard !Task.isCancelled else { return }
                image = made
                unreadable = made == nil
            }
    }
}
