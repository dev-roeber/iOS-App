import Combine
import RealityKit
import SwiftUI
import UIKit

// "Höhenrelief" of a track and "Jahresgebirge", both to be turned with the finger.

/// A model on a plate. Dragging turns and tilts it, two fingers bring it closer.
struct ReliefScene: UIViewRepresentable {
    /// Builds the model again when it changes.
    let id: String
    let label: String
    /// The part named "grow" rises from the plate once.
    let build: (UITraitCollection) -> Entity
    var onTap: ((String) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme

    final class SceneView: ARView {
        var onLayout: ((CGSize) -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?(bounds.size)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SceneView {
        // Without AR: neither camera nor motion sensors are used.
        let view = SceneView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        let c = context.coordinator
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(c.turning)
        anchor.addChild(c.camera)
        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.look(at: .zero, from: [6, 9, 7], relativeTo: nil)
        anchor.addChild(sun)
        view.scene.addAnchor(anchor)
        view.onLayout = { [weak c] in c?.fit($0) }
        view.addGestureRecognizer(UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan)))
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch)))
        view.addGestureRecognizer(UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap)))
        view.isAccessibilityElement = true
        view.accessibilityTraits = .image
        c.turns = !still
        c.updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak c] event in
            MainActor.assumeIsolated { c?.advance(event.deltaTime) }
        }
        c.place()
        return view
    }

    func updateUIView(_ view: SceneView, context: Context) {
        let c = context.coordinator
        c.onTap = onTap
        view.accessibilityLabel = label
        let wanted = "\(id) \(scheme)"
        guard c.shown != wanted else { return }
        c.shown = wanted
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        view.environment.background = .color(UIColor(LHTheme.bg).resolvedColor(with: traits))
        for child in Array(c.turning.children) { child.removeFromParent() }
        let model = build(traits)
        c.turning.addChild(model)
        guard !still, let part = model.findEntity(named: "grow") else { return }
        part.scale.y = 0.02
        var full = part.transform
        full.scale.y = 1
        part.move(to: full, relativeTo: model, duration: 1.1, timingFunction: .easeOut)
    }

    static func dismantleUIView(_ view: SceneView, coordinator: Coordinator) {
        coordinator.updates?.cancel()
        coordinator.updates = nil
        view.onLayout = nil
        view.scene.anchors.removeAll()
    }

    @MainActor
    final class Coordinator: NSObject {
        let turning = Entity(), camera = PerspectiveCamera()
        var shown: String?
        var turns = false
        var updates: (any Cancellable)?
        var onTap: ((String) -> Void)?
        private var yaw: Float = -0.5, pitch: Float = 0.62, distance: Float = 20

        /// The model has to fit into the narrower side, which is seen at 40 degrees.
        func fit(_ size: CGSize) {
            guard size.width > 0, size.height > 0 else { return }
            let half = tan(20 * Float.pi / 180) * max(1, Float(size.height / size.width))
            camera.camera.fieldOfViewInDegrees = min(100, 2 * atan(half) * 180 / .pi)
        }

        func advance(_ seconds: TimeInterval) {
            guard turns else { return }
            yaw += Float(min(0.1, seconds)) * 2 * .pi / 48
            turning.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
        }

        func place() {
            turning.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
            camera.look(at: .zero, from: [0, sin(pitch) * distance, cos(pitch) * distance], relativeTo: nil)
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            turns = false
            let way = gesture.translation(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)
            yaw += Float(way.x) * 0.008
            pitch = min(1.5, max(0.08, pitch + Float(way.y) * 0.006))
            place()
        }

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            turns = false
            distance = min(34, max(7, distance / Float(max(0.2, gesture.scale))))
            gesture.scale = 1
            place()
        }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? ARView else { return }
            turns = false
            if let name = view.entity(at: gesture.location(in: view))?.name, name.hasPrefix("day") { onTap?(name) }
        }
    }

    // MARK: Parts

    static func material(_ color: UIColor) -> SimpleMaterial { SimpleMaterial(color: color, roughness: 0.85, isMetallic: false) }

    /// The upper side lies at height 0.
    static func plate(width: Float, depth: Float, _ traits: UITraitCollection) -> Entity {
        let plate = ModelEntity(mesh: .generateBox(size: [width, 0.18, depth], cornerRadius: 0.08),
                                materials: [material(UIColor(LHTheme.surface2).resolvedColor(with: traits))])
        plate.position.y = -0.1
        return plate
    }

    /// Lies flat on the plate and can be read from the front.
    static func letters(_ text: String, size: CGFloat, _ traits: UITraitCollection) -> Entity {
        let entity = ModelEntity(mesh: .generateText(text, extrusionDepth: 0.01, font: .systemFont(ofSize: size, weight: .semibold)),
                                 materials: [UnlitMaterial(color: UIColor(LHTheme.ink2).resolvedColor(with: traits))])
        entity.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        return entity
    }
}

