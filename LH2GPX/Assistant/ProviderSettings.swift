import SwiftUI
import LH2GPXCore

private func trAI(_ de: String, _ en: String) -> String {
    Locale.current.language.languageCode == .german ? de : en
}

struct ProviderSettings: View {
    @AppStorage(ProviderAccess.enabledKey) private var enabled = true
    @AppStorage(ProviderAccess.choiceKey) private var provider = AIProvider.apple
    @AppStorage(ProviderAccess.budgetKey) private var limit = 128
    @AppStorage(ProviderAccess.textBudgetKey) private var textLimit = 4096
    @AppStorage(ProviderAccess.telemetryKey) private var telemetry = Data()
    @AppStorage(ProviderAccess.usageKey) private var usage = 0
    @AppStorage(ProviderAccess.grantKey) private var grant = ""
    @State private var failed = false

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
            if enabled && provider != .apple {
                let entries = ((try? JSONDecoder().decode([ProviderAccess.Metric].self,from:telemetry)) ?? []).filter { $0.provider == provider.rawValue && $0.date >= Date().addingTimeInterval(-30 * 86400) }
                Section(trAI("KI-Diagnose · letzte 30 Tage","AI diagnostics · last 30 days")) {
                    LabeledContent(trAI("Anfragen (max. 100 gespeichert)","Requests (max. 100 stored)"), value:String(entries.count))
                    LabeledContent(trAI("HTTP-Erfolg","HTTP success"), value:String(entries.filter { $0.http == 200 }.count))
                    LabeledContent(trAI("Verarbeitung erfolgreich","Processing succeeded"), value:String(entries.filter { $0.result == "OK" }.count))
                    LabeledContent(trAI("Fehler / unvollständig","Errors / incomplete"), value:String(entries.filter { $0.result != "OK" }.count))
                    let tokenReports = entries.filter { $0.inputTokens != nil && $0.outputTokens != nil }
                    LabeledContent(trAI("Gemeldete Tokens gesamt","Reported total tokens"),value:tokenReports.isEmpty ? "—" : String(tokenReports.reduce(0) { $0 + ($1.inputTokens ?? 0) + ($1.outputTokens ?? 0) }))
                    LabeledContent(trAI("Anfragen mit Tokenangabe","Requests reporting tokens"),value:"\(tokenReports.count)/\(entries.count)")
                    if let last = entries.first {
                        LabeledContent(trAI("Letzte Anfrage","Last request"),value:last.date.formatted())
                        LabeledContent(trAI("Dauer","Duration"),value:last.seconds.formatted(.number.precision(.fractionLength(2))) + " s")
                        if let first = last.firstText { LabeledContent(trAI("Erste Textausgabe","First text"),value:first.formatted(.number.precision(.fractionLength(3))) + " s") }
                        LabeledContent("HTTP",value:last.http.map(String.init) ?? "—")
                        LabeledContent(trAI("Ergebnis","Result"),value:last.result)
                        LabeledContent(trAI("Daten gesendet / empfangen","Sent / received"),value:"\(last.sentBytes) / \(last.receivedBytes) B")
                        LabeledContent(trAI("Eingabe / Ausgabe","Input / output"),value:(last.inputTokens.map(String.init) ?? "—") + " / " + (last.outputTokens.map(String.init) ?? "—"))
                        if let first = last.firstText, let output = last.outputTokens, last.seconds > first, output > 0 {
                            LabeledContent(trAI("Ausgabe/s (Näherung)","Output/s (approximate)"),value:(Double(output) / (last.seconds - first)).formatted(.number.precision(.fractionLength(1))))
                        }
                        if let reason = last.finishReason { LabeledContent(trAI("Abschlussgrund","Finish reason"),value:reason) }
                    }
                    ForEach(entries.prefix(10)) { entry in
                        VStack(alignment:.leading) {
                            Text(entry.stage + " · " + entry.result)
                            Text(entry.date.formatted() + " · " + entry.seconds.formatted(.number.precision(.fractionLength(2))) + " s").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button(trAI("Diagnoseverlauf löschen","Delete diagnostic history"),role:.destructive) { ProviderAccess.clearMetrics() }
                }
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
        .onChange(of:provider) { ProviderAccess.revoke() }
        .onChange(of:enabled) { ProviderAccess.revoke() }
        .onChange(of:limit) { ProviderAccess.revoke() }
        .onChange(of:textLimit) { ProviderAccess.revoke() }
    }
}

private struct EndpointSettings: View {
    let provider: AIProvider
    @AppStorage private var server: String
    @AppStorage private var model: String
    @State private var secret = ""
    @State private var models = [String]()
    @State private var status = ""
    @State private var probe = false
    @State private var generationProbe = false
    @State private var probeText = ""
    @State private var busy = false

    init(provider: AIProvider) {
        self.provider = provider
        _server = AppStorage(wrappedValue:"",ProviderAccess.serverKey(provider))
        _model = AppStorage(wrappedValue:"",ProviderAccess.modelKey(provider))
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
                    ForEach(models,id:\.self) { id in Button(id) { model = id } }
                }
            }
        } footer: {
            Text(trAI("Nur vertrauenswürdige HTTPS-Adressen ohne Zugangsdaten verwenden. Eigene Server brauchen eine kompatible Chat-API. Nicht jedes gelistete Modell unterstützt sie.",
                      "Use trusted HTTPS URLs without credentials. Custom servers require a compatible chat API. Some listed models may not support it."))
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .onChange(of:server) { secret = ""; models = []; status = ""; ProviderAccess.revoke() }
        .onChange(of:model) { ProviderAccess.revoke() }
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
                _ = try await ProviderAccess.perform(plan) { data in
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
        models = []
        do {
            let spec = try ProviderAccess.request()
            guard spec.provider == provider else { return }
            let found = try await ProviderAccess.perform(spec) { try spec.models($0) }
            guard try ProviderAccess.request().account == spec.account else { return }
            models = found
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
                    if item.spec.mode == .text { Text(trAI("Freie KI-Antwort: keine Standortdatenbank, keine früheren Nachrichten. Ergebnisse sind nicht als Standortfakten geprüft.","Free-form AI answer: no location database or previous messages. Results are not verified location facts.")) }
                    Text(trAI("Der Anbieter erhält deine Frage samt enthaltenen persönlichen Angaben und ggf. den API-Schlüssel. Er kann Daten speichern und Kosten berechnen. GPS-Verlauf und frühere Nachrichten bleiben lokal.",
                              "The provider receives your question including any personal details and the API key if set. It may retain data and charge fees. GPS history and previous messages stay local."))
                    Text(String(decoding:item.spec.payload ?? Data(),as:UTF8.self)).font(.caption.monospaced()).textSelection(.enabled)
                }
                Section {
                    Button(trAI("Einmal senden","Send once")) { model.approve(item,.once) }
                    Button(trAI("Für diesen Chat erlauben","Allow for this chat")) { model.approve(item,.chat) }
                    Button(trAI("Bis zum Widerruf erlauben","Allow until revoked")) { model.approve(item,.always) }
                    Button(trAI("Abbrechen","Cancel"),role:.cancel) { model.pending = nil }
                } footer: {
                    Text(trAI("Bei längerer Freigabe werden weitere freie Fragen ohne Vorschau gesendet. Widerruf unter Mehr → KI-Anbieter und Datenschutz.",
                              "Extended permissions send future free-form questions without preview. Revoke in More → AI and privacy."))
                }
            }.navigationTitle(trAI("Sendevorschau","Send preview"))
        }
    }
}
