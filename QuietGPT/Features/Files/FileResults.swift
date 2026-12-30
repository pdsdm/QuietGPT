import SwiftUI

struct FileResults: View {
    let library: LocalLibrary
    let hits: [SearchHit]
    let open: (SearchHit) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if hits.isEmpty {
                    Text("Nothing found in your files.")
                        .font(QuietGPTFont.body)
                        .foregroundStyle(palette.text2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .padding(.horizontal, 20)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
                ForEach(hits) { hit in
                    row(hit)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: hits.map(\.id))
        }
    }

    @ViewBuilder
    private func row(_ hit: SearchHit) -> some View {
        if let file = library.files.first(where: { $0.id == hit.fileID }) {
            Button { open(hit) } label: {
                HStack(alignment: .top, spacing: 14) {
                    PageThumbnail(library: library, file: file, page: hit.page, width: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(file.title)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Text(place(hit))
                                .layoutPriority(1)
                        }
                        .font(QuietGPTFont.mono)
                        .foregroundStyle(palette.text2)
                        Text(marked(hit.snippet))
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .contentShape(.rect)
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .accessibilityElement(children: .combine)
        }
    }

    private func place(_ hit: SearchHit) -> String {
        let page = hit.page + 1
        return hit.count > 1 ? String(localized: "\(hit.count) on p. \(page)") : String(localized: "p. \(page)")
    }

    private func marked(_ snippet: Snippet) -> AttributedString {
        var text = AttributedString(snippet.text)
        text.font = QuietGPTFont.subheadline
        text.foregroundColor = palette.text2
        for match in snippet.matches {
            guard let range = Range(match, in: text) else { continue }
            text[range].font = BrandFont.font(.subheadline, weight: .medium)
            text[range].foregroundColor = palette.text
        }
        return text
    }
}
