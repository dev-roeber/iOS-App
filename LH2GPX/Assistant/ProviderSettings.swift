import SwiftUI
import LH2GPXCore
import Charts

private func trAI(_ de: String, _ en: String) -> String {
    Locale.current.language.languageCode == .german ? de : en
}

struct ProviderSettings: View {
    @AppStorage(ProviderAccess.enabledKey) private var enabled = true
    @AppStorage(ProviderAccess.choiceKey) private var provider = AIProvider.apple
    @AppStorage(ProviderAccess.budgetKey) private var limit = 128
    @AppStorage(ProviderAccess.textBudgetKey) private var textLimit = 4096
    @AppStorage(ProviderAccess.appleBudgetKey) private var appleLimit = 1024
    @AppStorage(ProviderAccess.telemetryKey) private var telemetry = Data()
    @AppStorage(ProviderAccess.usageKey) private var usage = 0
    @AppStorage(ProviderAccess.grantKey) private var grant = ""
    @State private var failed = false
    @State private var runtime = ProviderAccess.runtime

    var body: some View {
        Form {
            Section {
                Toggle(trAI("KI verwenden","Use AI"), isOn:$enabled)
                Picker(trAI("Chat-Modellanbieter","Chat provider"),selection:$provider) {
                    ForEach(AIProvider.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.disabled(!enabled)
                Text(trAI("Private Cloud Compute ist in diesem Build nicht verfügbar.","Private Cloud Compute is unavailable in this build."))
                    .font(.footnote).foregroundStyle(.secondary)
            } footer: {
                Text(trAI("Direkte Abfragen bleiben lokal. Nur freie Chatfragen können extern verarbeitet werden. Siri und Rückblicke verwenden diese Verbindung nie.",
                          "Direct queries stay local. Only free-form chat questions may be sent externally. Siri and recaps never use this connection."))
            }
            if enabled && provider == .apple {
                Section(trAI("Lokales Apple-Modell","Local Apple model")) {
                    LabeledContent(trAI("Modell","Model"),value:LocalIntelligence.modelLabel)
                    if case .unavailable(let reason) = DaySummaryService.status {
                        Text(reason).foregroundStyle(.secondary)
                    } else { Text(trAI("Verfügbar auf dem Gerät","Available on device")) }
                    Picker(trAI("Freie lokale Antworten","Free local answers"),selection:$appleLimit) {
                        ForEach([128,256,512,1024],id:\.self) { Text(String($0) + " Tokens").tag($0) }
                    }
                    Text(trAI("Lokale freie Antworten streamen; keine externe Übertragung. Tokenlimit kann eine Antwort abschneiden, tatsächliche Tokenusage wird hier nicht gemeldet.","Local free-form responses stream on device. No external transfer. The cap may truncate responses; actual token usage is not reported here.")).font(.caption)
                }
            }
            if enabled && provider != .apple {
                EndpointSettings(provider:provider).id(provider)
                Section {
                    Stepper(trAI("Abfrageplanung","Query planning") + " · \(limit) Tokens",value:$limit,in:64...1024,step:64)
                    Picker(trAI("Freie Antworten","Free-form answers"), selection:$textLimit) {
                        ForEach([256,512,1024,2048,4096,8192],id:\.self) { Text("\($0) Tokens").tag($0) }
                    }
                    if usage > 0 { Text(trAI("Letzter gemeldeter Verbrauch","Last reported usage") + " · \(usage) Tokens") }
                } footer: {
                    Text(trAI("Ausgabelimits sind keine Kostenobergrenzen. Das Modell und der Server können niedrigere Grenzen haben. Freie Antworten haben keinen Zugriff auf den Standortverlauf.",
                              "Output limits are not cost caps. The model and server may have lower limits. Free-form answers cannot access location history."))
                }
            }
            let entries = AIDiagnosticSample.retained((try? JSONDecoder().decode([ProviderAccess.Metric].self,from:telemetry)) ?? [])
            AIDiagnosticsSections(entries:entries, provider:provider, active:Array(runtime.active.values))
            if enabled && provider != .apple, let spec = try? ProviderAccess.request(), !spec.model.isEmpty {
                let tag = ProviderAccess.modelTag(spec)
                AIModelCosts(entries:entries.filter { $0.modelTag == tag && $0.stage != "chat" },tag:tag,model:spec.model).id(tag)
                if let diagnostic = try? ProviderAccess.request(diagnostics:true) {
                    GatewayMonitor(spec:diagnostic).id(diagnostic.scope)
                }
            }
            Section {
                if !entries.isEmpty {
                    ShareLink(item:AIDiagnosticExport.csv(entries)) {
                        Label(trAI("Bereinigte Diagnose teilen (CSV-Text)","Share redacted diagnostics (CSV text)"),systemImage:"square.and.arrow.up")
                    }
                }
                Button(trAI("Diagnoseverlauf löschen","Delete diagnostic history"),role:.destructive) { ProviderAccess.clearMetrics() }
            } footer: {
                Text(trAI("Nur lokale Messdaten. Maximal 100 Ereignisse in 30 Tagen. Keine Fragen, Antworten, GPS-Daten, Schlüssel oder Serveradressen.",
                          "Local measurements only. Up to 100 events within 30 days. No prompts, responses, GPS data, keys or endpoint URLs."))
            }
            Section {
                if enabled && !grant.isEmpty &&
                    [ProviderRequest.Mode.plan,.text].contains(where: { mode in
                        guard let spec = try? ProviderAccess.request(mode:mode) else { return false }
                        return ProviderAccess.sessionScope(spec) == grant
                    }) { Text(trAI("Dauerfreigabe aktiv","Persistent permission active")) }
                Button(trAI("Alle Freigaben widerrufen","Revoke all permissions")) { ProviderAccess.revoke() }
                Button(trAI("Alle KI-Schlüssel löschen","Delete all AI keys"),role:.destructive) {
                    do { try ProviderAccess.remove(); failed = false } catch { failed = true }
                }
                if failed { Text(trAI("Löschen fehlgeschlagen","Deletion failed")) }
            }
        }
        .navigationTitle(trAI("KI und Datenschutz","AI and privacy"))
        .onChange(of:provider) { runtime.clearCatalog(); ProviderAccess.revoke() }
        .onChange(of:enabled) { ProviderAccess.revoke() }
        .onChange(of:limit) { ProviderAccess.revoke() }
        .onChange(of:textLimit) { ProviderAccess.revoke() }
        .onChange(of:appleLimit) { ProviderAccess.revoke() }
    }
}

private struct EndpointSettings: View {
    let provider: AIProvider
    @AppStorage private var server: String
    @AppStorage private var model: String
    @AppStorage private var sampling: Bool
    @AppStorage private var temperature: Double
    @AppStorage private var topP: Double
    @State private var secret = ""
    @State private var runtime = ProviderAccess.runtime
    private var models: [ProviderModel] {
        guard let spec = try? ProviderAccess.request(), spec.provider == provider,
              runtime.catalogAccount == spec.account else { return [] }
        return runtime.catalog
    }
    @State private var status = ""
    @State private var probe = false
    @State private var generationProbe = false
    @State private var probeText = ""
    @State private var busy = false

    init(provider: AIProvider) {
        self.provider = provider
        _server = AppStorage(wrappedValue:"",ProviderAccess.serverKey(provider))
        _model = AppStorage(wrappedValue:"",ProviderAccess.modelKey(provider))
        _sampling = AppStorage(wrappedValue:false,ProviderAccess.samplingKey(provider))
        _temperature = AppStorage(wrappedValue:0.7,ProviderAccess.temperatureKey(provider))
        _topP = AppStorage(wrappedValue:0.9,ProviderAccess.topPKey(provider))
    }

    var body: some View {
        Section {
            if provider.custom {
                TextField("https://server.example/v1",text:$server).keyboardType(.URL)
            } else { Text(provider.base) }
            SecureField(trAI("API-Schlüssel","API key"),text:$secret)
            Button(trAI("Im Schlüsselbund sichern","Save to Keychain")) {
                do {
                    try ProviderAccess.save(secret,for:ProviderAccess.request())
                    secret = ""
                    status = trAI("Gesichert","Saved")
                } catch { status = trAI("Adresse oder Schlüssel prüfen","Check URL or key") }
            }.disabled(secret.isEmpty)
            Button(trAI("Verbindung testen und Modelle laden","Test connection and load models")) { probe = true }
                .disabled(busy || !secret.isEmpty)
                .confirmationDialog(trAI("Gespeicherten Schlüssel, falls vorhanden, an diesen Server senden?","Send the stored key, if any, to this server?"),isPresented:$probe,titleVisibility:.visible) {
                    Button(trAI("Modelle laden","Load models")) { Task { await load() } }
                } message: { Text(provider.custom ? server : provider.base) }
            Button(trAI("Generierung und Streaming testen","Test generation and streaming")) { generationProbe = true }
                .disabled(busy || !secret.isEmpty || model.isEmpty)
                .confirmationDialog(trAI("Synthetische Testfrage senden?","Send a synthetic test question?"),isPresented:$generationProbe,titleVisibility:.visible) {
                    Button(trAI("Test starten","Start test")) { Task { await testGeneration() } }
                } message: { Text(trAI("Sendet zwei feste Testfragen ohne Standortdaten und ggf. den gespeicherten Schlüssel. Kosten können entstehen.","Sends two fixed test questions without location data and any stored key. Charges may apply.")) }
            if !status.isEmpty { Text(status).font(.footnote) }
            if !probeText.isEmpty { Text(probeText).font(.caption) }
            TextField(trAI("Modell-ID","Model ID"),text:$model)
            if !models.isEmpty {
                Menu(trAI("Modell wählen","Select model")) {
                    ForEach(models) { entry in Button(entry.id) { model = entry.id } }
                }
                if let capability = models.first(where: { $0.id == model }) {
                    LabeledContent(trAI("Gateway-Ausgabelimit","Gateway output limit"), value:capability.maxOutput.map(String.init) ?? "—")
                    LabeledContent(trAI("Gemeldetes Kontextbudget","Reported context budget"),value:capability.contextBudget.map(String.init) ?? "—")
                    if capability.samplingSupported {
                        Toggle(trAI("Eigene Modellparameter","Custom model parameters"),isOn:$sampling)
                        if sampling {
                            LabeledContent("Temperature",value:temperature.formatted(.number.precision(.fractionLength(2))))
                            Slider(value:$temperature,in:0...2,step:0.1)
                            LabeledContent("Top-P",value:topP.formatted(.number.precision(.fractionLength(2))))
                            Slider(value:$topP,in:0.05...1,step:0.05)
                            Text(trAI("Nur freie Antworten; Abfrageplanung bleibt unverändert.","Free-form answers only; query planning is unchanged.")).font(.caption)
                        }
                    }
                    if let spec = try? ProviderAccess.request(mode:.text) {
                        LabeledContent(trAI("Antwortbudget vor Eingabe","Output budget before input"),value:String(spec.limit))
                    }
                }
                if let date = runtime.catalogDate {
                    LabeledContent(trAI("Modellliste geprüft","Model list checked"),value:date.formatted())
                }
            }
        } footer: {
            Text(trAI("Nur vertrauenswürdige HTTPS-Adressen ohne Zugangsdaten verwenden. Eigene Server brauchen eine kompatible Chat-API. Nicht jedes gelistete Modell unterstützt sie.",
                      "Use trusted HTTPS URLs without credentials. Custom servers require a compatible chat API. Some listed models may not support it."))
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .onChange(of:server) { secret = ""; runtime.clearCatalog(); status = ""; probeText = ""; ProviderAccess.revoke() }
        .onChange(of:model) { ProviderAccess.revoke() }
        .onChange(of:sampling) { ProviderAccess.revoke() }
        .onChange(of:temperature) { ProviderAccess.revoke() }
        .onChange(of:topP) { ProviderAccess.revoke() }
    }

    private func testGeneration() async {
        busy = true
        probeText = ""
        defer { busy = false }
        do {
            let spec = try ProviderAccess.request("Reply with OK.",mode:.probe)
            guard spec.provider == provider else { return }
            status = trAI("Streaming-Test läuft …","Streaming test running …")
            _ = try await ProviderAccess.stream(spec) { delta in probeText += delta }
            status = trAI("Streaming erfolgreich; prüfe Abfrageplanung …","Streaming succeeded; testing query planning …")
            do {
                let question = "Wie weit gestern?"
                let plan = try ProviderAccess.request(question)
                guard plan.provider == provider, plan.account == spec.account, plan.model == spec.model else { return }
                _ = try await ProviderAccess.perform(plan, diagnostic:true) { data in
                    let (query, usage) = try plan.plan(data,question:question)
                    guard query.operation == .distance, query.interval != nil else { throw ProviderRequest.Failure.response }
                    return usage
                }
                status = trAI("Streaming und Abfrageplanung erfolgreich","Streaming and query planning succeeded")
            } catch {
                status = trAI("Streaming erfolgreich · Abfrageplanung: ","Streaming succeeded · Query planning: ") + ProviderAccess.explanation(error)
            }
        } catch { status = ProviderAccess.explanation(error) }
    }

    private func load() async {
        busy = true
        defer { busy = false }
        runtime.clearCatalog()
        do {
            let spec = try ProviderAccess.request()
            guard spec.provider == provider else { return }
            let found = try await ProviderAccess.perform(spec) { try spec.modelCatalog($0) }
            guard try ProviderAccess.request().account == spec.account else { return }
            runtime.updateCatalog(found,account:spec.account)
            status = trAI("Modelle gefunden","Models found") + " · \(models.count)"
        } catch { status = ProviderAccess.explanation(error) }
    }
}

struct ProviderPreview: View {
    let item: AssistantModel.Pending
    let model: AssistantModel
    var body: some View {
        NavigationStack {
            List {
                Section(item.spec.provider.rawValue) {
                    Text(item.spec.url.absoluteString)
                    if item.spec.mode == .text {
                        Text(trAI("Freie KI-Antwort: keine Standortdatenbank. Ergebnisse sind nicht als Standortfakten geprüft.","Free-form AI answer: no location database. Results are not verified location facts."))
                    }
                    if item.spec.historyCount > 0 {
                        LabeledContent(trAI("Frühere freie Frage-Antwort-Paare","Previous free-chat pairs"),value:String(item.spec.historyCount))
                        Text(trAI("Diese früheren Nachrichten werden mitgesendet. Prüfe den vollständigen Inhalt unten. Nur Einzelfreigabe möglich.","These earlier messages will also be sent. Review the full payload below. One-time permission only.")).foregroundStyle(.secondary)
                    }
                    Text(trAI("Der Anbieter erhält deine Frage samt enthaltenen persönlichen Angaben und ggf. den API-Schlüssel. Er kann Daten speichern und Kosten berechnen. GPS-Datenbank und lokale Faktenabfragen bleiben auf dem Gerät.",
                              "The provider receives your question including any personal details and the API key if set. It may retain data and charge fees. The location database and local factual queries stay on device."))
                    LabeledContent(trAI("Effektives Antwortbudget","Effective output budget"),value:String(item.spec.limit))
                    if item.spec.limit < item.spec.requestedLimit {
                        Text(trAI("Gateway- oder Kontextlimit begrenzt diese Anfrage.","Gateway or context limit constrains this request.")).font(.caption)
                    }
                    Text(String(decoding:item.spec.payload ?? Data(),as:UTF8.self)).font(.caption.monospaced()).textSelection(.enabled)
                }
                Section {
                    Button(trAI("Einmal senden","Send once")) { model.approve(item,.once) }
                    if item.history.isEmpty {
                        Button(trAI("Für diesen Chat erlauben","Allow for this chat")) { model.approve(item,.chat) }
                        Button(trAI("Bis zum Widerruf erlauben","Allow until revoked")) { model.approve(item,.always) }
                    }
                    Button(trAI("Abbrechen","Cancel"),role:.cancel) { model.pending = nil }
                } footer: {
                    Text(trAI("Bei längerer Freigabe werden weitere freie Fragen ohne Vorschau gesendet. Widerruf unter Mehr → KI-Anbieter und Datenschutz.",
                              "Extended permissions send future free-form questions without preview. Revoke in More → AI and privacy."))
                }
            }.navigationTitle(trAI("Sendevorschau","Send preview"))
        }
    }
}

enum AITraceLabels {
    static func route(_ route: String) -> String {
        switch route {
        case "local": trAI("Auf dem Gerät · ohne Sprachmodell","On-device · no language model")
        case "apple": trAI("Auf dem Gerät · Apple Intelligence","On-device · Apple Intelligence")
        case "appleText": trAI("Apple Intelligence · freie lokale Antwort","Apple Intelligence · local free-form answer")
        case "appleSummary": trAI("Apple Intelligence · lokale Erläuterung","Apple Intelligence · local explanation")
        case "externalPlan": trAI("Anbieter · Planung, lokale Fakten","Provider · planning, local facts")
        case "externalText": trAI("Anbieter · freie Textantwort","Provider · free-form answer")
        case "fallback": trAI("Lokaler Fallback","Local fallback")
        case "configuration": trAI("Konfigurationsfehler","Configuration error")
        default: "—"
        }
    }
    static func stage(_ stage: String) -> String {
        switch stage {
        case "models": trAI("Modellliste","Model list")
        case "planProbe": trAI("Planungstest","Planning test")
        case "probe": trAI("Streaming-Test","Streaming test")
        case "plan": trAI("Abfrageplanung","Query planning")
        case "text": trAI("Freie Antwort","Free-form answer")
        case "chat": trAI("Chat-Auswertung","Chat processing")
        case "serverDiagnostics": trAI("Serverdiagnose","Server diagnostics")
        case "appleText": trAI("Lokales Streaming","Local streaming")
        default: "—"
        }
    }
    static func result(_ result: String) -> String {
        switch result {
        case "OK": trAI("Erfolgreich","Succeeded")
        case "Clarification": trAI("Rückfrage","Clarification")
        case "Cancelled": trAI("Abgebrochen","Cancelled")
        case "Incomplete": trAI("Unvollständig","Incomplete")
        case "Generating": trAI("Lokales Modell generiert","Local model generating")
        case "Connecting": trAI("Verbindung wird aufgebaut","Connecting")
        case "Receiving": trAI("Empfange Antwort","Receiving response")
        case "Streaming": trAI("Text wird gestreamt","Streaming text")
        case "Validating": trAI("Validierung","Validating")
        case "Error": trAI("Fehler","Error")
        default: result
        }
    }
}

private struct AIDiagnosticsSections: View {
    let entries: [ProviderAccess.Metric]
    let provider: AIProvider
    let active: [ProviderAccess.Metric]
    private var network: [ProviderAccess.Metric] {
        entries.filter { $0.stage != "chat" && $0.provider == provider.rawValue }
    }
    private var chats: [ProviderAccess.Metric] { entries.filter { $0.stage == "chat" } }
    private func duration(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(3))) + " s" } ?? "—"
    }
    private func count(_ value: Int?) -> String { value.map(String.init) ?? "—" }

