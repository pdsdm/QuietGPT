import SwiftUI

struct ChatToolsMenu: View {
    let installed: InstalledIntegrations
    let library: LocalLibrary
    let hasTools: Bool
    let chooseSearch: () -> Void
    let chooseIntegration: (Integration) -> Void
    let chooseFile: (LibraryFile) -> Void
    let chooseLibrary: () -> Void

    @State private var showingTerminal = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 2) {
                    NavigationLink {
                        LibraryScreen(library: library, onPick: chooseFile)
                    } label: {
                        row("Add files", detail: "Attach a document from your iPhone", symbol: "paperclip", disclosure: true)
                    }.buttonStyle(.plain)

                    NavigationLink {
                        WorkflowsScreen()
                    } label: {
                        row("Workflows", detail: "Your own requests at a set time", symbol: "clock.badge", disclosure: true)
                    }.buttonStyle(.plain)

                    Button { showingTerminal = true } label: {
                        row("Terminal", detail: "Run commands in a private workspace", symbol: "terminal", disclosure: true)
                    }.buttonStyle(.plain)

                    if hasTools {
                        Button(action: chooseSearch) {
                            row("Search the web", detail: "Find current information and sources", symbol: "globe")
                        }.buttonStyle(.plain)

                        Button(action: chooseLibrary) {
                            row("Use my files", detail: "Let the agent find and read local documents", symbol: "text.magnifyingglass")
                        }.buttonStyle(.plain)
                        .disabled(library.files.isEmpty)
                        .opacity(library.files.isEmpty ? 0.55 : 1)

                        NavigationLink {
                            integrations
                        } label: {
                            row("MCPs & CLIs", detail: "Choose an installed integration", symbol: "powerplug", disclosure: true)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(palette.background)
            .navigationTitle("Chat tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .fullScreenCover(isPresented: $showingTerminal) { ShellScreen() }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var integrations: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach([Integration.terminal] + installed.items) { item in
                    Button { chooseIntegration(item) } label: {
                        row(LocalizedStringKey(item.name), detail: LocalizedStringKey(item.detail), symbol: item.symbol, icon: item.icon)
                    }
                    .buttonStyle(.plain)
                }
                NavigationLink {
                    IntegrationScreen(installed: installed)
                } label: {
                    row("Discover integrations", detail: "Find and install MCPs and CLIs", symbol: "plus", disclosure: true)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .background(palette.background)
        .navigationTitle("MCPs & CLIs")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String, icon: URL? = nil, disclosure: Bool = false) -> some View {
        HStack(spacing: 12) {
            IntegrationIcon(symbol: symbol, url: icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(QuietGPTFont.headline).foregroundStyle(palette.text)
                Text(detail).font(QuietGPTFont.footnote).foregroundStyle(palette.text2)
            }
            Spacer(minLength: 4)
            if disclosure {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(palette.text2)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .contentShape(.rect)
    }
}

enum LibraryMentionDraft {
    static func range(in text: String) -> Range<String.Index>? {
        guard let start = text.lastIndex(of: "@"),
              start == text.startIndex || text[text.index(before: start)].isWhitespace
        else { return nil }
        let query = text[text.index(after: start)...]
        guard query.count <= 90, !query.contains("\n"), !query.dropFirst().contains("\"") else { return nil }
        return start..<text.endIndex
    }

    static func matches(in text: String, files: [LibraryFile]) -> [LibraryFile] {
        guard let range = range(in: text) else { return [] }
        let term = text[range].dropFirst().trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"")))
        if text.last?.isWhitespace == true, files.contains(where: { $0.name.caseInsensitiveCompare(term) == .orderedSame }) {
            return []
        }
        return files.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) }
    }
}
