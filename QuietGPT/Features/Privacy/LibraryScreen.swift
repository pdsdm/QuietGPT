import SwiftUI

struct LibraryScreen: View {
    let library: LocalLibrary
    var onPick: ((LibraryFile) -> Void)?

    @State private var importing = false
    @State private var working = false
    @State private var failure: String?
    @State private var preview: LibraryFile?

    var body: some View {
        List {
            if library.files.isEmpty {
                ContentUnavailableView("No files yet", systemImage: "doc.on.doc", description: Text("Add a CV, a profile or another document. Use @ to reference it in chat."))
            }
            ForEach(library.files) { file in
                Button {
                    if let onPick { onPick(file) }
                    else { preview = file }
                } label: {
                    HStack(spacing: 11) {
                        IntegrationIcon(symbol: library.profileID == file.id ? "person.text.rectangle" : "doc.text")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.name).font(QuietGPTFont.callout)
                            if library.profileID == file.id {
                                Text("Your profile").font(QuietGPTFont.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: onPick == nil ? "chevron.right" : "at")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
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
