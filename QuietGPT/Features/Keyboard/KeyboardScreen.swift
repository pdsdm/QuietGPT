import SwiftUI

enum KeyboardTab: String, CaseIterable {
    case styles
    case rules
    case typing

    var title: String {
        switch self {
        case .styles: String(localized: "Styles")
        case .rules: String(localized: "Rules")
        case .typing: String(localized: "Typing")
        }
    }
}

private enum KeyboardSheet: Identifiable {
    case style(RewriteStyle, isPerson: Bool)
    case rule(RuleEdit)
    case language
    case setup
    case share
    case instructions

    var id: String {
        switch self {
        case .style(let value, _): value.id.uuidString
        case .rule(let edit): edit.id.uuidString
        case .language: "language"
        case .setup: "setup"
        case .share: "share"
        case .instructions: "instructions"
        }
    }
}

struct KeyboardScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var styles = StyleStore.styles
    @State private var people = StyleStore.people
    @State private var options = StyleStore.options
    @State private var instructions = StyleStore.instructions
    @State private var book = StyleStore.ruleBook
    @State private var tab = KeyboardTab.styles
    @State private var showsPanel = false
    @State private var sheet: KeyboardSheet?
    @State private var confirmingReset = false
    @State private var active: UUID?
    @State private var message = KeyboardSample.raw
    @State private var changed = false
    @State private var writing = false
    @State private var results: [UUID: String] = [:]
    @State private var task: Task<Void, Never>?

    private let rewriter = Rewriter()

    private var items: [DrawnStyle] {
        people.map { DrawnStyle(value: $0, isPerson: true) } + styles.map { DrawnStyle(value: $0) }
    }

    private var enabled: [DrawnStyle] {
        items.filter { $0.value.isOn && !$0.value.title.isEmpty && !$0.value.prompt.isEmpty }
    }

    private var chips: [DrawnStyle] {
        let chosen = Set(options.topRow)
        return enabled.filter { chosen.contains($0.id.uuidString) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                messageView
                KeyboardDrawing(
                    language: options.language.resolved(),
                    chips: chips,
                    tiles: enabled,
                    active: active,
                    showsAsk: options.showsAsk,
                    showsAskChip: options.showsAsk && options.topRow.contains(KeyboardOptions.topRowAsk),
                    showsPanel: $showsPanel,
                    onTap: { toggleTry($0.value) },
                    onUndo: { show(nil) }
                )
                .padding(.horizontal, 8)
                .padding(.bottom, 18)
                MetalPicker(options: KeyboardTab.allCases.map { ($0, $0.title) }, selection: $tab)
                    .padding(.horizontal, 20)
                content
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .transition(.opacity)
                    .id(tab)
            }
            .padding(.bottom, 16)
            .animation(reduceMotion ? nil : Motion.quick, value: tab)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.background.ignoresSafeArea())
        .sheet(item: $sheet) { sheet in
            sheetContent(sheet)
                .modifier(SheetFrame())
        }
        .confirmationDialog("Reset the keyboard?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive, action: reset)
        } message: {
            Text("This removes your rules and people, and brings back the default styles and instructions.")
        }
        .onChange(of: book) { _, value in
            StyleStore.ruleBook = value
            results = [:]
            refreshMessage()
        }
        .onChange(of: people) { _, value in
            StyleStore.people = value
            refreshMessage()
        }
        .onChange(of: styles) { _, value in
            StyleStore.styles = value
            refreshMessage()
        }
        .onChange(of: options) { old, value in
            StyleStore.options = value
            if old.layoutChoice != value.layoutChoice {
                StyleStore.savedLayout = value.layoutChoice
            }
        }
        .onChange(of: instructions) { _, value in StyleStore.instructions = value }
        .sensoryFeedback(.selection, trigger: (styles + people).map(\.isOn))
        .onDisappear { task?.cancel() }
        #if DEBUG
        .onAppear(perform: debugLaunch)
        #endif
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text("Keyboard")
                .font(QuietGPTFont.largeTitle)
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("Add the keyboard", systemImage: "keyboard") { sheet = .setup }
                Button("Share styles", systemImage: "square.and.arrow.up") { sheet = .share }
                Button("Base instructions", systemImage: "text.alignleft") { sheet = .instructions }
                Button("Reset", systemImage: "arrow.counterclockwise", role: .destructive) { confirmingReset = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(palette.text2)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .accessibilityLabel(Text("More"))
        }
        .padding(EdgeInsets(top: 10, leading: 20, bottom: 8, trailing: 14))
        .frame(minHeight: 66)
    }

    private var messageView: some View {
        ScrambleText(final: message, active: changed)
            .font(BrandFont.font(size: 25))
            .tracking(-0.5)
            .foregroundStyle(palette.text)
            .opacity(writing ? 0.4 : 1)
            .frame(maxWidth: .infinity, minHeight: 87, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 4, leading: 20, bottom: 18, trailing: 20))
            .animation(.easeOut(duration: 0.2), value: writing)
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .styles: cards
        case .rules:
            RulesSection(book: $book) { sheet = .rule($0) }
        case .typing:
            TypingSection(options: $options) { sheet = .language }
        }
    }

    private var cards: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
            ForEach(items) { item in
                StyleCard(
                    item: item,
                    preview: preview(item.value),
                    active: item.id == active,
                    onTry: { toggleTry(item.value) },
                    onToggle: { toggleOn(item) },
                    onEdit: { sheet = .style(item.value, isPerson: item.isPerson) }
                )
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { sheet = .style(item.value, isPerson: item.isPerson) }
                    if canMove(item, by: -1) {
                        Button("Move earlier", systemImage: "arrow.up") { move(item, by: -1) }
                    }
                    if canMove(item, by: 1) {
                        Button("Move later", systemImage: "arrow.down") { move(item, by: 1) }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(item.id) }
                }
            }
            NewStyleCard {
                sheet = .style(RewriteStyle(title: "", prompt: ""), isPerson: false)
            }
        }
        .animation(reduceMotion ? nil : Motion.quick, value: items)
    }

    @ViewBuilder
    private func sheetContent(_ sheet: KeyboardSheet) -> some View {
        switch sheet {
        case .style(let value, let isPerson):
            let isNew = !items.contains { $0.id == value.id }
            StyleEditor(
                style: value,
                isPerson: isPerson,
                isNew: isNew,
                showsAbove: isNew || options.topRow.contains(value.id.uuidString),
                onSave: { saved, above in save(saved, isPerson: isPerson, above: above) },
                onDelete: { delete(value.id) }
            )
        case .rule(let edit):
            RuleEditor(edit: edit) {
                book.rename(edit.text, to: $0)
            } onDelete: {
                book.remove(edit.text)
            }
            .presentationDetents([.medium, .large])
        case .language:
            LanguageSheet(selection: options.language) { options.language = $0 }
                .presentationDetents([.height(480), .large])
        case .setup:
            SetupSheet()
                .presentationDetents([.height(300), .large])
        case .share:
            PackExportScreen(styles: styles, rules: book.active)
        case .instructions:
            InstructionsEditor(text: instructions) { instructions = $0 }
        }
    }

    private func preview(_ value: RewriteStyle) -> String {
        KeyboardSample.result(for: value, rules: book.active) ?? results[value.id] ?? value.prompt
    }

    private func toggleTry(_ value: RewriteStyle) {
        Haptics.tick()
        show(active == value.id ? nil : value)
    }

    private func show(_ value: RewriteStyle?) {
        task?.cancel()
        writing = false
        changed = true
        active = value?.id
        guard let value else {
            message = KeyboardSample.raw
            return
        }
        if let result = KeyboardSample.result(for: value, rules: book.active) ?? results[value.id] {
            message = result
            return
        }
        message = KeyboardSample.raw
        guard rewriter.isAvailable else { return }
        writing = true
        let stream = rewriter.rewrite(KeyboardSample.raw, style: value)
        task = Task {
            var last = ""
            do {
                for try await text in stream {
                    last = text
                }
            } catch {
                last = ""
            }
            guard !Task.isCancelled else { return }
            writing = false
            guard !last.isEmpty else { return }
            results[value.id] = last
            message = last
        }
    }

    private func refreshMessage() {
        guard let active else { return }
        show(items.first { $0.id == active && $0.value.isOn }?.value)
    }

    private func toggleOn(_ item: DrawnStyle) {
        var value = item.value
        value.isOn.toggle()
        if value.isOn {
            showAbove(value.id, true)
        } else if active == value.id {
            show(nil)
        }
        replace(value, isPerson: item.isPerson)
    }

    private func showAbove(_ id: UUID, _ above: Bool) {
        let key = id.uuidString
        if !above {
            options.topRow.removeAll { $0 == key }
        } else if !options.topRow.contains(key) {
            options.topRow.append(key)
        }
    }

    private func replace(_ value: RewriteStyle, isPerson: Bool) {
        if isPerson {
            if let index = people.firstIndex(where: { $0.id == value.id }) {
                people[index] = value
            }
        } else if let index = styles.firstIndex(where: { $0.id == value.id }) {
            styles[index] = value
        } else {
            styles.append(value)
        }
    }

    private func save(_ value: RewriteStyle, isPerson: Bool, above: Bool) {
        results[value.id] = nil
        replace(value, isPerson: isPerson)
        showAbove(value.id, above)
    }

    private func canMove(_ item: DrawnStyle, by step: Int) -> Bool {
        let list = item.isPerson ? people : styles
        guard let index = list.firstIndex(where: { $0.id == item.id }) else { return false }
        return list.indices.contains(index + step)
    }

    private func move(_ item: DrawnStyle, by step: Int) {
        guard canMove(item, by: step) else { return }
        if item.isPerson {
            guard let index = people.firstIndex(where: { $0.id == item.id }) else { return }
            people.swapAt(index, index + step)
        } else {
            guard let index = styles.firstIndex(where: { $0.id == item.id }) else { return }
            styles.swapAt(index, index + step)
        }
    }

    private func delete(_ id: UUID) {
        if active == id {
            show(nil)
        }
        people.removeAll { $0.id == id }
        styles.removeAll { $0.id == id }
        options.topRow.removeAll { $0 == id.uuidString }
    }

    private func reset() {
        show(nil)
        StyleStore.reset()
        styles = StyleStore.styles
        options = StyleStore.options
        instructions = StyleStore.instructions
        book = StyleStore.ruleBook
        people = StyleStore.people
        results = [:]
    }

    #if DEBUG
    private func debugLaunch() {
        let defaults = UserDefaults.standard
        if let value = defaults.string(forKey: "keyboardTab").flatMap(KeyboardTab.init) {
            tab = value
        }
        if defaults.bool(forKey: "keyboardPanel") {
            showsPanel = true
        }
        if let index = defaults.string(forKey: "keyboardTry").flatMap(Int.init), enabled.indices.contains(index) {
            show(enabled[index].value)
        }
        switch defaults.string(forKey: "keyboardSheet") {
        case "language": sheet = .language
        case "style": sheet = styles.first.map { .style($0, isPerson: false) }
        case "new": sheet = .style(RewriteStyle(title: "", prompt: ""), isPerson: false)
        case "rule": sheet = book.rules.first.map { .rule(RuleEdit(text: $0.text)) }
        case "setup": sheet = .setup
        case "share": sheet = .share
        case "instructions": sheet = .instructions
        default: break
        }
        if let rules = defaults.string(forKey: "keyboardRules") {
            book = RuleBook(active: rules.split(separator: ",").compactMap { Int($0) }.map { RulePreset.allCases[$0].rule }, paused: [RulePreset.noExclamation.rule], order: RulePreset.allCases.map(\.rule))
        }
    }
    #endif
}

struct ListHeading: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .font(QuietGPTFont.lead)
            .foregroundStyle(palette.text)
            .textCase(nil)
            .padding(.top, 12)
    }
}