// MARK: - Relief of a track

struct TrackReliefView: View {
    let relief: TrackRelief
    let title: String
    let miles: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ReliefScene(id: title, label: "Drehbares Höhenrelief der Strecke, Höhe \(relief.factor)-fach", build: node)
                .ignoresSafeArea(edges: .bottom)
                .background(LHTheme.bg)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 8) {
                        HStack(spacing: 14) {
                            Label(LHFormat.altitude(relief.lowest, miles: miles), systemImage: "arrow.down.to.line")
                            Label(LHFormat.altitude(relief.highest, miles: miles), systemImage: "arrow.up.to.line")
                            Text("Höhe \(relief.factor)-fach").foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        TempoLegend()
                        Text("Ziehen dreht, zwei Finger vergrößern. Grün ist der Start, Rot das Ziel.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .padding()
                }
                .navigationTitle("Höhenrelief")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
    }

    private func node(_ traits: UITraitCollection) -> Entity {
        let size: Float = 10, root = Entity(), band = Entity()
        let depth = max(1.5, Float(relief.depth) * size)
        root.addChild(ReliefScene.plate(width: max(1.5, Float(relief.width) * size) + 1.4, depth: depth + 1.4, traits))
        band.name = "grow"
        // Wall and upper edge per tempo level, so that each level gets its own color.
        var walls = Array(repeating: Mesh(), count: TempoColor.all.count), edges = walls
        let nodes = relief.nodes
        let places = nodes.map { SIMD3<Float>(Float($0.x) * size, Float($0.height) * size + 0.12, Float($0.z) * size) }
        func across(_ index: Int) -> SIMD3<Float> {
            let a = index > 0 && !nodes[index].starts ? places[index - 1] : places[index]
            let b = index + 1 < nodes.count && !nodes[index + 1].starts ? places[index + 1] : places[index]
            let way = SIMD3<Float>(a.z - b.z, 0, b.x - a.x), length = simd_length(way)
            return length > 0 ? way / length : [1, 0, 0]
        }
        let up = SIMD3<Float>(0, 1, 0), half: Float = 0.07
        for index in places.indices.dropFirst() where !nodes[index].starts {
            let a = places[index - 1], b = places[index], level = nodes[index].level
            let na = across(index - 1), nb = across(index)
            walls[level].add([a, b, [b.x, 0, b.z], [a.x, 0, a.z]], normals: [na, nb, nb, na])
            edges[level].add([a - na * half, b - nb * half, b + nb * half, a + na * half], normals: [up, up, up, up])
        }
        for (level, color) in TempoColor.all.enumerated() {
            if let mesh = walls[level].resource { band.addChild(ModelEntity(mesh: mesh, materials: [ReliefScene.material(UIColor(color))])) }
            if let mesh = edges[level].resource { band.addChild(ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: UIColor(color))])) }
        }
        for (place, color) in [(places.first, UIColor.systemGreen), (places.last, UIColor.systemRed)] {
            guard let place else { continue }
            let ball = ModelEntity(mesh: .generateSphere(radius: 0.17), materials: [ReliefScene.material(color)])
            ball.position = place
            band.addChild(ball)
        }
        root.addChild(band)
        let north = ReliefScene.letters("N", size: 0.5, traits)
        north.position = [-0.2, 0.01, -depth / 2 - 0.1]
        root.addChild(north)
        return root
    }

    private struct Mesh {
        private var points: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        private var corners: [UInt32] = []

        /// Both sides, because one looks at the band from everywhere.
        mutating func add(_ quad: [SIMD3<Float>], normals: [SIMD3<Float>]) {
            for front in [true, false] {
                let first = UInt32(points.count)
                points += quad
                self.normals += front ? normals : normals.map { -$0 }
                corners += (front ? [0, 1, 2, 0, 2, 3] : [0, 2, 1, 0, 3, 2]).map { first + $0 }
            }
        }

        @MainActor var resource: MeshResource? {
            guard !corners.isEmpty else { return nil }
            var mesh = MeshDescriptor()
            mesh.positions = MeshBuffers.Positions(points)
            mesh.normals = MeshBuffers.Normals(normals)
            mesh.primitives = .triangles(corners)
            return try? MeshResource.generate(from: [mesh])
        }
    }
}

// MARK: - Year

