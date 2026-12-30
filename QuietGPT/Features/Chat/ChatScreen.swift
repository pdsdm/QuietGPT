import SwiftUI

struct ChatScreen: View {
    @Bindable var controller: ChatController

    @Environment(\.palette) private var palette
    @State private var greeted = false
    @State private var monitorShown = false
    @State private var showingTools = false
    @State private var showingHistory = false
    @State private var showingWorkflows = false
    @State private var searchesWeb = false
    @State private var selectedIntegration: Integration?
    @State private var readsLibrary = false
    @State private var openedPlace: DocumentPlace?
    private let library = LocalLibrary.shared
    private let installed = InstalledIntegrations.shared
    @ScaledMetric(relativeTo: .largeTitle) private var greetingSize: CGFloat = 46

    private static let ideas: [(title: String, prompt: String)] = [
        (String(localized: "Help me write a message"), String(localized: "Help me write a short, kind message to a friend I have not talked to in a while.")),
        (String(localized: "Summarize a long text"), String(localized: "I will paste a long text. Summarize it in five short points.")),
        (String(localized: "Think a decision through"), String(localized: "Help me think through a decision. Ask me one question at a time."))
    ]

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            MetalSea(busy: controller.isResponding, edge: controller.hasConversation ? 0.42 : 1.2)