    var body: some View {
        Section(trAI("Live-Verarbeitung","Live processing")) {
            LabeledContent(trAI("Aktive Netzwerkanfragen","Active network requests"),value:String(active.filter { $0.stage != "appleText" }.count))
            LabeledContent(trAI("Aktive lokale Streams","Active local streams"),value:String(active.filter { $0.stage == "appleText" }.count))
            if active.isEmpty {
                Text(trAI("Keine aktive Anfrage. Letzte Testergebnisse sind keine Live-Online-Garantie.","No active request. Previous tests do not guarantee current availability.")).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(active.sorted { $0.date < $1.date }) { entry in
                VStack(alignment:.leading,spacing:6) {
                    HStack { ProgressView(); Text(entry.provider + " · " + AITraceLabels.stage(entry.stage)) }
                    Text(AITraceLabels.result(entry.result)).foregroundStyle(.secondary)
                    TimelineView(.periodic(from:.now,by:1)) { context in
                        LabeledContent(trAI("Läuft seit","Running for"),value:duration(max(0,context.date.timeIntervalSince(entry.date))))
                    }
                    if entry.stage != "appleText" {
                        LabeledContent("HTTP",value:count(entry.http))
                        LabeledContent(trAI("Empfangene Body-Bytes","Received body bytes"),value:String(entry.receivedBytes))
                    }
                    LabeledContent(trAI("Erste Textausgabe","First text"),value:duration(entry.firstText))
                    LabeledContent(trAI("Gemeldete Ausgabetokens","Reported output tokens"),value:count(entry.outputTokens))
                }.font(.caption)
            }
        }
        Section(trAI("Chat-Auswertung · alle Anbieter","Chat processing · all providers")) {
            LabeledContent(trAI("Abgeschlossene Chat-Vorgänge","Finished chat operations"),value:String(chats.count))
            LabeledContent(trAI("Erfolgreiche Verarbeitung","Successful processing"),value:String(chats.filter { $0.result == "OK" }.count))
            LabeledContent(trAI("Rückfragen","Clarifications"),value:String(chats.filter { $0.result == "Clarification" }.count))
            LabeledContent(trAI("Abbruch/Fehler/unvollständig","Cancelled/error/incomplete"),value:String(chats.filter { $0.result != "OK" && $0.result != "Clarification" }.count))
            ForEach(["local","apple","appleText","appleSummary","externalPlan","externalText","fallback","configuration"],id:\.self) { route in
                LabeledContent(AITraceLabels.route(route),value:String(chats.filter { $0.route == route }.count))
            }
            Text(trAI("Chat-Vorgänge und HTTP-Aufrufe werden separat gezählt. Wartezeit auf Einwilligung, Siri und Rückblicke sind nicht enthalten.","Chat operations and HTTP calls are counted separately. Consent waiting time, Siri and recaps are excluded.")).font(.caption).foregroundStyle(.secondary)
        }
        if provider == .apple {
            let local = entries.filter { $0.stage == "appleText" }
            let summary = AIUsageSummary(local)
            Section(trAI("Apple Streaming · lokal","Apple streaming · on device")) {
                LabeledContent(trAI("Streams","Streams"),value:String(summary.count))
                LabeledContent(trAI("Median","Median"),value:duration(summary.medianSeconds))
                if let last = local.first {
                    LabeledContent(trAI("Erste Textausgabe","First text"),value:duration(last.firstText))
                    LabeledContent(trAI("Ergebnis","Result"),value:AITraceLabels.result(last.result))
                }
            }
        } else {
            let summary = AIUsageSummary(network)
            Section(trAI("Anbieter-Diagnose","Provider diagnostics")) {
                LabeledContent(trAI("Anfragen","Requests"),value:String(summary.count))
                LabeledContent(trAI("HTTP 200 / HTTP-Antworten","HTTP 200 / HTTP responses"),value:String(summary.httpSuccesses) + "/" + String(summary.httpReports))
                LabeledContent(trAI("Verarbeitung erfolgreich","Processing succeeded"),value:String(summary.successes) + "/" + String(summary.count))
                LabeledContent(trAI("Gemeldete Eingabetokens","Reported input tokens"),value:count(summary.reportedInput))
                LabeledContent(trAI("Gemeldete Ausgabetokens","Reported output tokens"),value:count(summary.reportedOutput))
                LabeledContent(trAI("Vollständige Tokenangaben","Complete token reports"),value:String(summary.tokenReports) + "/" + String(summary.count))
                LabeledContent(trAI("Body-Bytes übergeben / gelesen","Body bytes submitted / read"),value:String(summary.sentBytes) + " / " + String(summary.receivedBytes))
                LabeledContent(trAI("Median Antwortdauer","Median response time"),value:duration(summary.medianSeconds))
                LabeledContent(trAI("95. Perzentil","95th percentile"),value:duration(summary.p95Seconds))
                if !network.isEmpty {
                    Chart {
                        ForEach(Array(network.prefix(20))) { entry in
                            PointMark(x:.value("Zeit",entry.date),y:.value("s",entry.seconds))
                                .foregroundStyle(entry.result == "OK" ? Color.green : Color.orange)
                        }
                    }.frame(height:140)
                    .accessibilityLabel(trAI("Antwortdauer der letzten 20 Anfragen in Sekunden","Response time of the last 20 requests in seconds"))
                    Text(trAI("Grün: erfolgreich · Orange: sonstiger Ausgang","Green: success · Orange: other outcome")).font(.caption)
                }
                ForEach(network.prefix(10)) { entry in
                    VStack(alignment:.leading,spacing:4) {
                        Text(AITraceLabels.stage(entry.stage) + " · " + AITraceLabels.result(entry.result))
                        Text(entry.date.formatted() + " · " + duration(entry.seconds)).font(.caption).foregroundStyle(.secondary)
                        LabeledContent("HTTP",value:count(entry.http))
                        LabeledContent(trAI("Erste Textausgabe","First text"),value:duration(entry.firstText))
                        LabeledContent(trAI("Eingabe / Ausgabe","Input / output"),value:count(entry.inputTokens) + " / " + count(entry.outputTokens))
                        if let first = entry.firstText, let output = entry.outputTokens, entry.seconds > first, output > 0 {
                            LabeledContent(trAI("Ausgabe/s (Näherung)","Output/s (approximate)"),value:(Double(output)/(entry.seconds-first)).formatted(.number.precision(.fractionLength(1))))
                        }
                    }
                }
            }
        }
    }
}

private struct AIModelCosts: View {
    let entries: [ProviderAccess.Metric]
    let model: String
    @AppStorage private var estimateEnabled: Bool
    @AppStorage private var inputRate: Double
    @AppStorage private var outputRate: Double

