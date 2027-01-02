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

/// Request that the browser has not confirmed yet. Until then the app does not count as connected.
enum PendingRequest {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "de.devroeber.lh2gpx.web1",
         kSecAttrAccount as String: "request"]
    }
    static func read() -> WebPairing.Request? {
        var item = query
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(WebPairing.Request.self, from: data)
    }
    static func store(_ request: WebPairing.Request) -> Bool {
        remove()
        guard let data = try? JSONEncoder().encode(request) else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func remove() { SecItemDelete(query as CFDictionary) }
}

/// Pairing with the Webkonto: one request at a time, followed until the browser has answered.
@MainActor
final class PairLink: ObservableObject {
    static let shared = PairLink()

    enum Stage: Equatable { case none, sending, waiting(WebPairing.Request), connected, failed(String) }
    @Published private(set) var stage = Stage.none
    /// What the Webkonto says about this iPhone: name, account, permissions.
    @Published private(set) var device: WebPairing.Device?
    @Published private(set) var offline = false
    /// Disconnected in the browser while the key is still here.
    @Published private(set) var removed = false
    /// The sheet with the pairing steps, and the page "Webkonto".
    @Published var sheet = false
    @Published var page = false
    @Published var offered: String?

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    private init() { if let request = PendingRequest.read() { stage = .waiting(request) } }

    var pending: Bool { if case .waiting = stage { return true }; return false }
    /// Changes when `watch` has to start again.
    var watchKey: String { "\(pending) \(stage == .connected && device?.sync == false)" }

    func open(_ code: String? = nil) {
        if !pending && stage != .sending { stage = .none }
        offered = code
        page = true
        sheet = true
    }

