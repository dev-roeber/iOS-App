//
//  LH2GPXWrapperApp.swift
//  LH2GPXWrapper
//
//  Created by Sebastian on 17.03.26.
//

import SwiftUI

@main
struct LH2GPXWrapperApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                #if os(iOS)
                .background(PrivacyAnchor().frame(width: 0, height: 0))
                #endif
        }
    }
}

#if os(iOS)
import UIKit
import LocalAuthentication

/// Separate window so presented sheets are covered too. Keep ContentView
/// mounted: obscuring the interface must not end an active recording.
@MainActor
private final class PrivacyWindowAnchor: UIView {
    private var cover: UIWindow?
    private var authentication: LAContext?
    private var manual = false
    private var locked = false
    private var inactive = true
    private var enabled: Bool { UserDefaults.standard.bool(forKey: "privacy.lock") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        cover?.isHidden = true
        cover = nil
        guard let scene = window?.windowScene else { return }
        let shield = UIWindow(windowScene: scene)
        shield.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        shield.backgroundColor = .systemBackground
        shield.accessibilityViewIsModal = true
        cover = shield
        locked = enabled
        inactive = scene.activationState != .foregroundActive
        let center = NotificationCenter.default
        for event in [UIScene.willDeactivateNotification, UIScene.didActivateNotification,
                      UIScene.didEnterBackgroundNotification] {
            center.addObserver(self, selector: #selector(update(_:)), name: event, object: scene)
        }
        for event in [UIScreen.capturedDidChangeNotification, Notification.Name("LH2GPX.hideNow")] {
            center.addObserver(self, selector: #selector(update(_:)), name: event, object: nil)
        }
        render()
    }

    @objc private func update(_ note: Notification) {
        switch note.name {
        case UIScene.willDeactivateNotification:
            inactive = true
        case UIScene.didEnterBackgroundNotification:
            inactive = true
            locked = enabled
            authentication?.invalidate()
            authentication = nil
        case UIScene.didActivateNotification:
            inactive = false
        case Notification.Name("LH2GPX.hideNow"):
            manual = true
            locked = enabled
        default: break
        }
        render()
    }

    private var screenIsCaptured: Bool {
        traitCollection.sceneCaptureState == .active || window?.windowScene?.screen.isCaptured == true
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.sceneCaptureState != traitCollection.sceneCaptureState { render() }
    }

    private func render() {
        guard let cover, window != nil else { return }
        let captured = screenIsCaptured
        let hidden = inactive || captured || locked || manual
        window?.accessibilityElementsHidden = hidden
        if hidden {
            window?.endEditing(true)
            let screen = PrivacyCover(captured: captured, locked: locked, canResume: !inactive && !captured) {
                [weak self] in self?.resume()
            }
            cover.rootViewController = UIHostingController(rootView: screen)
        }
        cover.isHidden = !hidden
    }

    private func resume() {
        guard authentication == nil, !inactive, window != nil, !screenIsCaptured else { return }
        guard locked else { manual = false; render(); return }
        let context = LAContext()
        authentication = context
        Task { @MainActor [weak self] in
            let reason = Locale.preferredLanguages.first?.hasPrefix("de") == true
                ? "LH2GPX entsperren" : "Unlock LH2GPX"
            let granted = try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard let self, self.authentication === context else { return }
            self.authentication = nil
            if granted == true {
                self.locked = false
                self.manual = false
            }
            self.render()
        }
    }
}

private struct PrivacyCover: View {
    let captured: Bool
    let locked: Bool
    let canResume: Bool
    let resume: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        let de = locale.language.languageCode?.identifier == "de"
        VStack(spacing: 20) {
            Image(systemName: "lock.shield.fill").font(.largeTitle).foregroundStyle(.tint)
            Text("LH2GPX").font(.title.bold())
            if captured {
                Text(de ? "Bildschirmübertragung beenden, um fortzufahren." : "End screen capture to continue.")
            } else if canResume {
                Button(locked ? (de ? "Entsperren" : "Unlock") : (de ? "Weiter" : "Continue"), action: resume)
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("privacy.unlock")
            }
        }.padding().multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(uiColor: .systemBackground))
    }
}

private struct PrivacyAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> PrivacyWindowAnchor { PrivacyWindowAnchor() }
    func updateUIView(_ uiView: PrivacyWindowAnchor, context: Context) {}
}
#endif
