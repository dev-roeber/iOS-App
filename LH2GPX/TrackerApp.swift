import SwiftUI
import UIKit

@main
@MainActor
struct TrackerApp: App {
    @StateObject private var model: TrackerModel
    @StateObject private var sync: SyncModel
    @Environment(\.scenePhase) private var phase

    init() {
        let m = TrackerModel()
        let s = SyncModel()
        s.registerProcessingTask()
        _model = StateObject(wrappedValue: m)
        _sync = StateObject(wrappedValue: s)
    }

    private var preferredScheme: ColorScheme? {
        switch sync.state.settings["theme"] {
        case .string("dark"): return .dark
        case .string("light"): return .light
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            MainTabView(model: model)
                .tint(Color(red: 0.1, green: 0.45, blue: 0.28))
                .preferredColorScheme(preferredScheme)
                .environmentObject(sync)
                .onAppear {
                    DeviceKey.migrateIfNeeded()
                    sync.attach(model)
                }
        }
        .onChange(of: phase) { _, now in
            if now == .active {
                DeviceKey.migrateIfNeeded()
                Task { await sync.sync() }
            }
            if now == .background {
                sync.scheduleBackground()
            }
        }
        .backgroundTask(.appRefresh(SyncModel.taskID)) {
            await sync.sync()
            await sync.scheduleBackground()
        }
    }
}

@MainActor
struct MainTabView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            RecordingTabView(model: model)
                .tabItem { Label("Aufnahme", systemImage: model.tracking ? "record.circle.fill" : "location.fill") }
                .tag(0)

            MapTabView(model: model)
                .tabItem { Label("Karte", systemImage: "map.fill") }
                .tag(1)

            StatsTabView()
                .tabItem { Label("Statistik", systemImage: "chart.bar.fill") }
                .tag(2)

            AccountTabView(model: model)
                .tabItem { Label("Konto", systemImage: "person.crop.circle") }
                .badge(sync.waiting > 0 ? sync.waiting : 0)
                .tag(3)
        }
        .overlay(alignment: .top) {
            GlobalActivityOverlay()
        }
    }
}

// MARK: - Shared Formatting & Async Thumbnail

enum LHFormat {
    static func distance(_ metres: Double, miles: Bool) -> String {
        if !miles && metres < 1000 {
            return "\(Int(metres.rounded())) m"
        }
        let val = miles ? metres / 1609.344 : metres / 1000
        return val.formatted(.number.precision(.fractionLength(0...2))) + (miles ? " mi" : " km")
    }

    static func altitude(_ metres: Double, miles: Bool) -> String {
        if miles {
            let feet = metres * 3.28084
            return "\(Int(feet.rounded())) ft"
        }
        return "\(Int(metres.rounded())) m"
    }

    static func speed(_ kmh: Double, miles: Bool) -> String {
        let val = miles ? kmh / 1.609344 : kmh
        return val.formatted(.number.precision(.fractionLength(0...1))) + (miles ? " mph" : " km/h")
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return "\(h) h \(m) min" }
        if m > 0 { return "\(m) min \(s) s" }
        return "\(s) s"
    }

    static func modeName(_ raw: String) -> String {
        switch raw.uppercased() {
        case "WALKING", "ON_FOOT": return "Zu Fuß"
        case "RUNNING": return "Laufen"
        case "CYCLING", "ON_BICYCLE": return "Fahrrad"
        case "IN_PASSENGER_VEHICLE", "IN_VEHICLE", "DRIVING": return "Auto"
        case "IN_TRAIN", "TRAIN": return "Bahn"
        case "IN_BUS", "BUS": return "Bus"
        case "IN_TRAM", "IN_SUBWAY": return "ÖPNV"
        case "FLYING": return "Flugzeug"
        case "IN_FERRY", "BOATING": return "Boot"
        case "SKIING": return "Ski"
        case "HIKING": return "Wandern"
        default: return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func sourceName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "tracker": return "LH2GPX App"
        case "google": return "Google-Zeitachse"
        case "gpx": return "GPX-Import"
        case "mixed": return "Gemischt"
        default: return raw.capitalized
        }
    }
}

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 40 * 1024 * 1024
    }

    func load(url: URL, targetSize: CGFloat?) async -> UIImage? {
        let key = "\(url.path)#\(targetSize.map { Int($0) } ?? 0)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let loaded: UIImage? = await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: url), let raw = UIImage(data: data) else { return nil }
            guard let maxDim = targetSize else { return raw }
            let scale = min(1.0, (maxDim * 2) / max(raw.size.width, raw.size.height))
            if scale >= 1.0 { return raw }
            let sz = CGSize(width: max(1, raw.size.width * scale), height: max(1, raw.size.height * scale))
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            return UIGraphicsImageRenderer(size: sz, format: fmt).image { _ in
                raw.draw(in: CGRect(origin: .zero, size: sz))
            }
        }.value
        if let loaded { cache.setObject(loaded, forKey: key) }
        return loaded
    }
}

struct AsyncThumbnail: View {
    let file: URL
    let size: CGFloat?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                if let size {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 2))
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(.thinMaterial)
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
                .frame(width: size ?? 220, height: size ?? 180)
            }
        }
        .task(id: file) {
            image = await ThumbnailCache.shared.load(url: file, targetSize: size)
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage, Data?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.done(image, nil)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

extension View {
    func trackerCard() -> some View {
        padding(16).background(Color(uiColor: .secondarySystemGroupedBackground),
                               in: RoundedRectangle(cornerRadius: 20))
    }
}