    func send(code: String, name: String, sync: SyncModel) async {
        guard sync.store != nil else { stage = .failed("Der Speicher auf diesem iPhone ist noch nicht bereit. Versuche es gleich noch einmal."); return }
        guard stage != .sending, !pending, !sync.paired,
              let request = WebPairing.claim(code: code, name: name, model: UIDevice.current.model) else { return }
        stage = .sending
        device = nil
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { stage = .failed(WebPairing.refusal(status: status, data)); return }
            if let waiting = WebPairing.request(data, name: name) {
                guard PendingRequest.store(waiting) else { await give(up: waiting.key); return }
                stage = .waiting(waiting)
            } else if let key = WebPairing.token(data), DeviceKey.store(key) {
                // A server that cannot report the answer: as before, the key counts at once.
                connected(sync)
            } else {
                stage = .failed("Der Schlüssel konnte nicht gespeichert werden. Lehne die Anfrage im Browser ab und versuche es mit einem neuen Code.")
            }
        } catch { stage = .failed("Keine Verbindung zum Webkonto. Prüfe das Netz und scanne den Code noch einmal.") }
    }

    private func give(up key: Data) async {
        stage = .failed("Der Schlüssel konnte nicht gespeichert werden. Versuche es mit einem neuen Code.")
        await tell(key)
    }

    /// Runs while the app is open: waits for the answer of the browser, then for the permission to sync.
    func watch(_ sync: SyncModel) async {
        if stage == .none, let request = PendingRequest.read() { stage = .waiting(request); return }
        while !Task.isCancelled, case .waiting(let request) = stage {
            let asked = Date()
            let answer = await ask(request.key, wait: true)
            guard !Task.isCancelled, stage == .waiting(request) else { return }
            offline = answer == nil
            switch answer?.state {
            case .ready:
                guard DeviceKey.store(request.key) else {
                    PendingRequest.remove()
                    await give(up: request.key)
                    return
                }
                PendingRequest.remove()
                device = answer
                connected(sync)
                return
            case .gone:
                PendingRequest.remove()
                stage = .failed(request.expires > Date() ? "Die Anfrage wurde im Browser abgelehnt." : "Die Zeit ist abgelaufen. Erstelle im Browser einen neuen Code.")
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            case .pending, nil:
                // A long answer already took its time; otherwise do not ask more often than every 2 seconds.
                let rest = (answer == nil ? 4 : 2) - Date().timeIntervalSince(asked)
                if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
            }
        }
        for _ in 0..<36 where stage == .connected && device?.sync == false {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let key = DeviceKey.read() else { return }
            if let answer = await ask(key, wait: false), answer.state == .ready, answer.sync == true {
                // Its own task: the new state ends this one.
                Task { await sync.sync(manual: true) }
                device = answer
                return
            }
        }
    }

    private func connected(_ sync: SyncModel) {
        offline = false
        removed = false
        stage = .connected
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        sync.linkChanged()
        if device?.sync != false { Task { await sync.sync(manual: true) } }
    }

    func withdraw() {
        guard case .waiting(let request) = stage else { return }
        PendingRequest.remove()
        stage = .none
        Task { await tell(request.key) }
    }

    /// Asks once how the Webkonto sees this iPhone.
    func check() async {
        guard let key = DeviceKey.read(), let answer = await ask(key, wait: false), DeviceKey.read() == key else { return }
        removed = answer.state == .gone
        if !removed { device = answer }
    }

    /// Removes the key here and, if there is a connection, the device in the Webkonto.
    func disconnect(_ sync: SyncModel) throws {
        let key = DeviceKey.read()
        try sync.disconnect()
        removed = false
        device = nil
        stage = .none
        if let key { Task { await tell(key) } }
    }

    private func tell(_ key: Data) async {
        guard let request = WebPairing.withdraw(key) else { return }
        _ = try? await session.data(for: request)
    }
    private func ask(_ key: Data, wait: Bool) async -> WebPairing.Device? {
        guard let request = WebPairing.state(of: key, wait: wait), let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return WebPairing.device(data)
    }

    #if DEBUG
    /// Pictures of the steps: "-pairStage start|confirm|waiting|done|failed".
    func demo(_ name: String) {
        open(name == "confirm" ? "ABCDEFGHIJKLMNOP2345" : nil)
        switch name {
        case "waiting": stage = .waiting(.init(key: Data(), name: "Mein iPhone", check: "47", expires: Date().addingTimeInterval(272)))
        case "done": stage = .connected
        case "failed": stage = .failed("Die Anfrage wurde im Browser abgelehnt.")
        default: break
        }
    }
    #endif
}

// MARK: - Steps

/// Sheet with the steps: scan or type the code, send the request, compare the number, connected.
struct PairingSheet: View {
    @EnvironmentObject private var sync: SyncModel
    @ObservedObject private var pair = PairLink.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var code: String?
    @State private var typed = ""
    @State private var typing = false
    @State private var name = UIDevice.current.userInterfaceIdiom == .pad ? "Mein iPad" : "Mein iPhone"
    @State private var scanning = false
    @State private var note = ""
    @FocusState private var focused: Bool

