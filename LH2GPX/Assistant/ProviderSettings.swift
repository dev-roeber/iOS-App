import SwiftUI
import LH2GPXCore

private func trAI(_ de: String, _ en: String) -> String {
    Locale.current.language.languageCode == .german ? de : en
}

struct ProviderSettings: View {
    @AppStorage(ProviderAccess.enabledKey) private var enabled = true
    @AppStorage(ProviderAccess.choiceKey) private var provider = AIProvider.apple
    @AppStorage(ProviderAccess.budgetKey) private var limit = 128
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
                    Stepper(trAI("Antwortlimit","Output limit") + " · \(limit) Tokens",value:$limit,in:64...256,step:32)
                    if usage > 0 { Text(trAI("Letzter gemeldeter Verbrauch","Last reported usage") + " · \(usage) Tokens") }
                } footer: {
                    Text(trAI("Kosten hängen vom Tarif und den Ein- und Ausgabetokens ab. Bei Fehlern wird lokal ausgewertet.",
                              "Charges depend on provider rates and input and output tokens. Errors fall back to local processing."))
                }
            }
            Section {
                if !grant.isEmpty { Text(trAI("Dauerfreigabe aktiv","Persistent permission active")) }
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
            if !status.isEmpty { Text(status).font(.footnote) }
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

    private func load() async {
        busy = true
        defer { busy = false }
        models = []
        do {
            let spec = try ProviderAccess.request()
            guard spec.provider == provider else { return }
            let data = try await ProviderAccess.perform(spec)
            guard try ProviderAccess.request().account == spec.account else { return }
            models = try spec.models(data)
            status = trAI("Modelle gefunden","Models found") + " · \(models.count)"
        } catch { status = trAI("Server und Schlüssel prüfen","Check server and key") }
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