@MainActor
struct YearReliefView: View {
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel
    @State private var result: DayBook.Result?
    @State private var years: [Int] = []
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var bars: [YearRelief.Bar] = []
    @State private var chosen: YearRelief.Bar?
    @State private var opened: Date?

    private var total: Double { bars.reduce(0) { $0 + $1.metres } }

    var body: some View {
        Group {
            if result == nil {
                ProgressView("Tage werden gelesen …").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if years.isEmpty {
                ContentUnavailableView("Noch keine Wege", systemImage: "mountain.2",
                                       description: Text("Nach der ersten Aufnahme wächst hier dein Jahr."))
            } else {
                ReliefScene(id: "\(year) \(Int(total))",
                            label: "Jahr \(String(year)) als Gebirge, \(LHFormat.distance(total, miles: sync.usesMiles)). Die Tage stehen auch im Kalender.",
                            build: node, onTap: pick)
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .bottom) { panel.padding().padding(.bottom, 56) }
            }
        }
        .background(LHTheme.bg)
        .navigationTitle("Jahresgebirge")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if years.count > 1 {
                Menu(String(year)) {
                    Picker("Jahr", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
                }
            }
        }
        .navigationDestination(item: $opened) { LookBackDayView(day: $0) }
        .onChange(of: year) { chosen = nil; fill() }
        .task(id: sync.dataKey) {
            let all = await notices.days(in: DateInterval(start: .distantPast, end: .distantFuture))
            guard !Task.isCancelled else { return }
            years = YearRelief.years(all.days, calendar: .current)
            result = all
            if !years.contains(year), let newest = years.first { year = newest }
            fill()
        }
    }

    private var panel: some View {
        VStack(spacing: 8) {
            if let chosen {
                Text(chosen.day.formatted(date: .complete, time: .omitted)).font(.subheadline.weight(.semibold))
                Text(chosen.metres > 0 ? LHFormat.distance(chosen.metres, miles: sync.usesMiles) : "Kein Weg").font(.title3.bold()).monospacedDigit()
                if chosen.metres > 0 { Button("Tag öffnen") { opened = chosen.day }.buttonStyle(.borderedProminent).foregroundStyle(LHTheme.onAccent) }
            } else {
                Text(LHFormat.distance(total, miles: sync.usesMiles)).font(.title3.bold()).monospacedDigit().counting(total)
                Text("Ein Balken je Tag, der Januar steht hinten. Tippe auf einen Tag.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 360)
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func fill() { bars = YearRelief.make(result?.days ?? [:], year: year, calendar: .current) }

    private func pick(_ name: String) {
        guard let index = Int(name.dropFirst(3)), bars.indices.contains(index) else { return }
        chosen = bars[index]
    }

    private func node(_ traits: UITraitCollection) -> Entity {
        let root = Entity(), field = Entity()
        let cell: Float = 0.31, row: Float = 0.6
        root.addChild(ReliefScene.plate(width: 11.2, depth: 7.9, traits))
        field.name = "grow"
        let accent = UIColor(LHTheme.accent).resolvedColor(with: traits), empty = UIColor(LHTheme.line).resolvedColor(with: traits)
        let base = UIColor(LHTheme.surface2).resolvedColor(with: traits)
        // Steps of the calendar, mixed with the plate instead of see-through.
        let materials = [ReliefScene.material(empty)] + [0.35, 0.55, 0.78, 1].map { ReliefScene.material(base.mixed(with: accent, $0)) }
        for (index, bar) in bars.enumerated() {
            let height: Float = bar.metres > 0 ? max(0.08, Float(bar.height) * 3) : 0.03
            let box = ModelEntity(mesh: .generateBox(size: [0.25, height, 0.46]), materials: [materials[DayLevel.of(bar.metres)]])
            box.name = "day\(index)"
            box.collision = CollisionComponent(shapes: [.generateBox(size: [cell, height, row])])
            box.position = [(Float(bar.number) - 16) * cell + 0.35, height / 2, (Float(bar.month) - 6.5) * row]
            field.addChild(box)
        }
        root.addChild(field)
        for (index, name) in ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"].enumerated() {
            let text = ReliefScene.letters(name, size: 0.34, traits)
            text.position = [-5.35, 0.01, (Float(index) - 5.5) * row + 0.14]
            root.addChild(text)
        }
        return root
    }
}

private extension UIColor {
    func mixed(with other: UIColor, _ share: CGFloat) -> UIColor {
        var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), b = a
        getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
        other.getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
        return UIColor(red: a.0 + (b.0 - a.0) * share, green: a.1 + (b.1 - a.1) * share, blue: a.2 + (b.2 - a.2) * share, alpha: 1)
    }
}
