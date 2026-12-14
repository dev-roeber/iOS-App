#if canImport(SwiftUI) && canImport(UniformTypeIdentifiers)
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Keep a protected copy only for the lifetime of the system share sheet.
final class PrivateShareFile: Identifiable {
    let url: URL
    private let directory: URL

    init(document: ExportDocument) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("LH2GPX-Share", isDirectory: true)
        directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let filename = (document.suggestedFilename as NSString).lastPathComponent
        url = directory.appendingPathComponent(filename)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            #if os(iOS)
            try document.data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try document.data.write(to: url, options: .atomic)
            #endif
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

#if os(iOS)
struct PrivateShareSheet: UIViewControllerRepresentable {
    let file: PrivateShareFile
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { [file] _, _, _, _ in
            // Retain the file through the receiving extension's completion.
            withExtendedLifetime(file) {}
        }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
#endif
