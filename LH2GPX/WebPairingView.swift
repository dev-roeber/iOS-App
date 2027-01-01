import SwiftUI
import AVFoundation
import VisionKit
import Security

enum DeviceKey {
    static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "de.devroeber.lh2gpx.web1",
         kSecAttrAccount as String: "tracker"]
    }
    static func read() -> Data? {
        var item = query
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
    static var absent: Bool { SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: Bool?
    /// Views ask for this on every drawing, and each question to the keychain goes to another process.
    static var present: Bool {
        lock.lock(); defer { lock.unlock() }
        if let known { return known }
        switch SecItemCopyMatching(query as CFDictionary, nil) {
        case errSecSuccess: known = true
        case errSecItemNotFound: known = false
        default: return false // Locked before the first unlock: ask again.
        }
        return known ?? false
    }
    private static func forget() { lock.lock(); known = nil; lock.unlock() }
    static func store(_ token: Data) -> Bool {
        defer { forget() }
        guard absent else { return false }
        var item = query
        item[kSecValueData as String] = token
        // Accessible after first unlock so background live tracking and BGTasks work with locked screen.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    /// Migrates existing keys stored with WhenUnlocked to AfterFirstUnlock while the device is unlocked.
    static func migrateIfNeeded() {
        let migratedKey = "deviceKey.afterFirstUnlock.v1"
        guard !UserDefaults.standard.bool(forKey: migratedKey), present else { return }
        let attrs = [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, attrs as CFDictionary) == errSecSuccess {
            UserDefaults.standard.set(true, forKey: migratedKey)
        }
    }
    static func remove() -> Bool {
        defer { forget() }
        UserDefaults.standard.removeObject(forKey: "deviceKey.afterFirstUnlock.v1")
        return SecItemDelete(query as CFDictionary) == errSecSuccess
    }
}

struct WebPairingView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    private var canDisconnect: Bool {
        !model.tracking && model.liveWaiting == 0 && !model.singleSending && !model.measuring &&
            !sync.running && sync.loadingStatsYear == nil && sync.activity?.state != .running
    }

    @State private var input = ""
    @State private var name = "Mein iPhone"
    @State private var scanning = false
    @State private var approving = false
    @State private var removing = false
    @State private var busy = false
    @State private var stored = DeviceKey.present
    @State private var message = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Form {
            Section {
                Label("lh2gpx.devroeber.de", systemImage: "lock.shield")
                Text("Beim Verbinden bleibt dein Standort privat. Das Verbinden startet keine Aufnahme.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if stored {
                Section("Zugang auf diesem iPhone gespeichert") {
                    Text("Öffne auf der Website „Meine Daten“ und dann „Geräte verwalten“. Aktualisiere die Liste und bestätige dein iPhone, falls nötig.")
                    Button("Gerät trennen", role: .destructive) { removing = true }
                        .disabled(!canDisconnect)
                    if !canDisconnect { Text("Beende die Aufnahme und warte auf laufende Übertragungen.") }
                }
            } else {
                Section("1 · Einmalcode") {
                    Text("Öffne „Meine Daten“ auf der Website. Tippe auf „Geräte verwalten“ und dann auf „QR-Code erstellen“.")
                    Button { Task { await scan() } } label: {
                        Label("QR-Code scannen", systemImage: "qrcode.viewfinder")
                    }
                    SecureField("Oder Code eingeben", text: $input)
                        .autocorrectionDisabled().textInputAutocapitalization(.characters)
                        .keyboardType(.asciiCapable).privacySensitive()
                    if !input.isEmpty {
                        Text(WebPairing.code(input, scanned: false) == nil ?
                             "Erwartet werden 20 Zeichen aus A–Z und 2–7." : "Codeformat erkannt")
                            .font(.caption)
                    }
                }
                Section {
                    TextField("Gerätename", text: $name)
                    Button("Kopplung prüfen") { approving = true }
                        .disabled(WebPairing.claim(code: input, name: name) == nil)
                    if busy { ProgressView("Anfrage läuft …") }
                } header: { Text("2 · Gerät benennen") } footer: {
                    Text("Wähle einen Namen mit bis zu 48 Zeichen. Bestätige ihn danach auf der Website.")
                }
            }
            if !message.isEmpty { Section { Text(message) } }
        }
        .disabled(busy)
        .navigationTitle("LH2GPX Web")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Mit der Website verbinden?", isPresented: $approving) {
            Button("Abbrechen", role: .cancel) {}
            Button("Anfrage senden") { Task { await claim() } }
        } message: {
            Text("Einmalcode und Gerätename „\(name)“ an lh2gpx.devroeber.de senden? Verwende nur einen Code aus deinem eigenen Konto.")
        }
        .alert("Schlüssel entfernen?", isPresented: $removing) {
            Button("Abbrechen", role: .cancel) {}
            Button("Entfernen", role: .destructive) {
                guard canDisconnect else { return }
                do { try sync.disconnect(); stored = false; message = "" }
                catch { message = "Trennen fehlgeschlagen. Speicher und Übertragungen prüfen." }
            }
        } message: {
            Text("Die bisherigen Webdaten und ausstehenden Uploads sind danach nicht mehr in der App zugänglich. Vorher sichern. Entferne das Gerät auch auf der Website.")
        }
        .sheet(isPresented: $scanning) {
            NavigationStack {
                PairScanner { result in
                    scanning = false
                    input = result.flatMap { WebPairing.code($0, scanned: true) } ?? ""
                    message = input.isEmpty ? "Kein gültiger LH2GPX-Code. Bitte erneut scannen oder manuell eingeben." : ""
                }
                .navigationTitle("QR-Code scannen").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Abbrechen") { scanning = false } }
            }
        }
        .onChange(of: phase) { _, value in
            if value == .background { input = ""; scanning = false; approving = false }
        }
    }

    @MainActor private func scan() async {
        guard DataScannerViewController.isSupported,
              await AVCaptureDevice.requestAccess(for: .video),
              DataScannerViewController.isAvailable else {
            message = "Kamera nicht verfügbar. Prüfe den Kamerazugriff oder gib den Code manuell ein."
            return
        }
        input = ""
        message = ""
        scanning = true
    }

    @MainActor private func claim() async {
        guard sync.store != nil else { message = "Lokaler Datenspeicher nicht verfügbar."; return }
        guard !busy, !stored, let request = WebPairing.claim(code: input, name: name) else { return }
        busy = true
        defer { busy = false }
        input = ""
        message = ""
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200:
                guard let key = WebPairing.token(data), DeviceKey.store(key) else {
                    message = "Schlüssel nicht gespeichert. Anfrage nicht bestätigen. Erstelle einen neuen Code."
                    return
                }
                stored = true
                message = "Anfrage gesendet. Bestätige das Gerät auf der Website und erlaube den App-Abgleich."
            case 404: message = "Die Kopplung ist auf dem Server noch nicht freigeschaltet."
            case 409: message = "Code ungültig, abgelaufen oder bereits verwendet."
            case 429: message = "Zu viele Versuche. Bitte später erneut versuchen."
            default: message = "Anfrage abgelehnt. Bitte neuen Code erstellen."
            }
        } catch { message = "Verbindung fehlgeschlagen. Prüfe das Netzwerk und erstelle einen neuen Code." }
    }
}

private struct PairScanner: UIViewControllerRepresentable {
    let finish: (String?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                               recognizesMultipleItems: false, isHighlightingEnabled: true)
        let delegate = context.coordinator
        scanner.delegate = delegate
        DispatchQueue.main.async {
            guard scanner.delegate != nil else { return }
            do { try scanner.startScanning() } catch { delegate.stop(nil) }
        }
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.delegate = nil
        scanner.stopScanning()
    }
    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var finish: ((String?) -> Void)?
        init(_ finish: @escaping (String?) -> Void) { self.finish = finish }
        func stop(_ result: String?) { let action = finish; finish = nil; action?(result) }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for case .barcode(let barcode) in addedItems {
                scanner.stopScanning()
                stop(barcode.payloadStringValue)
                break
            }
        }
        func dataScanner(_ scanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            stop(nil)
        }
    }
}
