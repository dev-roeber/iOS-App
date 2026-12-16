import LH2GPXCore
import SwiftUI
import SwiftData

/// Chat „Frag deine Wege“ mit Vorschlägen, Glas-Eingabe und Apple-Intelligence-Antworten.
struct AssistantView: View {
    @Environment(\.motionPolicy) private var motion
    @State private var model = AssistantModel()
    @State private var autoFollow = true
    @State private var nearBottom = true
    @State private var userScrolling = false
    @State private var showWorld = false
    @State private var worldResult: RecordedEvidence?
    @State private var selection: HistoryFilter?
    @State private var input = ""
    @State private var freeText = false
    @State private var includeHistory = false
    @State private var showArchive = false
    @State private var confirmSave = false
    @State private var archiveStatus: String?
    private var de: Bool { Locale.current.language.languageCode == .german }
    @FocusState private var inputFocused: Bool
    @Environment(\.dismiss) private var dismiss
    var initialQuestion: String?

    var body: some View {
        NavigationStack {
            conversation
            .navigationDestination(item: $selection) { interval in
                HistoryMapResult(filter: interval)
            }
            .navigationDestination(isPresented:$showWorld) {
                if let worldResult { EvidenceView(result:worldResult) }
            }
            .onChange(of: model.messages.last?.id) {
                if let evidence = model.messages.last?.evidence, (evidence.openMap && !evidence.rows.isEmpty) || (evidence.output == .map && !evidence.world.isEmpty) {
                    inputFocused = false
                    worldResult = evidence
                    showWorld = true
                    return
                }
                guard let last = model.messages.last, let range = last.interval, !model.lastDistanceAnswer else { return }
                inputFocused = false
                selection = range
            }
            .background(Theme.background)
            .navigationTitle("Frag deine Wege")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .close) { model.stop(); dismiss() }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Menu {
                        Button { showArchive = true } label: { Label(de ? "Gesprächsarchiv" : "Chat archive",systemImage:"archivebox") }
                        Button { confirmSave = true } label: { Label(de ? "Gespräch lokal speichern" : "Save chat locally",systemImage:"square.and.arrow.down") }
                            .disabled(model.messages.isEmpty || model.isResponding || model.pending != nil)
                        Button { model.explainLocally() } label: { Label(de ? "Lokal erläutern" : "Explain on device",systemImage:"sparkles") }
                            .disabled(!model.canExplainLocally)
                        Button { model.regenerate() } label: { Label(de ? "Erneut antworten" : "Regenerate",systemImage:"arrow.clockwise") }
                            .disabled(!model.canRegenerate)
                        Button { model.reset(); includeHistory = false } label: { Label("Neues Gespräch",systemImage:"square.and.pencil") }
                            .disabled(model.messages.isEmpty)
                    } label: { Label(de ? "Gespräch" : "Conversation",systemImage:"ellipsis.circle") }
                }
            }
        }
        .onDisappear { if model.isResponding { model.stop() } }
        .sheet(item: Binding(get: { model.pending }, set: { model.pending = $0 })) { item in
            ProviderPreview(item: item, model: model)
        }
        .sheet(isPresented:$showArchive) { ChatArchiveView() }
        .confirmationDialog(de ? "Gespräch als lokale Textkopie speichern?" : "Save chat as a local text copy?",isPresented:$confirmSave) {
            Button(de ? "Speichern" : "Save") { saveArchive() }
        } message: {
            Text(de ? "Die Kopie kann persönliche Orts- und Chatangaben enthalten. Sie wird geschützt auf diesem Gerät abgelegt und nicht synchronisiert." : "The copy may contain personal location and chat details. It is protected on this device and not synced.")
        }
        .alert(de ? "Gesprächsarchiv" : "Chat archive",isPresented:Binding(get:{ archiveStatus != nil },set:{ if !$0 { archiveStatus = nil } })) {
            Button("OK") { archiveStatus = nil }
        } message: { Text(archiveStatus ?? "") }
        .task {
            if let initialQuestion, model.messages.isEmpty { model.start(initialQuestion) }
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    if model.messages.isEmpty {
                        intro
                    }
                    ForEach(model.messages) { message in
                        VStack(alignment: .leading) {
                            MessageBubble(message: message, streaming: model.isStreaming && message.id == model.messages.last?.id)
                            if let route = message.route, message.role != .user {
                                Label(AITraceLabels.route(route),systemImage:"info.circle")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            if let evidence = message.evidence, !evidence.rows.isEmpty {
                                if evidence.output == .pdf { TravelShare(result:evidence) }
                                NavigationLink {
                                    EvidenceView(result: evidence)
                                } label: {
                                    Label(evidence.world.isEmpty
                                          ? (Locale.current.language.languageCode == .german ? "Karte und Treffer" : "Map and results")
                                          : (Locale.current.language.languageCode == .german ? "Weltkarte und Quellen" : "World map and sources"), systemImage: "map")
                                }
                                .buttonStyle(.bordered)
                                Label(de ? "\(evidence.rows.count) Quellenbelege" : "\(evidence.rows.count) source results", systemImage: "checkmark.shield")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if let range = message.interval {
                                Button {
                                    selection = range
                                } label: {
                                    Label(Locale.current.language.languageCode == .german ? "Karte und Statistik" : "Map and statistics", systemImage: "map")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .id(message.id)
                    }
                    if model.isResponding {
                        MotionLoadingLabel(title: model.isStreaming ? "KI antwortet live …" : "Antwort wird vorbereitet …")
                        .id("thinking")
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 80
            } action: { _, value in
                nearBottom = value
                if userScrolling { autoFollow = value }
            }
            .onScrollPhaseChange { _, phase in
                userScrolling = phase == .tracking || phase == .interacting || phase == .decelerating
                if phase == .idle, nearBottom { autoFollow = true }
            }
            .overlay(alignment: .bottomTrailing) {
                if !autoFollow {
                    Button {
                        autoFollow = true
                        withAnimation(motion.animation(.navigation)) {
                            if model.isResponding { proxy.scrollTo("thinking", anchor: .bottom) }
                            else { proxy.scrollTo(model.messages.last?.id, anchor: .bottom) }
                        }
                    } label: { Label("Zur neuesten Antwort", systemImage: "arrow.down.circle") }
                    .buttonStyle(.glass)
                    .padding(8)
                }
            }
            .onChange(of: model.messages) {
                guard autoFollow, !userScrolling else { return }
                if model.isStreaming { proxy.scrollTo(model.messages.last?.id, anchor: .bottom) }
                else { withAnimation(motion.animation(.navigation)) { proxy.scrollTo(model.messages.last?.id, anchor: .bottom) } }
            }
            .onChange(of: model.isResponding) {
                if model.isResponding && autoFollow && !userScrolling { withAnimation(motion.animation(.navigation)) { proxy.scrollTo("thinking", anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom,spacing:0) {
            VStack(spacing:0) {
                Divider()
                inputBar.padding(.top,Theme.Spacing.s)
            }
            .background { Theme.background.ignoresSafeArea(edges:.bottom) }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Image(systemName: "sparkles")
                .font(.system(size: 34))
                .foregroundStyle(Theme.accent)
            Text("Frag einfach drauflos.")
                .font(.display(.title2, weight: .semibold))
                .foregroundStyle(Theme.ink)
            if case .unavailable(let reason) = DaySummaryService.status {
                Text(reason).foregroundStyle(.secondary)
            }
            Text("Die App berechnet Antworten aus deinem Verlauf. Die Beispielfragen funktionieren auch ohne Apple Intelligence.")
                .font(.callout)
                .foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                ForEach(AssistantModel.suggestions, id: \.key) { suggestion in
                    Button {
                        model.start(String(localized: suggestion))
                    } label: {
                        Text(suggestion)
                            .font(.subheadline)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(.top, Theme.Spacing.s)
        }
        .padding(.bottom, Theme.Spacing.l)
    }

    private var inputBar: some View {
        VStack(alignment:.leading, spacing:Theme.Spacing.s) {
            if ProviderAccess.enabled {
                Toggle(ProviderAccess.provider == .apple ? (de ? "Freie KI-Antwort auf dem Gerät" : "Free-form AI answer on device") : (de ? "Freie KI-Antwort (ohne Standortverlauf)" : "Free-form AI answer (without location history)"), isOn:$freeText)
                    .font(.caption)
                    .disabled(model.isResponding || model.pending != nil)
                if freeText && model.historyPairCount > 0 {
                    Toggle(de ? "Frühere freie Nachrichten einbeziehen" : "Include earlier free-chat messages",isOn:$includeHistory)
                        .font(.caption)
                        .disabled(model.isResponding || model.pending != nil)
                    if includeHistory {
                        Text(ProviderAccess.provider == .apple
                             ? (de ? "Kontext bleibt auf dem Gerät." : "Context stays on device.")
                             : (de ? "Jeder Versand mit Kontext erfordert eine neue Vorschau und Freigabe." : "Every contextual request requires a new preview and permission."))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: Theme.Spacing.s) {
            TextField(freeText ? LocalizedStringKey("Freie KI-Frage") : LocalizedStringKey("Frage zu deinen Wegen"), text: $input)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s)
                .glassEffect(motion.level >= .balanced ? .regular.interactive() : .regular, in: .capsule)
            Button(action: { if model.isResponding { model.stop() } else { send() } }) {
                Image(systemName: model.isResponding ? "stop.fill" : "arrow.up")
                    .motionSymbol(model.isResponding, policy: motion)
                    .font(.headline)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .disabled(!model.isResponding && (input.trimmingCharacters(in: .whitespaces).isEmpty || model.pending != nil))
            .accessibilityLabel(Text(model.isResponding ? LocalizedStringKey("Stoppen") : LocalizedStringKey("Senden")))
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.s)
    }

    private func send() {
        guard !model.isResponding, model.pending == nil else { return }
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        model.start(text, typed:true,freeText:freeText && ProviderAccess.enabled,includeHistory:includeHistory)
    }
    private func saveArchive() {
        let title = model.messages.first(where:{ $0.role == .user })?.text ?? (de ? "Gespräch" : "Conversation")
        let content = model.messages.map { message in
            (message.role == .user ? (de ? "Du" : "You") : "LH2GPX") + ":\n" + message.text
        }.joined(separator:"\n\n")
        do { try ChatArchive.save(title:title,text:content); archiveStatus = de ? "Gespeichert." : "Saved." }
        catch { archiveStatus = de ? "Nicht gespeichert. Archiv voll oder nicht zugänglich." : "Not saved. Archive full or inaccessible." }
    }
}

private struct MessageBubble: View {
    let message: AssistantModel.Message
    let streaming: Bool
    private var renderedText: AttributedString {
        guard !streaming, ["externalText","appleText","appleSummary"].contains(message.route ?? ""),
              var markdown = try? AttributedString(markdown:message.text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) else {
            return AttributedString(message.text)
        }
        // Untrusted model output must not create active external links.
        for run in Array(markdown.runs) where run.link != nil { markdown[run.range].link = nil }
        return markdown
    }

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.s)
                    .background(Theme.accent, in: .rect(cornerRadius: 18))
            }
        case .assistant:
            Label {
                Text(renderedText)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        case .error:
            Label(message.text, systemImage: "exclamationmark.bubble")
                .font(.callout)
                .foregroundStyle(Theme.ink2)
        }
    }
}

/// Resolve the original bounds again so deleted days never linger in the map.
struct HistoryMapResult: View {
    @Query private var records: [Day]
    let filter: HistoryFilter
    @State private var selectedMonth: Date?
    private var de: Bool { Locale.current.language.languageCode == .german }

    init(filter: HistoryFilter) {
        self.filter = filter
        let interval = filter.interval
        let start = interval.lowerBound
        let end = interval.upperBound
        _records = Query(filter: #Predicate<Day> { $0.date >= start && $0.date < end }, sort: \Day.date, order: .reverse)
    }

    var body: some View {
        let calendar = Calendar.current
        let days = records.filter { filter.accepts($0) }
        let grouped = Dictionary(grouping: days) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        let months = grouped.keys.sorted(by: >)
        let paged = days.count > 31
        let month = selectedMonth.flatMap { grouped[$0] == nil ? nil : $0 } ?? months.first
        let visible = paged ? (month.flatMap { grouped[$0] } ?? []) : days
        let tracks = visible.flatMap { filter.tracks(for: $0) }
        let visits: [Visit] = filter.activity != nil ? [] : visible.flatMap { $0.visits ?? [] }
        let totals = days.reduce(into: StatsRollup()) { $0.addDay(date: $1.date, meters: filter.meters($1)) }
        List {
            Section {
                Text(filter.caption)
                if filter.activity != nil {
                    Text(de ? "Gestrichelt zeigt Start und Ziel. Tagesdetails zeigen den gesamten Tag." : "Dashes connect start and end. Day details include all activities.")
                        .font(.caption)
                }
                if days.isEmpty {
                    Text(de ? "Keine gespeicherten Tage." : "No recorded days.")
                } else {
                    LabeledContent(de ? "Gesamtstrecke" : "Total distance", value: totals.measuredMeters.map { Formatting.distance($0) } ?? "—")
                    LabeledContent(de ? "Erfasste Tage" : "Recorded days", value: String(totals.days.count))
                }
            }
            if !days.isEmpty {
                Section {
                    if paged, let month {
                        Picker(de ? "Kartenmonat" : "Map month", selection: Binding(get: { month }, set: { selectedMonth = $0 })) {
                            ForEach(months, id: \.self) { date in
                                Text(date.formatted(.dateTime.month(.wide).year())).tag(date)
                            }
                        }
                    }
                    if visits.isEmpty && !tracks.contains(where: { $0.pointCount > 1 }) {
                        Text(de ? "Keine Kartendaten." : "No map data.")
                    } else {
                        TerrainMapView(tracks: tracks, visits: visits, bottomPadding: 32)
                            .frame(height: 320)
                            .listRowInsets(EdgeInsets())
                    }
                    if !filter.cycling { LabeledContent(de ? "Aufenthalte im Kartenzeitraum" : "Visits in map period",
                                   value: String(visits.filter { !$0.isWaypoint }.count)) }
                }
                ForEach(visible) { day in
                    NavigationLink {
                        DayDetailView(day: day)
                    } label: {
                        LabeledContent(day.date.formatted(date: .abbreviated, time: .omitted),
                                       value: Formatting.distance(filter.meters(day)))
                    }
                }
            }
        }
        .navigationTitle(de ? "Karte und Statistik" : "Map and statistics")
        .navigationBarTitleDisplayMode(.inline)
    }
}