    init(entries:[ProviderAccess.Metric],tag:String,model:String) {
        self.entries = entries
        self.model = model
        _estimateEnabled = AppStorage(wrappedValue:false,"ai.cost."+tag+".enabled")
        _inputRate = AppStorage(wrappedValue:0.0,"ai.cost."+tag+".input")
        _outputRate = AppStorage(wrappedValue:0.0,"ai.cost."+tag+".output")
    }
    private func estimate(_ component: Calendar.Component) -> String {
        guard let interval = Calendar.current.dateInterval(of:component,for:.now) else { return "—" }
        let cost = AICostEstimate(samples:entries.filter { interval.contains($0.date) },inputRate:inputRate,outputRate:outputRate)
        guard let amount = cost.amount else { return "—" }
        return amount.formatted(.currency(code:"EUR").precision(.fractionLength(2...6))) + " (" + String(cost.reports) + "/" + String(cost.requests) + ")"
    }

    var body: some View {
        let summary = AIUsageSummary(entries)
        Section(trAI("Ausgewähltes Modell","Selected model")) {
            LabeledContent(trAI("Modell","Model"),value:model)
            LabeledContent(trAI("Erfasste Generierungen","Recorded generations"),value:String(summary.count))
            LabeledContent(trAI("Gemeldete Eingabetokens","Reported input tokens"),value:summary.reportedInput.map(String.init) ?? "—")
            LabeledContent(trAI("Gemeldete Ausgabetokens","Reported output tokens"),value:summary.reportedOutput.map(String.init) ?? "—")
            Toggle(trAI("Kosten schätzen","Estimate costs"),isOn:$estimateEnabled)
            if estimateEnabled {
                LabeledContent(trAI("EUR / 1 Mio. Eingabetokens","EUR / 1M input tokens")) {
                    TextField("0",value:$inputRate,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent(trAI("EUR / 1 Mio. Ausgabetokens","EUR / 1M output tokens")) {
                    TextField("0",value:$outputRate,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent(trAI("Heute · Schätzung","Today · estimate"),value:estimate(.day))
                LabeledContent(trAI("Woche · Schätzung","Week · estimate"),value:estimate(.weekOfYear))
                LabeledContent(trAI("Monat · Schätzung","Month · estimate"),value:estimate(.month))
                Text(trAI("Manuell eingegebene EUR-Tarife, rückwirkend auf vorhandene vollständige Tokenberichte angewandt. Kein Rechnungsbetrag; Cache-, Reasoning-, Steuern und fehlende Messungen können abweichen.","Manually entered EUR rates, applied retrospectively to complete token reports. Not a bill; cache, reasoning, tax and missing measurements may differ.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct GatewayMonitor: View {
    let spec: ProviderRequest
    @State private var snapshot: GatewayDiagnostics?
    @State private var date: Date?
    @State private var status = ""
    @State private var busy = false
    @State private var confirm = false

    private func number(_ value:Int?) -> String { value.map(String.init) ?? "—" }
    private func memory(_ value:Int64?) -> String {
        value.map { ByteCountFormatter.string(fromByteCount:$0,countStyle:.memory) } ?? "—"
    }
    private func duration(_ value:Int?) -> String {
        value.map { String($0 / 86400) + " d " + String(($0 % 86400) / 3600) + " h " + String(($0 % 3600) / 60) + " min" } ?? "—"
    }
    var body: some View {
        Section(trAI("Privater Server · Momentaufnahme","Private server · snapshot")) {
            Button(trAI("Serverstatus abrufen","Fetch server status")) { confirm = true }.disabled(busy)
                .confirmationDialog(trAI("Authentifizierte Serverdiagnose abrufen?","Fetch authenticated server diagnostics?"),isPresented:$confirm) {
                    Button(trAI("Abrufen","Fetch")) { Task { await load() } }
                } message: { Text(trAI("Sendet den gespeicherten Schlüssel an den ausgewählten Gateway, keine Chat- oder Standortdaten.","Sends the stored key to the selected gateway, no chat or location data.")) }
            if busy { ProgressView() }
            if !status.isEmpty { Text(status).font(.caption) }
            if let date { LabeledContent(trAI("Gemessen","Measured"),value:date.formatted()) }
            if let snapshot {
                LabeledContent("Ollama",value:snapshot.ollama_reachable.map { $0 ? trAI("Erreichbar","Reachable") : trAI("Nicht erreichbar","Unreachable") } ?? "—")
                LabeledContent("CPU",value:snapshot.cpu_percent.map { $0.formatted(.number.precision(.fractionLength(1))) + " %" } ?? "—")
                LabeledContent(trAI("RAM verfügbar / gesamt","RAM available / total"),value:memory(snapshot.ram_available_bytes) + " / " + memory(snapshot.ram_total_bytes))
                LabeledContent(trAI("Server-Uptime","Host uptime"),value:duration(snapshot.host_uptime_s))
                LabeledContent(trAI("Gateway-Uptime","Gateway uptime"),value:duration(snapshot.gateway_uptime_s))
                LabeledContent(trAI("Aktive Generierungen","Active generations"),value:number(snapshot.active))
                LabeledContent(trAI("Seit Start angenommen","Accepted since restart"),value:number(snapshot.accepted))
                LabeledContent(trAI("Seit Start ausgelastet abgelehnt","Busy rejected since restart"),value:number(snapshot.busy_rejections))
                ForEach(snapshot.loaded_models ?? []) { model in
                    VStack(alignment:.leading,spacing:4) {
                        Text(model.id)
                        LabeledContent(trAI("Modellgröße","Model size"),value:memory(model.size_bytes))
                        LabeledContent(trAI("Modell-VRAM","Model VRAM"),value:memory(model.vram_bytes))
                        LabeledContent(trAI("Gemeldeter Laufzeitkontext","Reported runtime context"),value:number(model.context))
                    }.font(.caption)
                }
                Text(trAI("CPU: kurze Host-Messung. VRAM: geladene erlaubte Modelle, nicht gesamte GPU-Auslastung. Kein Hintergrund-Polling.","CPU: short host sample. VRAM: loaded allowed models, not total GPU utilization. No background polling.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func load() async {
        busy = true
        snapshot = nil
        date = nil
        status = ""
        defer { busy = false }
        do {
            let current = try ProviderAccess.request(diagnostics:true)
            guard current.scope == spec.scope else { throw ProviderAccess.Failure.disabled }
            snapshot = try await ProviderAccess.perform(current) { try GatewayDiagnostics.decode($0) }
            date = .now
        } catch { status = ProviderAccess.explanation(error) }
    }
}