            VStack(spacing: 0) {
                header
                if controller.hasConversation {
                    conversation
                        .contentShape(.rect)
                        .onTapGesture { KeyboardDismissal.hide() }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    welcome
                        .contentShape(.rect)
                        .onTapGesture { KeyboardDismissal.hide() }
                        .transition(.blurReplace)
                }
                footer
            }
        }
        .animation(Motion.soft, value: controller.hasConversation)
        .animation(Motion.soft, value: controller.isResponding)
        .animation(Motion.soft, value: monitorShown)
        .animation(Motion.soft, value: controller.proposals.map(\.id))
        .onChange(of: controller.isResponding, initial: true) { _, responding in
            UIApplication.shared.isIdleTimerDisabled = responding
        }
        .onChange(of: controller.proposals.isEmpty) { _, empty in
            if !empty { KeyboardDismissal.hide() }
        }
        .overlay { documentViewer }
        .animation(Motion.soft, value: openedPlace)
        .alert("I couldn't make the PDF.", isPresented: Binding(get: { controller.pdfFailure != nil }, set: { if !$0 { controller.pdfFailure = nil } })) {
            Button("OK", role: .cancel) { controller.pdfFailure = nil }
        } message: { Text(controller.pdfFailure ?? "") }
        .sheet(isPresented: $showingTools) {
            ChatToolsMenu(
                installed: installed, library: library, hasTools: controller.canSearchWeb,
                chooseSearch: {
                    selectedIntegration = nil
                    searchesWeb = true
                    showingTools = false
                },
                chooseIntegration: {
                    selectedIntegration = $0
                    searchesWeb = false
                    showingTools = false
                },
                chooseFile: { file in
                    insert(file)
                    showingTools = false
                },
                chooseLibrary: {
                    readsLibrary = true
                    showingTools = false
                }
            )
        }
        .sheet(isPresented: $showingHistory) {
            HistoryScreen(
                controller: controller,
                onOpen: { conversation in
                    controller.open(conversation)
                    showingHistory = false
                },
                onNew: {
                    controller.startNew()
                    showingHistory = false
                }
            )
            .presentationDragIndicator(.visible)
        }
        .onChange(of: controller.conversation?.id) {
            resetTools()
            openedPlace = nil
        }
        .sheet(isPresented: $showingWorkflows) {
            WorkflowsScreen()
                .presentationDragIndicator(.visible)
        }
        .onChange(of: WorkflowRunner.shared.starts) {
            showingTools = false
            showingHistory = false
            showingWorkflows = false
            openedPlace = nil
        }
        #if DEBUG
        .onAppear {
            if DebugLaunch.opensMonitor { monitorShown = true }
            if DebugLaunch.workflows != nil { showingWorkflows = true }
            if DebugLaunch.tools != nil { showingTools = true }
        }
        .onChange(of: controller.completedReplies) {
            guard DebugLaunch.opensSource else { return }
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                let answer = controller.conversation?.orderedMessages.last { $0.role == .assistant }
                for _ in 0..<100 where answer?.place?.marks == nil { try? await Task.sleep(for: .milliseconds(100)) }
                openedPlace = answer?.place
            }
        }
        .onChange(of: controller.completedReplies) {
            guard DebugLaunch.opensPDF, let answer = controller.conversation?.orderedMessages.last(where: { $0.role == .assistant }) else { return }
            openPDF(of: answer)
        }
        #endif
    }

    @ViewBuilder
    private var header: some View {
        HStack {
            Button {
                KeyboardDismissal.hide()
                showingHistory = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .buttonStyle(CircleIconButtonStyle())
            .accessibilityLabel("Chats")

            Spacer()

            if controller.hasConversation, let conversation = controller.conversation {
                VStack(spacing: 2) {
                    Text(conversation.title)
                        .font(QuietGPTFont.subheadline)
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        LiveDot(color: palette.text, size: 5)
                        Text("on this iPhone")
                    }
                    .font(QuietGPTFont.caption)
                    .foregroundStyle(palette.text2)
                }
                .transition(.blurReplace)
            }

            Spacer()

            if controller.hasConversation {
                Button {
                    controller.startNew()
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .buttonStyle(CircleIconButtonStyle())
                .accessibilityLabel("New chat")
                .transition(.blurReplace)
            } else {
                Button {
                    KeyboardDismissal.hide()
                    showingWorkflows = true
                } label: {
                    Image(systemName: "clock.badge")
                }
                .buttonStyle(CircleIconButtonStyle())
                .accessibilityLabel("Workflows")
                .transition(.blurReplace)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Text("What is on")
                .opacity(greeted ? 1 : 0)
                .blur(radius: greeted ? 0 : 8)
                .offset(y: greeted ? 0 : 12)
            Text("your mind?")
                .opacity(greeted ? 1 : 0)
                .blur(radius: greeted ? 0 : 8)
                .offset(y: greeted ? 0 : 12)
                .animation(Motion.soft.delay(0.12), value: greeted)
        }
        .font(BrandFont.font(size: greetingSize))
        .tracking(-greetingSize * 0.03)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(palette.text)
        .animation(Motion.soft, value: greeted)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(Self.ideas.enumerated()), id: \.offset) { index, idea in
                        Button {
                            controller.send(idea.prompt)
                        } label: {
                            Text(idea.title)
                                .font(QuietGPTFont.subheadline)
                                .foregroundStyle(palette.text)
                                .padding(.horizontal, 14)
                                .frame(height: 44)
                                .background(palette.surface, in: .capsule)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(PressableStyle(scale: 0.96))
                        .opacity(greeted ? 1 : 0)
                        .offset(y: greeted ? 0 : 16)
                        .animation(Motion.soft.delay(0.25 + Double(index) * 0.07), value: greeted)
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .padding(.bottom, 10)
        }
        .onAppear { greeted = true }
        .onDisappear { greeted = false }
    }

    private var conversation: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let conversation = controller.conversation {
                    let messages = conversation.orderedMessages
                    let lastAssistant = messages.last(where: { $0.role == .assistant })?.id
                    ForEach(messages) { message in
                        Group {
                            switch message.role {
                            case .user:
                                UserBubble(text: message.text)
                            case .assistant:
                                AssistantMessage(
                                    text: message.text,
                                    thought: message.thought,
                                    tools: message.tools,
                                    thoughtOpen: controller.openThoughts.contains(message.id),
                                    isLatest: message.id == lastAssistant && !controller.isResponding,
                                    isNew: message.id == lastAssistant && message.createdAt.timeIntervalSinceNow > -2,
                                    onRegenerate: controller.regenerate,
                                    page: page(of: message),
                                    source: source(of: message),
                                    onOpenPage: {
                                        KeyboardDismissal.hide()
                                        openedPlace = message.place
                                    },
                                    hasPDF: controller.pdf(of: message) != nil,
                                    onOpenPDF: { openPDF(of: message) }
                                )
                            }
                        }
                        .transition(message.role == .user ? .asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)),
                            removal: .opacity
                        ) : .identity)
                    }
                }
                if controller.isResponding {
                    StreamingMessage(text: controller.streamingText, thought: controller.streamingThought, tools: controller.streamingTools, waitsFor: controller.proposals, isThinking: controller.phase == .thinking, readiness: controller.readiness, thoughtOpen: $controller.thoughtOpen)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .bottomLeading)),
                            removal: .identity
                        ))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .animation(controller.isResponding ? Motion.soft : nil, value: controller.conversation?.messages.count)
            .animation(controller.isResponding ? Motion.soft : nil, value: controller.isResponding)
        }
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
    }

    private func openPDF(of message: Message) {
        KeyboardDismissal.hide()
        do {
            openedPlace = DocumentPlace(fileID: try controller.makePDF(of: message).id)
        } catch {
            controller.pdfFailure = error.localizedDescription
        }
    }

    private func source(of message: Message) -> String? {
        guard library.files.count > 1, let place = message.place else { return nil }
        return library.files.first { $0.id == place.fileID }?.title
    }

    private func page(of message: Message) -> Int? {
        guard let place = message.place, library.files.contains(where: { $0.id == place.fileID }) else { return nil }
        return place.page + 1
    }

    @ViewBuilder
    private var documentViewer: some View {
        if let openedPlace, let file = library.files.first(where: { $0.id == openedPlace.fileID }) {
            NavigationStack {
                DocumentViewer(library: library, controller: controller, file: file, place: openedPlace.marksText ? openedPlace : nil) {
                    KeyboardDismissal.hide()
                    self.openedPlace = nil
                }
            }
            .accessibilityAddTraits(.isModal)
            .transition(.move(edge: .bottom))
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if monitorShown {
                MonitorPanel(controller: controller) {
                    monitorShown = false
                }
                .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: AnyTransition(.blurReplace)))
            }
            if controller.proposals.isEmpty {
                VStack(spacing: 8) {
                    if controller.isResponding {
                        Text("on this iPhone · \(NetworkMeter.format(NetworkWatch.shared.total.sentBytes)) sent")
                            .font(QuietGPTFont.monoSmall)
                            .foregroundStyle(palette.text2)
                            .transition(.opacity)
                    } else {
                        selectedTools
                        mentionSuggestions
                    }
                    composer
                }
                .transition(.opacity)
            } else {
                PermissionPanel(proposals: controller.proposals) { controller.answer($0) }
                    .id(controller.proposals.map(\.id))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var composer: Composer {
        return Composer(
            text: $controller.draft,
            placeholder: composerPlaceholder,
            isResponding: controller.isResponding,
            canSend: controller.canSend,
            thinks: controller.canThink ? $controller.thinks : nil,
            toolsOpen: showingTools,
            onTools: {
                KeyboardDismissal.hide()
                showingTools = true
            },
            onSend: sendDraft,
            onStop: controller.stop,
            onSecretHold: { monitorShown.toggle() }
        )
    }

    private var composerPlaceholder: String {
        if searchesWeb { return String(localized: "Ask to search the web") }
        if selectedIntegration != nil { return String(localized: "Ask connected tools") }
        return controller.hasConversation ? String(localized: "Reply") : String(localized: "Ask anything. It stays here.")
    }

    @ViewBuilder
    private var selectedTools: some View {
        if searchesWeb || selectedIntegration != nil || readsLibrary {
            HStack(spacing: 6) {
                if searchesWeb {
                    toolChip(String(localized: "Web search"), symbol: "globe") { searchesWeb = false }
                }
                if let selectedIntegration {
                    toolChip(selectedIntegration.name, symbol: selectedIntegration.symbol) { self.selectedIntegration = nil }
                }
                if readsLibrary {
                    toolChip(String(localized: "My files"), symbol: "doc.on.doc") { readsLibrary = false }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 7)
        }
    }

    private func toolChip(_ title: String, symbol: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Label(title, systemImage: symbol).lineLimit(1)
                Image(systemName: "xmark").font(.caption2.weight(.semibold))
            }
            .font(QuietGPTFont.footnote)
            .foregroundStyle(palette.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(palette.surface, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(title)")
    }

    @ViewBuilder
    private var mentionSuggestions: some View {
        let matches = LibraryMentionDraft.matches(in: controller.draft, files: library.files)
        if !matches.isEmpty {
            VStack(spacing: 0) {
                ForEach(matches.prefix(4)) { file in
                    Button { insert(file, replacingMention: true) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.text").foregroundStyle(palette.text)
                            Text(file.name).foregroundStyle(palette.text).lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "at").foregroundStyle(palette.text2)
                        }
                        .font(QuietGPTFont.callout)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(palette.surface, in: .rect(cornerRadius: Radius.medium))
        }
    }

    private func insert(_ file: LibraryFile, replacingMention: Bool = false) {
        if replacingMention, let range = LibraryMentionDraft.range(in: controller.draft) {
            controller.draft.replaceSubrange(range, with: file.mention + " ")
        } else {
            if controller.draft.last?.isWhitespace == false { controller.draft += " " }
            controller.draft += file.mention + " "
        }
    }

    private func sendDraft() {
        controller.send(searchWeb: searchesWeb, integration: selectedIntegration, readLibrary: readsLibrary)
        resetTools()
    }

    private func resetTools() {
        searchesWeb = false
        selectedIntegration = nil
        readsLibrary = false
    }
}