    private var step: Int {
        switch pair.stage {
        case .none: return code == nil ? 0 : 1
        case .sending: return 1
        case .waiting: return 2
        case .connected: return 3
        case .failed: return 0
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    steps
                    content.frame(maxWidth: .infinity).transition(still ? .opacity : .push(from: .trailing))
                }
                .padding(20)
                .frame(maxWidth: 520).frame(maxWidth: .infinity)
                .animation(still ? nil : .snappy, value: step)
                .animation(still ? nil : .snappy, value: pair.stage)
            }
            .background(LHTheme.bg)
            .navigationTitle("Webkonto verbinden").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
        }
        .onAppear { take(pair.offered) }
        .onChange(of: pair.offered) { _, new in take(new) }
        .sheet(isPresented: $scanning) {
            NavigationStack {
                PairScanner { result in
                    scanning = false
                    code = result.flatMap { WebPairing.code($0, scanned: true) }
                    note = code == nil ? "Das war kein Code von LH2GPX. Scanne den QR-Code unter „Geräte verwalten“." : ""
                }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("QR-Code scannen").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { scanning = false } } }
            }
        }
    }

    private func take(_ offered: String?) {
        guard let offered else { return }
        code = offered
        pair.offered = nil
    }

    private var steps: some View {
        HStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { index in
                Capsule().fill(index <= step ? LHTheme.accent : LHTheme.line).frame(height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schritt \(step + 1) von 4")
    }

    @ViewBuilder private var content: some View {
        switch pair.stage {
        case .connected: connected
        case .waiting(let request): waiting(request)
        case .failed(let reason): failed(reason)
        case .none, .sending:
            if sync.paired { already } else if let code { confirm(code) } else { start }
        }
    }

    private func head(_ icon: String, _ color: Color, _ title: String, _ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 44, weight: .semibold)).foregroundStyle(color)
                .frame(width: 96, height: 96).background(color.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            Text(title).font(.title2.bold())
            Text(text).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func wide(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8) }
            .buttonStyle(.borderedProminent).foregroundStyle(LHTheme.onAccent)
    }

    // 1 Code
    private var start: some View {
        VStack(spacing: 20) {
            head("qrcode.viewfinder", LHTheme.accent, "Code scannen", "Den Code zeigt dir die Website auf einem anderen Bildschirm.")
            VStack(alignment: .leading, spacing: 14) {
                line(1, "Öffne im Browser lh2gpx.devroeber.de und melde dich an.")
                line(2, "Tippe auf „Meine Daten“ und „Geräte verwalten“.")
                line(3, "Tippe auf „QR-Code erstellen“ und scanne ihn hier.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .trackerCard()
            wide("QR-Code scannen", "qrcode.viewfinder") { Task { await scan() } }
            Text("Die Website ist auf diesem iPhone offen? Dann tippe dort auf „App auf diesem Handy öffnen“.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if typing {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Code mit 20 Zeichen", text: $typed)
                        .font(.body.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.characters)
                        .keyboardType(.asciiCapable).privacySensitive().focused($focused)
                        .submitLabel(.continue).onSubmit(useTyped)
                        .padding(12).background(LHTheme.surface2, in: RoundedRectangle(cornerRadius: 12))
                    HStack {
                        Text("\(min(typed.filter { !$0.isWhitespace && $0 != "-" }.count, 99)) von 20").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        Spacer()
                        Button("Weiter", action: useTyped).buttonStyle(.bordered).disabled(cleaned == nil)
                    }
                }
                .trackerCard()
            } else {
                Button("Code eintippen") { typing = true; focused = true }
            }
            if !note.isEmpty { Label(note, systemImage: "info.circle").font(.subheadline).foregroundStyle(LHTheme.danger) }
        }
    }

    private var cleaned: String? { WebPairing.code(typed.filter { !$0.isWhitespace && $0 != "-" }, scanned: false) }
    private func useTyped() { if let cleaned { code = cleaned; typed = ""; note = "" } }

    private func line(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.subheadline.bold()).foregroundStyle(LHTheme.accent)
                .frame(width: 26, height: 26).background(LHTheme.accentSoft, in: Circle())
            Text(text).font(.subheadline)
        }
    }

    // 2 Request
    private func confirm(_ code: String) -> some View {
        VStack(spacing: 20) {
            head("link", LHTheme.accent, "Mit deinem Webkonto verbinden?", "Nimm nur einen Code aus deinem eigenen Konto. Danach bestätigst du im Browser.")
            VStack(alignment: .leading, spacing: 8) {
                Text("Name dieses Geräts").font(.caption).foregroundStyle(.secondary)
                TextField("Gerätename", text: $name).submitLabel(.done)
                    .padding(12).background(LHTheme.surface2, in: RoundedRectangle(cornerRadius: 12))
                Text("So steht es später in deiner Geräteliste. Es wird nur der Name und das Modell gesendet, keine Aufnahme startet.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .trackerCard()
            wide(pair.stage == .sending ? "Wird gesendet …" : "Anfrage senden", "paperplane.fill") {
                Task { await pair.send(code: code, name: name, sync: sync); self.code = nil }
            }
            .disabled(pair.stage == .sending || WebPairing.claim(code: code, name: name) == nil)
            Button("Anderen Code nehmen") { self.code = nil }.disabled(pair.stage == .sending)
        }
    }

    // 3 Waiting
    private func waiting(_ request: WebPairing.Request) -> some View {
        VStack(spacing: 20) {
            TimelineView(.periodic(from: .now, by: 1)) { moment in
                let left = max(0, request.expires.timeIntervalSince(moment.date))
                VStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(LHTheme.line, lineWidth: 8)
                        Circle().trim(from: 0, to: min(1, left / 300)).stroke(LHTheme.accent, style: .init(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90)).animation(still ? nil : .linear(duration: 1), value: left)
                        if let check = request.check {
                            Text(check).font(.system(size: 76, weight: .bold, design: .rounded)).monospacedDigit()
                        } else {
                            Image(systemName: "hourglass").font(.system(size: 54, weight: .semibold)).foregroundStyle(LHTheme.accent)
                        }
                    }
                    .frame(width: 190, height: 190)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(request.check.map { "Prüfzahl \($0)" } ?? "Warte auf Bestätigung")
                    Text(left > 0 ? "Noch \(Int(left) / 60):\(String(format: "%02d", Int(left) % 60))" : "Zeit abgelaufen")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Text("Bestätige im Browser").font(.title2.bold())
            Text(request.check == nil ? "Im Browser steht jetzt „\(request.name)“. Tippe dort auf „Gerät bestätigen“."
                 : "Dort steht jetzt „\(request.name)“ mit derselben Zahl. Stimmt sie, tippe auf „Gerät bestätigen“.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            if pair.offline { Label("Kein Netz, es geht von selbst weiter", systemImage: "wifi.slash").font(.subheadline).foregroundStyle(.orange) }
            Button("Anfrage zurückziehen", role: .destructive) { pair.withdraw() }
        }
    }

    // 4 Connected
    private var connected: some View {
        VStack(spacing: 20) {
            head("checkmark", .green, "Verbunden",
                 pair.device?.account.map { "Dieses iPhone gehört jetzt zum Webkonto „\($0)“." } ?? "Dieses iPhone gehört jetzt zu deinem Webkonto.")
            Label(pair.device?.sync == false ? "Erlaube im Browser noch „App-Abgleich“, dann geht es los." : "Der erste Abgleich läuft schon.",
                  systemImage: pair.device?.sync == false ? "hand.raised.fill" : "arrow.triangle.2.circlepath")
                .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).trackerCard()
            wide("Abgleich ansehen", "arrow.right") { dismiss() }
        }
    }

    private func failed(_ reason: String) -> some View {
        VStack(spacing: 20) {
            head("xmark", LHTheme.danger, "Nicht verbunden", reason)
            wide("Neu scannen", "qrcode.viewfinder") { code = nil; pair.open(); Task { await scan() } }
            Button("Zum Anfang") { code = nil; pair.open() }
        }
    }

    private var already: some View {
        VStack(spacing: 20) {
            head("checkmark.seal.fill", .green, "Schon verbunden", "Trenne dieses iPhone zuerst auf der Seite „Webkonto“, wenn du es mit einem anderen Konto verbinden willst.")
            wide("Fertig", "checkmark") { dismiss() }
        }
    }

    private func scan() async {
        note = ""
        guard DataScannerViewController.isSupported, await AVCaptureDevice.requestAccess(for: .video),
              DataScannerViewController.isAvailable else {
            note = "Die Kamera ist nicht verfügbar. Erlaube sie in den iOS-Einstellungen oder tippe den Code ein."
            typing = true
            return
        }
        scanning = true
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
