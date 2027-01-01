import Charts
import CoreLocation
import SwiftUI
import UIKit

// Layout and movement shared by the pages.

/// Cards below each other, on wide devices in two columns; each card goes where there is most room.
struct CardColumns: Layout {
    var spacing: CGFloat = 16
    static let limit: CGFloat = 1136

    private func places(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let count = width >= 700 && subviews.count > 1 ? 2 : 1
        let column = max(0, (width - CGFloat(count - 1) * spacing) / CGFloat(count))
        var ends = [CGFloat](repeating: 0, count: count)
        var frames: [CGRect] = []
        for view in subviews {
            let index = count == 2 && ends[1] + 1 < ends[0] ? 1 : 0
            let height = view.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            // Empty cards leave no gap.
            let top = ends[index] > 0 && height > 0 ? ends[index] + spacing : ends[index]
            frames.append(CGRect(x: CGFloat(index) * (column + spacing), y: top, width: column, height: height))
            ends[index] = top + height
        }
        return (frames, ends.max() ?? 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.replacingUnspecifiedDimensions().width, 4000)
        return CGSize(width: width, height: places(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, places(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

private struct Counting<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content.contentTransition(still ? .identity : .numericText()).animation(still ? nil : .snappy, value: value)
    }
}

/// Cards and buttons give way a little when touched.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(still ? nil : .snappy(duration: 0.2), value: configuration.isPressed)
    }
}

extension View {
    /// Digits roll to the new value.
    func counting<Value: Equatable>(_ value: Value) -> some View { modifier(Counting(value: value)) }

    /// Width of a page with `CardColumns`, in the middle of wide screens.
    func pageWidth() -> some View { frame(maxWidth: CardColumns.limit).frame(maxWidth: .infinity) }
}

extension View {
    /// Liquid Glass from iOS 26, before that the frosted material.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S, on: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(on ? .regular.tint(LHTheme.accent).interactive() : .regular.interactive(), in: shape)
        } else {
            background(on ? AnyShapeStyle(LHTheme.accent) : AnyShapeStyle(.regularMaterial), in: shape)
                .overlay(shape.stroke(LHTheme.line.opacity(0.7), lineWidth: 0.75))
        }
    }

    /// The tab bar makes room while scrolling down.
    @ViewBuilder
    func shrinkingTabBar() -> some View {
        if #available(iOS 26, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }
}

/// A setting with one short sentence on what it does.
struct Explained: View {
    let title: String
    let text: String
    init(_ title: String, _ text: String) { self.title = title; self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Landscape behind the hero card

/// Three ridges, drawn once; nothing moves, so it costs no battery during a recording.
struct Ridges: View {
    var body: some View {
        Canvas { context, size in
            for layer in 0..<3 {
                let base = size.height * (0.56 + 0.15 * Double(layer)), swing = size.height * (0.17 - 0.04 * Double(layer))
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: 0, through: size.width + 4, by: 4) {
                    let t = x / max(1, size.width) * 6 + Double(layer) * 2.1
                    path.addLine(to: CGPoint(x: x, y: base - swing * (sin(t) * 0.6 + sin(t * 2.3 + 1) * 0.3 + sin(t * 5.1) * 0.1)))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(.white.opacity(0.045 + 0.02 * Double(layer))))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Bars that grow

struct BarItem: Identifiable, Equatable {
    let id: Int
    let label: String
    let value: Double
}

/// Touching a bar shows its value; the highest one stands out.
struct BarsCard: View {
    let title: String
    let items: [BarItem]
    let unit: String
    var height: CGFloat = 190
    @State private var chosen: String?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var still

    private var best: BarItem? { items.max { $0.value < $1.value } }
    private var marked: BarItem? { chosen.flatMap { label in items.first { $0.label == label } } ?? best }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                if let marked {
                    Text("\(marked.label) · \(marked.value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit().counting(marked)
                }
            }
            Chart(items) { item in
                BarMark(x: .value("Zeit", item.label), y: .value(unit, grown || still ? item.value : 0), width: .ratio(0.7))
                    .foregroundStyle(LHTheme.accent.opacity(item.id == marked?.id ? 1 : 0.45))
                    .cornerRadius(5)
            }
            .chartYScale(domain: 0...max(0.1, (best?.value ?? 0) * 1.08))
            .chartYAxisLabel(unit)
            .chartXSelection(value: $chosen)
            .frame(height: height)
            .sensoryFeedback(.selection, trigger: chosen)
        }
        .trackerCard()
        .onAppear { withAnimation(.smooth(duration: 0.7)) { grown = true } }
        .animation(still ? nil : .smooth, value: items)
    }
}

// MARK: - The running recording on a map

/// Follows the recording at most every three seconds and only while it can be seen.
@MainActor
final class LiveRoute: ObservableObject {
    @Published private(set) var lines: [[CLLocationCoordinate2D]] = []
    private var last = Date.distantPast
    var visible = false

    func update(from model: TrackerModel, now: Bool = false) {
        guard visible, UIApplication.shared.applicationState != .background,
              now || Date().timeIntervalSince(last) >= 3 else { return }
        last = Date()
        lines = model.routeSections().map { $0.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) } }
    }
}

private struct Following: ViewModifier {
    let route: LiveRoute
    let model: TrackerModel
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onAppear { route.visible = true; route.update(from: model, now: true) }
            .onDisappear { route.visible = false }
            // The value arrives before the model has changed completely.
            .onReceive(model.$lastPoint.receive(on: RunLoop.main)) { route.update(from: model, now: $0 == nil) }
            .onChange(of: phase) { _, now in if now == .active { route.update(from: model, now: true) } }
    }
}

extension View {
    func following(_ route: LiveRoute, of model: TrackerModel) -> some View { modifier(Following(route: route, model: model)) }
}
