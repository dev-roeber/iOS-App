import Foundation
import SwiftUI
import LH2GPXCore

/// User-initiated text snapshots only. No source IDs, keys or request configuration.
/// Stored locally with file protection, excluded from backup; no CloudKit.
enum ChatArchive {
    nonisolated struct Entry: Identifiable, Codable, Sendable {
        let id: UUID
        let date: Date
        let title: String
        let text: String
    }
    private static let directory = URL.applicationSupportDirectory.appending(path:"PrivateChatArchive",directoryHint:.isDirectory)
    private static var file: URL { directory.appending(path:"conversations.json") }

    static func load() throws -> [Entry] {
        guard FileManager.default.fileExists(atPath:file.path) else { return [] }
        let data = try Data(contentsOf:file)
        guard data.count <= 2_097_152 else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode([Entry].self,from:data)
    }
    static func store(_ entries:[Entry]) throws {
        guard entries.count <= 20 else { throw CocoaError(.fileWriteOutOfSpace) }
        let data = try JSONEncoder().encode(entries)
        guard data.count <= 2_097_152 else { throw CocoaError(.fileWriteOutOfSpace) }
        var dir = directory
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try data.write(to:file,options:[.atomic,.completeFileProtection])
    }
    static func save(title:String,text:String) throws {
        guard !text.isEmpty,text.utf8.count <= 262_144 else { throw CocoaError(.fileWriteOutOfSpace) }
        var entries = try load()
        entries.insert(Entry(id:UUID(),date:.now,title:String(title.prefix(80)),text:text),at:0)
        try store(entries)
    }
    static func clear() throws {
        if FileManager.default.fileExists(atPath:directory.path) { try FileManager.default.removeItem(at:directory) }
    }
}

struct ChatArchiveView: View {
    @State private var entries:[ChatArchive.Entry] = []
    @State private var query = ""
    @State private var failed = false
    @State private var confirmClear = false
    @Environment(\.dismiss) private var dismiss
    private var de: Bool { Locale.current.language.languageCode == .german }
    private var visible:[ChatArchive.Entry] {
        query.isEmpty ? entries : entries.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.text.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(visible) { entry in
                        NavigationLink {
                            ScrollView { Text(entry.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding() }
                                .navigationTitle(entry.title)
                        } label: {
                            VStack(alignment:.leading) {
                                Text(entry.title)
                                Text(entry.date.formatted()).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.onDelete { offsets in
                        let ids = Set(offsets.map { visible[$0].id })
                        let next = entries.filter { !ids.contains($0.id) }
                        do { try ChatArchive.store(next); entries = next } catch { failed = true }
                    }
                    if entries.isEmpty { Text(de ? "Noch keine gespeicherten Gespräche." : "No saved conversations yet.") }
                } footer: {
                    Text(de ? "Nur ausdrücklich gespeicherte Textkopien. Keine Kartenverknüpfungen, keine automatische Wiederverwendung oder Synchronisation. Maximal 20 Gespräche / 2 MB." : "Explicitly saved text copies only. No map links, automatic reuse or sync. Up to 20 chats / 2 MB.")
                }
                if !entries.isEmpty {
                    Button(de ? "Alle Gesprächskopien löschen" : "Delete all conversation copies",role:.destructive) { confirmClear = true }
                }
            }
            .searchable(text:$query)
            .navigationTitle(de ? "Gesprächsarchiv" : "Chat archive")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button(de ? "Fertig" : "Done") { dismiss() } } }
            .task { do { entries = try ChatArchive.load() } catch { failed = true } }
            .confirmationDialog(de ? "Alle Gesprächskopien löschen?" : "Delete all conversation copies?",isPresented:$confirmClear) {
                Button(de ? "Löschen" : "Delete",role:.destructive) {
                    do { try ChatArchive.clear(); entries = [] } catch { failed = true }
                }
            }
            .alert(de ? "Gesprächsarchiv nicht verfügbar" : "Chat archive unavailable",isPresented:$failed) { Button("OK") {} }
        }
    }
}
