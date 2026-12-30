import PDFKit
import SwiftUI

struct DocumentSearch: Hashable {
    let query: String
    let index: Int
}

extension LibraryFile {
    var title: String {
        name.lowercased().hasSuffix(".pdf") ? String(name.dropLast(4)) : name
    }
}

struct DocumentViewer: View {
    let library: LocalLibrary
    let controller: ChatController?
    var place: DocumentPlace?
    var search: DocumentSearch?
    var onClose: (() -> Void)?

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.hidesTabBar) private var hidesTabBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reader: DocumentReader
    @State private var document: PDFDocument?
    @State private var loaded = false
    @State private var failure: String?
    @State private var page = 0
    @State private var asking = false
    @State private var panelHeight: CGFloat = 0
    @State private var finding = false
    @State private var words = ""
    @State private var found: [FindMatch] = []
    @State private var current = 0
    @State private var startIndex: Int?
    @State private var shared: SharedDocument?
    @FocusState private var focused: Bool
    @FocusState private var findFocused: Bool

    init(library: LocalLibrary, controller: ChatController?, file: LibraryFile, place: DocumentPlace? = nil, search: DocumentSearch? = nil, onClose: (() -> Void)? = nil) {
        self.library = library
        self.controller = controller
        self.place = place
        self.search = search
        self.onClose = onClose
        _reader = State(initialValue: DocumentReader(file: file))
        _finding = State(initialValue: search != nil)
        _words = State(initialValue: search?.query ?? "")
        _startIndex = State(initialValue: search?.index)
    }

    private var file: LibraryFile { reader.file }
    private var pageCount: Int { max(1, document?.pageCount ?? 1) }
    private var obscured: CGFloat { asking ? panelHeight + 10 : findFocused ? 0 : 74 }

    var body: some View {
        VStack(spacing: 0) {
            header
            if finding {
                findBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            pages
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay(alignment: .bottom) { askLayer }
        }
        .background(palette.background.ignoresSafeArea())
        .overlay(alignment: .leading) { backEdge }
        .toolbarVisibility(.hidden, for: .navigationBar)
        .navigationTitle(file.title)
        .alert("Files", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
        .sheet(item: $shared) { item in
            ShareSheet(item: item) { shared = nil }
                .presentationDetents([.medium, .large])
                .onDisappear { item.remove() }
        }
        .task { await load() }
        .task(id: words) { await find() }
        .onAppear { hidesTabBar?.wrappedValue = true }
        .onDisappear {
            hidesTabBar?.wrappedValue = false
            reader.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { reader.stop() }
        }
        .animation(reduceMotion ? nil : Motion.soft, value: asking)
        .animation(reduceMotion ? nil : Motion.soft, value: finding)
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button {
                if let onClose { onClose() } else { dismiss() }
            } label: {
                Image(systemName: onClose == nil ? "chevron.left" : "xmark")
                    .fontWeight(.medium)
            }
            .buttonStyle(CircleIconButtonStyle())
            .accessibilityLabel(onClose == nil ? "Back" : "Close")
            Menu {
                Button(library.profileID == file.id ? "Stop using as my profile" : "Use as my profile", systemImage: "person.text.rectangle") {
                    do { try library.toggleProfile(file) } catch { failure = error.localizedDescription }
                }
            } label: {
                VStack(spacing: 1) {
                    Text(file.title)
                        .font(QuietGPTFont.callout)
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    Text(verbatim: "\(min(page + 1, pageCount)) / \(pageCount)")
                        .contentTransition(.numericText(value: Double(page)))
                        .animation(reduceMotion ? nil : Motion.quick, value: page)
                        .font(QuietGPTFont.mono)
                        .foregroundStyle(palette.text2)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityLabel(Text(file.title))
            .accessibilityValue(Text("Page \(min(page + 1, pageCount))"))
            Button {
                do { shared = try SharedDocument(file, in: library) } catch { failure = error.localizedDescription }
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(CircleIconButtonStyle())
            .accessibilityLabel("Share")
            Button {
                if finding {
                    closeFind()
                } else {
                    finding = true
                    findFocused = true
                }
            } label: {
                Image(systemName: finding ? "xmark" : "magnifyingglass")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(CircleIconButtonStyle())
            .accessibilityLabel(finding ? "Close search" : "Find in this file")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(minHeight: 56)
    }

    private var findBar: some View {
        HStack(spacing: 0) {
            TextField("Find in this file", text: $words, prompt: Text("Find in this file").foregroundStyle(palette.text2))
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
                .tint(palette.text)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($findFocused)
                .onSubmit { step(1) }
                .frame(maxHeight: .infinity)
            if !FileSearch.normalized(words).isEmpty {
                Text("\(found.isEmpty ? 0 : current + 1) of \(found.count)")
                    .font(QuietGPTFont.mono)
                    .foregroundStyle(palette.text2)
                    .fixedSize()
                    .padding(.horizontal, 6)
            }
            Group {
                Button { step(-1) } label: { Image(systemName: "chevron.up") }
                    .accessibilityLabel("Previous match")
                Button { step(1) } label: { Image(systemName: "chevron.down") }
                    .accessibilityLabel("Next match")
            }
            .buttonStyle(CircleIconButtonStyle())
            .disabled(found.isEmpty)
        }
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .frame(height: 52)
        .overlay { Capsule().strokeBorder(findFocused ? palette.text2 : palette.line, lineWidth: 1.5).allowsHitTesting(false) }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var pages: some View {
        if let document {
            PDFPageView(document: document, match: reader.match, marks: reader.marks, reveal: reader.reveals, found: found, current: current, obscured: obscured, background: palette.background, edge: palette.line) { page = $0 }
                .padding(.horizontal, 12)
        } else if loaded {
            TextPageView(text: file.text, match: reader.match, marks: reader.marks, reveal: reader.reveals, found: found, current: current, obscured: obscured)
                .padding(.horizontal, 12)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private var askLayer: some View {
        if asking {
            AskPanel(reader: reader, showsPages: document != nil, focused: $focused, send: send, point: point) {
                focused = false
                reader.close()
                asking = false
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if loaded, !findFocused {
            AskFileButton {
                asking = true
                Task { focused = true }
            }
            .padding(.bottom, 16)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    @ViewBuilder
    private var backEdge: some View {
        if onClose == nil {
            Color.clear
                .frame(width: 16)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 20).onEnded { drag in
                    if drag.translation.width > 70 { dismiss() }
                })
                .accessibilityHidden(true)
        }
    }

    private func send() {
        guard reader.canAsk else { return }
        focused = false
        closeFind()
        reader.ask(library: library, controller: controller, numbersPages: document != nil)
    }

    private func point() {
        focused = false
        closeFind()
        reader.reveal()
    }

    private func closeFind() {
        finding = false
        findFocused = false
        words = ""
        found = []
        current = 0
    }

    private func step(_ offset: Int) {
        guard !found.isEmpty else { return }
        Haptics.tick()
        current = (current + offset + found.count) % found.count
    }

    private func find() async {
        let wanted = FileSearch.normalized(words)
        guard !wanted.isEmpty else {
            found = []
            current = 0
            return
        }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let texts = await PageStore.shared.pages(of: file, original: library.original(file))
        let matches = FileSearch.matches(of: wanted, in: texts)
        guard !Task.isCancelled else { return }
        current = min(max(0, startIndex ?? 0), max(0, matches.count - 1))
        startIndex = nil
        found = matches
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
        if DebugFiles.asks { asking = true }
        if DebugLaunch.sharesPDF { shared = try? SharedDocument(file, in: library) }
        if let question = DebugLaunch.documentQuestion {
            asking = true
            for part in question.components(separatedBy: "||") {
                reader.question = part
                send()
                while reader.isAnswering {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                print("QUIETGPT FILE Q: \(part)\nQUIETGPT FILE A: \(reader.notice ?? reader.answer)\nQUIETGPT FILE PAGES: \(reader.matches.map { $0.page + 1 })")
            }
        }
        if DebugLaunch.focusesComposer {
            try? await Task.sleep(for: .milliseconds(1200))
            if finding { findFocused = true } else { focused = true }
        }
        #endif
    }
}
