import PDFKit
import SwiftUI

struct DocumentViewer: View {
    let library: LocalLibrary
    let controller: ChatController?
    var place: DocumentPlace?
    var onClose: (() -> Void)?

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.hidesTabBar) private var hidesTabBar
    @State private var reader: DocumentReader
    @State private var document: PDFDocument?
    @State private var loaded = false
    @State private var failure: String?
    @State private var answerHeight: CGFloat = 0
    @FocusState private var focused: Bool

    init(library: LocalLibrary, controller: ChatController?, file: LibraryFile, place: DocumentPlace? = nil, onClose: (() -> Void)? = nil) {
        self.library = library
        self.controller = controller
        self.place = place
        self.onClose = onClose
        _reader = State(initialValue: DocumentReader(file: file))
    }

    private var file: LibraryFile { reader.file }

    var body: some View {
        Group {
            if let document {
                PDFPageView(document: document, match: reader.match, background: palette.surface)
            } else if loaded {
                TextPageView(text: file.text, match: reader.match)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(file.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", action: onClose)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button(library.profileID == file.id ? "Remove profile" : "Use as my profile", systemImage: library.profileID == file.id ? "person.crop.circle.fill" : "person.crop.circle") {
                    do { try library.toggleProfile(file) } catch { failure = error.localizedDescription }
                }
            }
        }
        .alert("Files", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
        .task { await load() }
        .onAppear { hidesTabBar?.wrappedValue = true }
        .onDisappear {
            hidesTabBar?.wrappedValue = false
            reader.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { reader.stop() }
        }
        .animation(Motion.soft, value: reader.isOpen)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if reader.isOpen {
                card
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            field
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.background)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                if document != nil, let match = reader.match {
                    Text("Page \(match.page + 1)")
                        .font(QuietGPTFont.headline)
                        .foregroundStyle(palette.text)
                        .accessibilityAddTraits(.isHeader)
                } else if reader.match == nil, let notice = reader.notice {
                    noticeText(notice)
                }
                Spacer(minLength: 8)
                if reader.matches.count > 1 {
                    Button { reader.step(-1) } label: { Image(systemName: "chevron.up") }
                        .accessibilityLabel("Previous match")
                    Text("\(reader.current + 1)/\(reader.matches.count)")
                        .font(QuietGPTFont.monoSmall)
                        .foregroundStyle(palette.text2)
                    Button { reader.step(1) } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Next match")
                }
                Button { reader.close() } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Close answer")
            }
            .buttonStyle(CircleIconButtonStyle())
            if let notice = reader.notice {
                if reader.match != nil {
                    noticeText(notice)
                        .padding(.bottom, 10)
                }
            } else if !reader.answer.isEmpty {
                ScrollView {
                    MarkdownView(text: reader.answer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, 10)
                        .padding(.bottom, 10)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { answerHeight = $0 }
                }
                .frame(height: min(answerHeight, focused ? 88 : 200))
                .defaultScrollAnchor(.top)
            } else if reader.isAnswering {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 12)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(palette.surface, in: .rect(cornerRadius: Radius.large, style: .continuous))
    }

    private func noticeText(_ notice: String) -> some View {
        Text(notice)
            .font(QuietGPTFont.callout)
            .foregroundStyle(palette.text2)
            .padding(.trailing, 10)
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField("Ask this document", text: $reader.question, axis: .vertical)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
                .tint(palette.text)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.send)
                .onChange(of: reader.question) { _, question in
                    guard question.contains("\n") else { return }
                    reader.question = question.replacingOccurrences(of: "\n", with: "")
                    send()
                }
                .padding(.vertical, 12)
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .frame(minHeight: 52)
            Button {
                if reader.isAnswering { reader.stop() } else { send() }
            } label: {
                Image(systemName: reader.isAnswering ? "stop.fill" : "arrow.up")
                    .font(.system(size: 18, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(reader.isAnswering || reader.canAsk ? palette.background : palette.text2)
                    .frame(width: 44, height: 44)
                    .background(reader.isAnswering || reader.canAsk ? palette.text : palette.line, in: .circle)
            }
            .buttonStyle(PressableStyle(scale: 0.86))
            .disabled(!reader.canAsk && !reader.isAnswering)
            .accessibilityLabel(reader.isAnswering ? "Stop" : "Send")
            .padding(4)
        }
        .background(palette.surface, in: .rect(cornerRadius: Radius.large, style: .continuous))
    }

    private func send() {
        guard reader.canAsk else { return }
        focused = false
        reader.ask(library: library, controller: controller, numbersPages: document != nil)
    }

    private func load() async {
        guard !loaded else { return }
        let url = library.original(file)
        if let data = try? Data(contentsOf: url, options: .mappedIfSafe), DocumentReading.isPDF(data) {
            document = PDFDocument(data: data)
        }
        loaded = true
        if let place { reader.show(place) }
        _ = await PassageLibrary.shared.index(id: file.id, original: url, text: file.text)
        #if DEBUG
        if let question = DebugLaunch.documentQuestion {
            reader.question = question
            send()
        }
        if DebugLaunch.focusesComposer {
            try? await Task.sleep(for: .milliseconds(1200))
            focused = true
        }
        #endif
    }
}

private struct TextPageView: View {
    let text: String
    let match: Passage?

    @Environment(\.palette) private var palette

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if let range = match.flatMap({ Range($0.range, in: text) }) {
                        plain(text[..<range.lowerBound])
                        plain(text[range])
                            .padding(8)
                            .overlay { RoundedRectangle(cornerRadius: Radius.small, style: .continuous).strokeBorder(palette.text, lineWidth: 1.5) }
                            .id("match")
                        plain(text[range.upperBound...])
                    } else {
                        plain(text[...])
                    }
                }
                .textSelection(.enabled)
                .padding(20)
            }
            .onChange(of: match, initial: true) {
                Task { withAnimation(Motion.soft) { proxy.scrollTo("match", anchor: .center) } }
            }
        }
    }

    private func plain(_ part: Substring) -> some View {
        Text(part.trimmingCharacters(in: .newlines))
            .foregroundStyle(palette.text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
