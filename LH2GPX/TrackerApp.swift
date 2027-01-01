import ImageIO
import SwiftUI
import UIKit

@main
@MainActor
struct TrackerApp: App {
    @StateObject private var model: TrackerModel
    @StateObject private var sync: SyncModel
    @Environment(\.scenePhase) private var phase
    @State private var selectedTab: Int
    @StateObject private var notices: NoticeCenter
    private let widgets: WidgetBridge

    init() {
        let m = TrackerModel()
        let s = SyncModel()
        s.registerProcessingTask()
        // Here and not in a view: iOS may start the app in the background without showing one.
        DeviceKey.migrateIfNeeded()
        m.usesMiles = { [weak s] in s?.usesMiles ?? false }
        // Before attach: continuing a recording may already report something.
        let n = NoticeCenter(model: m, sync: s)
        _notices = StateObject(wrappedValue: n)
        s.attach(m)
        widgets = WidgetBridge(model: m, sync: s)
        var tab = 0
        #if DEBUG
        // Used by scripts/simulator-recording.sh and scripts/store-screenshots.sh.
        if ProcessInfo.processInfo.arguments.contains("-startRecording") { m.start() }
        if ProcessInfo.processInfo.arguments.contains("-pause") {
            Task {
                try? await Task.sleep(for: .seconds(15))
                m.pause()
                try? await Task.sleep(for: .seconds(15))
                m.resume()
            }
        }
        if let file = UserDefaults.standard.string(forKey: "importFile") {
            Task { _ = await s.importFile(url: URL(fileURLWithPath: file)) }
        }
        tab = UserDefaults.standard.integer(forKey: "tab")
        // "-openLink list", "-openLink log" or a link of a notice.
        if let link = UserDefaults.standard.string(forKey: "openLink") {
            n.target = link == "log" ? m.logs.all().first.map { .log($0.id) } : NoticeCenter.target(of: link) ?? .list
        }
        #endif
        _selectedTab = State(initialValue: tab)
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
            MainTabView(model: model, selectedTab: $selectedTab)
                .id(sync.workspaceID)
                .tint(LHTheme.accent)
                .preferredColorScheme(preferredScheme)
                .environmentObject(sync)
                .environmentObject(notices)
                .onOpenURL { url in
                    // From a widget or the Live Activity, for example lh2gpx://karte.
                    if url.scheme == "lh2gpx" {
                        selectedTab = ["aufnahme": 0, "karte": 1, "statistik": 2][url.host() ?? ""] ?? 0
                        return
                    }
                    guard url.isFileURL else { return }
                    Task {
                        let accessing = url.startAccessingSecurityScopedResource()
                        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                        _ = await sync.importFile(url: url)
                    }
                }
        }
        .onChange(of: phase) { _, now in
            if now == .active {
                DeviceKey.migrateIfNeeded()
                sync.recover()
                model.updateLiveActivity(now: true)
                widgets.refresh()
                notices.refresh()
                Task {
                    await model.refreshNotificationStatus()
                    await sync.sync()
                }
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
    @EnvironmentObject private var notices: NoticeCenter
    @Binding var selectedTab: Int
    #if DEBUG
    // Launch arguments of the scripts: "-tab 1", "-showLocal YES" with "-page share|splits|days", "-showWidgets YES".
    @State private var shown: LocalRecording?
    #endif

    var body: some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "showWidgets") { WidgetGallery() } else { tabs
            .task {
                guard UserDefaults.standard.bool(forKey: "showLocal"), let store = sync.store else { return }
                shown = store.localRecordings().last
            }
            .fullScreenCover(item: $shown) { DebugPage(recording: $0) }
        }
        #else
        tabs
        #endif
    }

    private var tabs: some View {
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
        .sheet(item: $notices.target) { NoticeTargetView(target: $0, model: model).id($0.id) }
        .overlay(alignment: .bottom) {
            GlobalActivityOverlay()
                .padding(.bottom, 64)
        }
    }
}

#if DEBUG
private struct DebugPage: View {
    let recording: LocalRecording
    @State private var data: TrackInsightData?

    var body: some View {
        NavigationStack {
            switch UserDefaults.standard.string(forKey: "page") {
            case "days": DaysView()
            case "share": if let data { SharePictureView(data: data, title: "Runde am See") }
            case "splits": if let data { ScrollView { VStack(spacing: 16) { SplitsCard(insights: data.insights, miles: false) }.padding() } }
            default: LocalRecordingView(recording: recording)
            }
        }
        .task { data = await TrackInsightData.make(recording.points, miles: false) }
    }
}
#endif

// MARK: - Async Thumbnail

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
            guard let maxDim = targetSize else { return UIImage(contentsOfFile: url.path) }
            // Decodes only the small version instead of the whole photo.
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Int(maxDim * 4)
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: small)
        }.value
        if let loaded {
            let pixels = Int(loaded.size.width * loaded.scale * loaded.size.height * loaded.scale)
            cache.setObject(loaded, forKey: key, cost: pixels * 4)
        }
        return loaded
    }
}

struct AsyncThumbnail: View {
    let file: URL
    let size: CGFloat?
    var bordered: Bool = false
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                if let size {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay {
                            if bordered {
                                RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 2)
                            }
                        }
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
        padding(16)
            .background(LHTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(LHTheme.line, lineWidth: 1))
    }
}
