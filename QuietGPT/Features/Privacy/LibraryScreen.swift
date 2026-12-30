import SwiftUI

struct LibraryScreen: View {
    let library: LocalLibrary
    var onPick: ((LibraryFile) -> Void)?

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(ChatController.self) private var controller: ChatController?
    @AppStorage("filesShowsGrid") private var grid = true
    @State private var importing = false
    @State private var working = false
    @State private var failure: String?
    @State private var preview: OpenedFile?
    @State private var query = ""
    @State private var found: [SearchHit]?
    @State private var pageCounts: [UUID: Int] = [:]
    @State private var spin = 0.0
    @FocusState private var searching: Bool

    private var trimmed: String { FileSearch.normalized(query) }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.background.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                if onPick == nil { header }
            }
            .toolbarVisibility(onPick == nil ? .hidden : .visible, for: .navigationBar)
            .navigationTitle("Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if onPick != nil {
                    ToolbarItem(placement: .primaryAction) {
                        if working {
                            ProgressView()
                        } else {
                            Button("Add files", systemImage: "plus") { importing = true }
                        }
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: LibraryImport.types, allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): importDocuments(urls)
                case .failure(let error): failure = error.localizedDescription
                }
            }
            .navigationDestination(item: $preview) { opened in
                DocumentViewer(library: library, controller: controller, file: opened.file, place: opened.place, search: opened.search)
            }
            .task(id: library.files.map(\.id)) { await countPages() }
            .task(id: SearchKey(query: trimmed, files: library.files.map(\.id))) { await search() }
            #if DEBUG
            .onAppear { openDebugState() }
            #endif
            .alert("Files", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) { failure = nil }
            } message: { Text(failure ?? "") }
    }

    @ViewBuilder
    private var content: some View {
        if library.files.isEmpty {
            empty
        } else if onPick == nil, !trimmed.isEmpty {
            if let found {
                FileResults(library: library, hits: found, open: open)
                    .scrollDismissesKeyboard(.immediately)
                    .shrinksTabBar()
            } else {
                Color.clear
            }
        } else if onPick == nil, grid {
            cards
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        } else {
            rows
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Text("Files")
                    .font(QuietGPTFont.largeTitle)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !library.files.isEmpty {
                    Button {
                        Haptics.tick()
                        query = ""
                        searching = false
                        withAnimation(reduceMotion ? nil : Motion.soft) { grid.toggle() }
                    } label: {
                        Image(systemName: grid ? "line.3.horizontal" : "square.grid.2x2")
                    }
                    .buttonStyle(CircleIconButtonStyle())
                    .accessibilityLabel(grid ? "Show as a list" : "Show as a grid")
                }
                if working {
                    ProgressView()
                        .frame(width: 44, height: 44)
                } else {
                    Button {
                        Haptics.press()
                        if !reduceMotion {
                            withAnimation(Motion.release) { spin += 180 }
                        }
                        importing = true
                    } label: {
                        Image(systemName: "plus")
                            .rotationEffect(.degrees(spin))
                    }
                    .buttonStyle(CircleIconButtonStyle())
                    .overlay { Circle().strokeBorder(palette.line, lineWidth: 1.5).allowsHitTesting(false) }
                    .accessibilityLabel("Add files")
                }
            }
            .frame(minHeight: 48)
            .padding(.leading, 20)
            .padding(.trailing, 14)
            if !library.files.isEmpty { searchField }
        }
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(palette.background)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(palette.text)
                .accessibilityHidden(true)
            TextField("Search inside your files", text: $query, prompt: Text("Search inside your files").foregroundStyle(palette.text2))
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
                .tint(palette.text)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searching)
                .frame(maxHeight: .infinity)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark") }
                    .buttonStyle(CircleIconButtonStyle())
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .frame(height: 52)
        .overlay { Capsule().strokeBorder(searching ? palette.text2 : palette.line, lineWidth: 1.5).allowsHitTesting(false) }
        .padding(.horizontal, 20)
    }

    private var cards: some View {
        GeometryReader { proxy in
            let width = max(1, ((proxy.size.width - 40 - 24) / 3).rounded(.down))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: 12, alignment: .top), count: 3), spacing: 20) {
                    ForEach(library.files) { file in
                        Button { tap(file) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                PageThumbnail(library: library, file: file, width: width)
                                Text(file.name)
                                    .font(BrandFont.font(.footnote, weight: .medium))
                                    .foregroundStyle(palette.text)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                    .padding(.top, 8)
                                if let detail = detail(of: file) {
                                    Text(detail)
                                        .font(QuietGPTFont.mono)
                                        .foregroundStyle(palette.text2)
                                        .padding(.top, 2)
                                }
                            }
                            .frame(width: width, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(PressableStyle(scale: 0.96))
                        .accessibilityElement(children: .combine)
                        .contextMenu { actions(for: file) }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .shrinksTabBar()
        }
    }

    private var rows: some View {
        List {
            ForEach(library.files) { file in
                Button { tap(file) } label: {
                    HStack(spacing: 14) {
                        PageThumbnail(library: library, file: file, width: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.name)
                                .font(QuietGPTFont.body)
                                .foregroundStyle(palette.text)
                                .multilineTextAlignment(.leading)
                            if let detail = detail(of: file) {
                                Text(detail)
                                    .font(QuietGPTFont.mono)
                                    .foregroundStyle(palette.text2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: onPick == nil ? "chevron.right" : "at")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.text)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .listRowInsets(EdgeInsets())
                .listRowBackground(palette.background)
                .listRowSeparatorTint(palette.line)
                .listSectionSeparator(.hidden)
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
                .swipeActions {
                    Button("Delete", role: .destructive) { delete(file) }
                }
                .contextMenu { actions(for: file) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .shrinksTabBar()
    }

    private var empty: some View {
        VStack(spacing: 10) {
            MetalLock(tilts: true)
                .frame(width: 220, height: 220)
            Text("No files yet")
                .font(QuietGPTFont.title)
                .foregroundStyle(palette.text)
            Text("Add a CV, a profile or another document. Use @ to reference it in chat.")
                .font(QuietGPTFont.subheadline)
                .foregroundStyle(palette.text2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 290)
            ShrinkButton("Add files") { importing = true }
                .frame(maxWidth: 220)
                .padding(.top, 14)
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private func actions(for file: LibraryFile) -> some View {
        if onPick == nil {
            Button(library.profileID == file.id ? "Stop using as my profile" : "Use as my profile", systemImage: "person.text.rectangle") {
                update { try library.toggleProfile(file) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(file) }
        }
    }

    private func detail(of file: LibraryFile) -> String? {
        if library.profileID == file.id { return String(localized: "Your profile") }
        guard let count = pageCounts[file.id] else { return nil }
        return count == 1 ? String(localized: "1 page") : String(localized: "\(count) pages")
    }

    private func tap(_ file: LibraryFile) {
        if let onPick {
            onPick(file)
        } else {
            preview = OpenedFile(file: file)
        }
    }

    private func open(_ hit: SearchHit) {
        guard let file = library.files.first(where: { $0.id == hit.fileID }) else { return }
        searching = false
        preview = OpenedFile(file: file, search: hit.count > 0 ? DocumentSearch(query: trimmed, index: hit.ordinal) : nil, place: hit.place)
    }

    private func delete(_ file: LibraryFile) {
        withAnimation(reduceMotion ? nil : Motion.soft) {
            update { try library.remove(file) }
        }
    }

    private func countPages() async {
        for file in library.files where pageCounts[file.id] == nil {
            let count = await PageStore.shared.pageCount(of: file, original: library.original(file))
            guard !Task.isCancelled else { return }
            pageCounts[file.id] = count
        }
    }

    private func search() async {
        let wanted = trimmed
        guard !wanted.isEmpty else {
            found = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        let files = library.files.map { (file: $0, original: library.original($0)) }
        let hits = await PageStore.shared.search(wanted, in: files)
        guard !Task.isCancelled else { return }
        if !hits.isEmpty { found = hits }
        let related = await library.related(to: wanted, besides: hits)
        guard !Task.isCancelled else { return }
        found = hits + related
    }

    private func importDocuments(_ urls: [URL]) {
        working = true
        Task {
            var imported: [LibraryFile] = []
            defer { working = false }
            for url in urls {
                do {
                    let input = try await Task.detached(priority: .userInitiated) { try LibraryImport.read(url) }.value
                    query = ""
                    try withAnimation(reduceMotion ? nil : Motion.release) {
                        imported.append(try library.add(input))
                    }
                } catch {
                    failure = error.localizedDescription
                }
            }
            if imported.count == 1, failure == nil, let file = imported.first { onPick?(file) }
        }
    }

    private func update(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }

    #if DEBUG
    private func openDebugState() {
        guard onPick == nil else { return }
        DebugFiles.seed(library)
        if let layout = DebugFiles.layout { grid = layout != "list" }
        if let words = DebugFiles.search { query = words }
        if let name = DebugLaunch.documentName, let file = library.files.first(where: { $0.name == name }) {
            preview = OpenedFile(file: file, search: DebugFiles.find.map { DocumentSearch(query: $0, index: 1) })
        }
    }
    #endif
}

private struct OpenedFile: Identifiable, Hashable {
    let file: LibraryFile
    var search: DocumentSearch?
    var place: DocumentPlace?

    var id: UUID { file.id }
}

private struct SearchKey: Equatable {
    let query: String
    let files: [UUID]
}
