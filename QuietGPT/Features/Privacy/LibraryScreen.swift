import SwiftUI

struct LibraryScreen: View {
    let library: LocalLibrary
    var onPick: ((LibraryFile) -> Void)?

    @Environment(\.palette) private var palette
    @State private var importing = false
    @State private var working = false
    @State private var failure: String?
    @State private var preview: LibraryFile?

    var body: some View {
        List {
            ForEach(library.files) { file in
                Button {
                    if let onPick { onPick(file) }
                    else { preview = file }
                } label: {
                    HStack(spacing: 11) {
                        IntegrationIcon(symbol: library.profileID == file.id ? "person.text.rectangle" : "doc.text")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.name).font(QuietGPTFont.body).foregroundStyle(palette.text)
                            if library.profileID == file.id {
                                Text("Your profile").font(QuietGPTFont.footnote).foregroundStyle(palette.text2)
                            }
                        }
                        Spacer()
                        Image(systemName: onPick == nil ? "chevron.right" : "at")
                            .foregroundStyle(palette.text2)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(palette.line)
                .swipeActions {
                    Button("Delete", role: .destructive) { update { try library.remove(file) } }
                }
                .contextMenu {
                    if onPick == nil {
                        Button(library.profileID == file.id ? "Stop using as my profile" : "Use as my profile") {
                            update { try library.toggleProfile(file) }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .overlay {
            if library.files.isEmpty { empty }
        }
        .shrinksTabBar()
        .safeAreaInset(edge: .top, spacing: 0) {
            if onPick == nil { header }
        }
        .toolbarVisibility(onPick == nil ? .hidden : .visible, for: .navigationBar)
        .navigationTitle("Files")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if working {
                    ProgressView()
                } else {
                    Button("Add files", systemImage: "plus") { importing = true }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: LibraryImport.types, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): importDocuments(urls)
            case .failure(let error): failure = error.localizedDescription
            }
        }
        .navigationDestination(item: $preview) { file in
            ScrollView {
                Text(file.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .navigationTitle(file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(library.profileID == file.id ? "Remove profile" : "Use as my profile", systemImage: "person.crop.circle") {
                        update { try library.toggleProfile(file) }
                    }
                }
            }
        }
        .alert("Files", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Files")
                .font(QuietGPTFont.largeTitle)
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if working {
                ProgressView()
                    .frame(width: 44, height: 44)
            } else if !library.files.isEmpty {
                Button { importing = true } label: { Image(systemName: "plus") }
                    .buttonStyle(CircleIconButtonStyle(filled: true))
                    .accessibilityLabel("Add files")
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .background(palette.background)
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

    private func importDocuments(_ urls: [URL]) {
        working = true
        Task {
            var imported: [LibraryFile] = []
            defer { working = false }
            for url in urls {
                do {
                    let input = try await Task.detached(priority: .userInitiated) { try LibraryImport.read(url) }.value
                    imported.append(try library.add(input))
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
}
