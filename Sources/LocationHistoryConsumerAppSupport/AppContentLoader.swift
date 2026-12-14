import Foundation
import LocationHistoryConsumer
import ZIPFoundation

/// Errors that can occur when loading or decoding imported location-history data.
public enum AppContentLoaderError: LocalizedError {
    case fixtureNotFound(String)
    case fileReadFailed(String)
    case unsupportedFormat(String)
    case decodeFailed(String)
    case fileTooLarge(String)
    case jsonNotFoundInZip(String)
    case multipleExportsInZip(String)
    /// Auto-restore was suppressed because the previously-imported file is
    /// either a raw Google Timeline export (any size) or another file above
    /// the auto-restore size ceiling. Re-parsing on every launch would risk
    /// an out-of-memory shutdown on iPhone. The user must manually re-import
    /// when ready to wait for the parse.
    case autoRestoreSkippedLargeFile(String)
    /// Phase-7A — Store-Pfad konnte den Import nicht in den
    /// `LocalTimelineStore` schreiben. Tritt nur unter aktivem
    /// `LH2GPX_LOCAL_TIMELINE_STORE`-Flag auf; im Default-Pfad ist dieser
    /// Fehler unmöglich, weil der Loader nie auf den Store ausweicht.
    case localTimelineStoreFailed(String)
    /// Phase-10A P1-A — Store-Pfad-Import wurde durch den Caller cooperativ
    /// abgebrochen (`LocalTimelineImportCancellation.cancel()`). Die offene
    /// SQLite-Transaktion wurde rolled-back, es bleibt **kein gültiger
    /// Teilimport** zurück. Tritt ausschließlich im aktiven Store-Pfad auf.
    case importCancelled(String)
    /// Deep Audit 2026-05-09 L-01 — Eine Datei sollte über den
    /// `Data(contentsOf:)`-Pfad in `decodeFile(at:)` voll in den RAM geladen
    /// werden, war aber größer als
    /// `AppContentLoader.maximumInMemoryImportBytes`. Tritt erst auf, wenn
    /// streaming-/format-spezifische Routings nicht greifen (z. B. eine
    /// LH2GPX-JSON-, GPX-, TCX- oder unbekannte JSON-Datei oberhalb des
    /// In-Memory-Limits). Der Loader bricht **vor** dem blinden Full-Read ab,
    /// damit auf 4-GB-RAM-Geräten kein Jetsam ausgelöst wird. Google-Timeline
    /// JSON wird vorher bereits in den Streaming-Konverter geleitet und
    /// trifft diesen Fehler nicht.
    case importTooLargeForInMemoryLoad(filename: String, bytes: Int64, limit: Int64)

    public var userFacingTitle: String {
        switch self {
        case .fixtureNotFound:
            return "Demo data unavailable"
        case .fileReadFailed:
            return "Unable to read file"
        case .unsupportedFormat:
            return "Unsupported file format"
        case .decodeFailed:
            return "File could not be opened"
        case .fileTooLarge:
            return "File too large"
        case .jsonNotFoundInZip:
            return "No export found in ZIP"
        case .multipleExportsInZip:
            return "Multiple exports found in ZIP"
        case .autoRestoreSkippedLargeFile:
            return "Import not auto-restored"
        case .localTimelineStoreFailed:
            return "Disk-first import failed"
        case .importCancelled:
            return "Import cancelled"
        case .importTooLargeForInMemoryLoad:
            return "File too large to load safely"
        }
    }

    public var errorDescription: String? {
        switch self {
        case let .fixtureNotFound(name):
            return "Demo fixture not found: \(name).json"
        case let .fileReadFailed(name):
            return "'\(name)' could not be read. The file may be corrupted or inaccessible."
        case let .unsupportedFormat(name):
            return "'\(name)' is not a supported location history format. Open an LH2GPX app_export.json or .zip from the LocationHistory2GPX tool, a Google Timeline location-history.json or .zip, or a GPX/TCX track file."
        case let .decodeFailed(name):
            return "'\(name)' could not be decoded. The file may have been created with an incompatible version of the LocationHistory2GPX tool."
        case let .fileTooLarge(name):
            if name.lowercased().hasSuffix(".zip") {
                return "'\(name)' exceeds the 256 MiB budget for buffered archive reads. Select a smaller archive."
            }
            return "'\(name)' exceeds the 256 MB limit for JSON imports."
        case let .jsonNotFoundInZip(name):
            return "'\(name)' does not contain a supported location history export. The ZIP must contain exactly one compatible LH2GPX export JSON, one Google Timeline JSON such as location-history.json, or a GPX/TCX track file."
        case let .multipleExportsInZip(name):
            return "'\(name)' contains multiple compatible location history exports. Place only one LH2GPX export or one Google Timeline JSON per ZIP."
        case let .autoRestoreSkippedLargeFile(name):
            return "'\(name)' was not restored automatically. Raw Google Timeline exports and large files are skipped on launch because re-parsing them every time can cause an out-of-memory shutdown. Open it manually when you are ready to wait for the import."
        case let .localTimelineStoreFailed(name):
            return "'\(name)' could not be imported into the on-device timeline store. The disk-first import is a feature-flagged spike and currently has no UI fallback."
        case let .importCancelled(name):
            return "Import of '\(name)' was cancelled. No partial data was kept; you can re-import when ready."
        case let .importTooLargeForInMemoryLoad(name, bytes, limit):
            let bytesMB = Double(bytes) / (1024.0 * 1024.0)
            let limitMB = Double(limit) / (1024.0 * 1024.0)
            return String(
                format: "'%@' is %.0f MB, which is above the %.0f MB safe in-memory import limit. Large Google Timeline exports can be imported via the disk-first timeline store; other large files are not supported.",
                name, bytesMB, limitMB
            )
        }
    }
}

/// Coarse import-pipeline phases surfaced to UI via the optional
/// `loadImportedContent(...,onPhase:)` callback. Granular enough to give
/// users feedback ("we're reading the bytes" vs "we're building the model")
/// without inviting per-element flicker. Each phase fires at most once per
/// `loadImportedContent` call.
public enum ImportPhase: String, Equatable, Sendable {
    /// File is being opened, sized, and sniffed. Cheap.
    case reading
    /// JSON / GPX / TCX / ZIP entries are being decoded element-by-element.
    /// Dominant phase for large Google Timeline imports.
    case parsing
    /// Per-day buckets are being collapsed into the final `AppExport` model.
    case building
}

/// Decodes imported location-history files (JSON or ZIP) and fixtures into `AppSessionContent`.
public enum AppContentLoader {
    /// Name of the bundled demo fixture used by default when no file is imported.
    public static let defaultDemoFixtureName = "golden_app_export_sample_small"

    /// Loads a user-imported file (`.json`, `.zip`, `.gpx`, or `.tcx`) from the given URL.
    /// - Parameter autoRestoreMode: When `true`, applies a stricter size cap
    ///   so a previously-imported large Google Timeline export does not
    ///   re-trigger an OOM shutdown on every app launch.
    /// - Parameter onPhase: Optional callback fired on the loader's
    ///   background queue when the pipeline transitions between coarse
    ///   phases (`reading` → `parsing` → `building`). UI listeners must
    ///   marshal back to the main actor themselves.
    public static func loadImportedContent(
        from url: URL,
        autoRestoreMode: Bool = false,
        onPhase: (@Sendable (ImportPhase) -> Void)? = nil
    ) async throws -> AppSessionContent {
        ImportMemoryProbe.log("import.fileSelected")
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            ImportMemoryProbe.log("loader.start")
            onPhase?(.reading)
            try assertAutoRestoreEligible(
                url: url,
                autoRestoreMode: autoRestoreMode
            )
            let ext = url.pathExtension.lowercased()
            if ext == "zip" {
                let content = try loadZipContent(from: url, onPhase: onPhase)
                ImportMemoryProbe.log("loader.end zip")
                return content
            }
            onPhase?(.parsing)
            let export = try decodeFile(at: url, sourceName: url.lastPathComponent, onPhase: onPhase)
            ImportMemoryProbe.log("loader.afterDecode")
            ImportMemoryProbe.log("loader.beforeSessionContent")
            let content = AppSessionContent(export: export, source: .importedFile(filename: url.lastPathComponent))
            ImportMemoryProbe.log("loader.afterSessionContent")
            ImportMemoryProbe.log("loader.afterSessionInit")
            ImportMemoryProbe.log("loader.end")
            return content
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    /// Phase-7A — feature-flagged Loader-Einstieg, der bei aktivem
    /// `LH2GPX_LOCAL_TIMELINE_STORE` Google-Timeline-Inputs disk-first in den
    /// `LocalTimelineStore` schreibt und einen
    /// `AppSessionContentSource.localTimeline(...)` zurückgibt. Bei
    /// deaktiviertem Flag wird unverändert der Legacy-`AppExport`-Pfad
    /// ausgeführt und in `.inMemory(...)` verpackt — der Legacy-Pfad bleibt
    /// damit byte-identisch zur bisherigen API.
    ///
    /// Nicht-Google-Timeline-Inputs (LH2GPX-JSON, GPX, TCX, LH2GPX-ZIP) fallen
    /// auch bei aktivem Flag kontrolliert auf den Legacy-Pfad zurück: der
    /// Store akzeptiert nur Google-Timeline-Daten. Dieser Fallback ist
    /// dokumentiert und nicht still — der Caller erkennt am
    /// `.inMemory(...)`-Case, dass kein Store-Schreibzugriff stattfand.
    ///
    /// Imports sind additiv: jeder Aufruf erzeugt eine neue, eindeutige
    /// `importId`. Vorherige Importe bleiben im Store; ein Bulk-Wipe ist
    /// Aufgabe von `LocalTimelineDeletionService` (Phase-7B Settings-UI).
    public static func loadImportedContentEnvelope(
        from url: URL,
        autoRestoreMode: Bool = false,
        onPhase: (@Sendable (ImportPhase) -> Void)? = nil,
        flags: LocalTimelineFeatureFlags = .resolveFromProcess(),
        storeFactoryProvider: (@Sendable () throws -> LocalTimelineStoreFactory)? = nil,
        importProgress: LocalTimelineImportProgressSink? = nil,
        importCancellation: LocalTimelineImportCancellation? = nil
    ) async throws -> AppSessionContentSource {
        guard flags.isLocalTimelineStoreEnabled else {
            let legacy = try await loadImportedContent(
                from: url, autoRestoreMode: autoRestoreMode, onPhase: onPhase
            )
            return .inMemory(legacy)
        }

        // Auto-Restore-Guard greift unverändert.
        try assertAutoRestoreEligible(url: url, autoRestoreMode: autoRestoreMode)
        onPhase?(.reading)

        let ext = url.pathExtension.lowercased()
        let filename = url.lastPathComponent

        // 1) ZIP: nur dann Store-Pfad, wenn genau ein Google-Timeline-Entry
        //    ohne LH2GPX-Geschwister vorhanden ist. Sonst Legacy.
        if ext == "zip" {
            return try await runStoreImport(
                payload: .zip(url, sourceFilename: filename),
                flags: flags, storeFactoryProvider: storeFactoryProvider,
                onPhase: onPhase, importProgress: importProgress,
                importCancellation: importCancellation
            )
        }

        // 2) Direkte JSON-Datei: nur Google-Timeline geht in den Store.
        if ext == "json", let head = peekFileHead(url: url, byteLimit: 1024),
           GoogleTimelineConverter.isGoogleTimeline(head) {
            onPhase?(.parsing)
            return try await runStoreImport(
                payload: .file(url, sourceFilename: filename),
                flags: flags,
                storeFactoryProvider: storeFactoryProvider,
                onPhase: onPhase,
                importProgress: importProgress,
                importCancellation: importCancellation
            )
        }

        // 3) Andere Formate (LH2GPX-JSON, GPX, TCX): kontrollierter Fallback.
        let legacy = try await loadImportedContent(
            from: url, autoRestoreMode: autoRestoreMode, onPhase: onPhase
        )
        return .inMemory(legacy)
    }

    private enum StoreImportPayload {
        case file(URL, sourceFilename: String)
        case zip(URL, sourceFilename: String)
    }

    private static func runStoreImport(
        payload: StoreImportPayload,
        flags: LocalTimelineFeatureFlags,
        storeFactoryProvider: (@Sendable () throws -> LocalTimelineStoreFactory)?,
        onPhase: (@Sendable (ImportPhase) -> Void)?,
        importProgress: LocalTimelineImportProgressSink? = nil,
        importCancellation: LocalTimelineImportCancellation? = nil
    ) async throws -> AppSessionContentSource {
        return try await Task.detached(priority: .userInitiated) { () throws -> AppSessionContentSource in
            let sourceFilename: String
            let timeline: (Archive, Entry)?
            switch payload {
            case let .file(_, name):
                sourceFilename = name
                timeline = nil
            case let .zip(url, name):
                sourceFilename = name
                guard let selected = singleGoogleTimelineEntry(zipURL: url) else {
                    return .inMemory(try loadZipContent(from: url, onPhase: onPhase))
                }
                timeline = selected
                onPhase?(.parsing)
            }

            let factory: LocalTimelineStoreFactory
            do {
                factory = try storeFactoryProvider.map { try $0() }
                    ?? LocalTimelineStoreFactory.production()
            } catch {
                throw AppContentLoaderError.localTimelineStoreFailed(sourceFilename)
            }

            let store: LocalTimelineStore
            do {
                store = try factory.openStore()
            } catch {
                throw AppContentLoaderError.localTimelineStoreFailed(sourceFilename)
            }
            defer { store.close() }

            let hooks = GoogleTimelineStoreImporter.Hooks(
                progress: importProgress,
                cancellation: importCancellation
            )

            let summary: LocalTimelineImportSummary
            do {
                switch payload {
                case let .file(url, name):
                    summary = try GoogleTimelineStoreImporter.importFromFile(
                        url: url, sourceFilename: name, store: store, hooks: hooks
                    )
                case let .zip(_, name):
                    guard let (archive, entry) = timeline else { throw AppContentLoaderError.decodeFailed(name) }
                    summary = try GoogleTimelineStoreImporter.importChunks(
                        totalBytes: Int64(entry.uncompressedSize), sourceFilename: name,
                        store: store, hooks: hooks
                    ) { consume in
                        let crc = try archive.extract(entry, bufferSize: 256 * 1024) { try consume($0) }
                        guard crc == entry.checksum else { throw AppContentLoaderError.decodeFailed(name) }
                    }
                }
            } catch is LocalTimelineImportCancellationError {
                throw AppContentLoaderError.importCancelled(sourceFilename)
            } catch {
                throw AppContentLoaderError.localTimelineStoreFailed(sourceFilename)
            }

            onPhase?(.building)

            let reader = LocalTimelineStoreReader(store: store)
            do {
                let session = try LocalTimelineSession.make(
                    reader: reader,
                    importID: summary.importId,
                    storeURL: factory.locations.databaseFileURL
                )
                _ = flags // already gated, kept in scope for future audit hooks
                return AppSessionContentSource.localTimeline(session)
            } catch {
                throw AppContentLoaderError.localTimelineStoreFailed(sourceFilename)
            }
        }.value
    }

    /// Keep the archive and selected entry together on the import worker.
    private static func singleGoogleTimelineEntry(zipURL: URL) -> (Archive, Entry)? {
        let archive: Archive
        do {
            archive = try Archive(url: zipURL, accessMode: .read)
        } catch {
            return nil
        }

        let candidates = archive.filter { isJsonCandidate($0) }
        var timelineEntries: [Entry] = []
        var sawObjectShapedEntry = false
        for entry in candidates {
            guard let head = sniffEntryHead(archive: archive, entry: entry) else { continue }
            if GoogleTimelineConverter.isGoogleTimeline(head) {
                timelineEntries.append(entry)
            } else if GoogleTimelineConverter.isJSONObject(head) {
                sawObjectShapedEntry = true
            }
        }
        guard !sawObjectShapedEntry else { return nil }
        let chosen: Entry
        switch timelineEntries.count {
        case 1:
            chosen = timelineEntries[0]
        case let n where n > 1:
            guard let preferred = timelineEntries.first(where: {
                ($0.path as NSString).lastPathComponent == "location-history.json"
            }) else { return nil }
            chosen = preferred
        default:
            return nil
        }

        return (archive, chosen)
    }

    /// Maximum size (256 MB) for a JSON file or single ZIP entry.
    /// Guards against ZIP-bomb style inputs and OOM while staying well above any realistic export size.
    private static let maxSupportedFileSizeBytes: Int64 = 256 * 1024 * 1024

    /// Deep Audit 2026-05-09 L-01 — In-Memory-Cap für Pfade, die unvermeidbar
    /// `Data(contentsOf:)` ausführen müssen (LH2GPX-JSON-Decoder, GPX/TCX-
    /// Parser, unbekannte JSON). Google-Timeline-JSON läuft vorher durch den
    /// Streaming-Konverter und trifft dieses Gate nicht. Konservativ auf
    /// 64 MiB gesetzt: realistische LH2GPX-Exporte liegen weit darunter, der
    /// Auto-Restore-Schwellwert (`autoRestoreMaxFileSizeBytes` = 50 MB) bleibt
    /// im erlaubten Bereich, und ein Full-Foundation-Parse von 64 MiB JSON
    /// peakt auf 4-GB-RAM-Geräten unterhalb der Jetsam-Schwelle. Größere
    /// Dateien werfen kontrolliert `importTooLargeForInMemoryLoad`.
    public static let maximumInMemoryImportBytes: Int64 = 64 * 1024 * 1024

    /// Conservative ceiling for unattended auto-restore on launch. A 46 MB
    /// Google Timeline JSON parses through three full `JSONSerialization`
    /// passes plus intermediate Swift dictionaries — the resulting transient
    /// peak (~400–500 MB) reliably trips iOS Jetsam on devices with 4 GB RAM.
    /// Manual imports keep the higher 256 MB cap because the user is then
    /// actively waiting for the parse and will not be surprised by the cost.
    public static let autoRestoreMaxFileSizeBytes: Int64 = 50 * 1024 * 1024

    /// Inspects the URL prior to read. Auto-restore must NOT silently
    /// re-parse raw Google Timeline JSON on every launch — even when the file
    /// is below the size ceiling — because the converter still does a full
    /// `JSONSerialization` pass plus an intermediate dictionary tree, and a
    /// realistic 46 MB export already trips iOS Jetsam on devices with 4 GB
    /// RAM. Two independent skip conditions therefore apply when
    /// `autoRestoreMode == true`:
    ///
    /// 1. The head bytes look like a top-level JSON array (Google Timeline
    ///    raw export). Filename does not matter.
    /// 2. The on-disk size (or any JSON entry's uncompressed size in a ZIP)
    ///    exceeds `autoRestoreMaxFileSizeBytes`.
    ///
    /// Either condition throws `.autoRestoreSkippedLargeFile`. Manual loads
    /// (`autoRestoreMode == false`) bypass both checks.
    private static func assertAutoRestoreEligible(
        url: URL,
        autoRestoreMode: Bool
    ) throws {
        guard autoRestoreMode else { return }
        let filename = url.lastPathComponent
        let ext = url.pathExtension.lowercased()

        if ext == "zip" {
            // ZIPFoundation 0.9.20-devroeber.1 keeps the throwing initializer as the
            // recommended path; the legacy failable form is deprecated in newer
            // ZIPFoundation builds (Swift 6 mode flags it). Catch and translate to
            // the same auto-restore-skip error we already produced.
            let archive: Archive
            do {
                archive = try Archive(url: url, accessMode: .read)
            } catch {
                throw AppContentLoaderError.autoRestoreSkippedLargeFile(filename)
            }
            for entry in archive {
                guard isJsonCandidate(entry) else { continue }
                if entry.uncompressedSize > UInt64(autoRestoreMaxFileSizeBytes) {
                    throw AppContentLoaderError.autoRestoreSkippedLargeFile(filename)
                }
                if let head = sniffEntryHead(archive: archive, entry: entry),
                   GoogleTimelineConverter.isGoogleTimeline(head) {
                    throw AppContentLoaderError.autoRestoreSkippedLargeFile(filename)
                }
            }
            return
        }

        // Direct file (json/gpx/tcx). Stat first, then sniff a small head.
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int64,
           size > autoRestoreMaxFileSizeBytes {
            throw AppContentLoaderError.autoRestoreSkippedLargeFile(filename)
        }
        if ext == "json", let head = sniffFileHead(url: url),
           GoogleTimelineConverter.isGoogleTimeline(head) {
            throw AppContentLoaderError.autoRestoreSkippedLargeFile(filename)
        }
    }

    /// Reads at most `byteLimit` bytes from the start of a file using a
    /// `FileHandle`. Returns nil on read failure. Does NOT load the whole
    /// file — used to sniff the JSON top-level kind (`[` vs `{`) before
    /// committing to a full parse.
    private static func sniffFileHead(url: URL, byteLimit: Int = 1024) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: byteLimit)
    }

    /// Extracts the first ~`byteLimit` bytes of a ZIP entry by aborting the
    /// `Archive.extract` callback once enough data is buffered. Avoids
    /// decompressing the entire entry (which for a 60 MB Google Timeline
    /// would defeat the point of the auto-restore guard).
    private static func sniffEntryHead(archive: Archive, entry: Entry, byteLimit: Int = 1024) -> Data? {
        struct StopExtraction: Error {}
        var collected = Data()
        do {
            _ = try archive.extract(entry, bufferSize: 4096) { chunk in
                collected.append(chunk)
                if collected.count >= byteLimit { throw StopExtraction() }
            }
        } catch is StopExtraction {
            // Expected — early termination after byteLimit reached.
            return collected.isEmpty ? nil : collected
        } catch {
            // Echte ZIP-/IO-Fehler dürfen NICHT als erfolgreicher Empty-Parse
            // durchgereicht werden; sonst behandelt der Aufrufer einen kaputten
            // Stream wie eine leere, aber gültige Datei. Daher hier nil.
            return nil
        }
        return collected.isEmpty ? nil : collected
    }

    static func loadZipContent(
        from url: URL,
        onPhase: (@Sendable (ImportPhase) -> Void)? = nil,
        memoryLimit: Int64 = maximumInMemoryImportBytes,
        bufferedWorkLimit: Int64 = maxSupportedFileSizeBytes
    ) throws -> AppSessionContent {
        let zipName = url.lastPathComponent
        let archive: Archive
        do {
            ImportMemoryProbe.log("zip.open.start")
            archive = try Archive(url: url, accessMode: .read)
            ImportMemoryProbe.log("zip.open.end")
        } catch {
            throw AppContentLoaderError.fileReadFailed(zipName)
        }

        onPhase?(.parsing)
        var preferred: [Entry] = []
        var objects: [Entry] = []
        var timelines: [Entry] = []
        for entry in archive where isJsonCandidate(entry) {
            try Task.checkCancellation()
            guard let head = sniffEntryHead(archive: archive, entry: entry) else { continue }
            if GoogleTimelineConverter.isGoogleTimeline(head) {
                timelines.append(entry)
            } else if GoogleTimelineConverter.isJSONObject(head) {
                if (entry.path as NSString).lastPathComponent == "app_export.json" {
                    preferred.append(entry)
                } else {
                    objects.append(entry)
                }
            }
        }

        // Retain only entry metadata between attempts. A valid canonical
        // export wins regardless of archive order. Re-read the winner only
        // when ambiguity requires checking another noncanonical candidate.
        var remaining = bufferedWorkLimit
        var winner: Entry?
        func decode(_ entry: Entry) throws -> AppExport? {
            guard let data = try bufferedEntry(entry) else { return nil }
            return try? AppExportDecoder.decode(data: data)
        }
        func bufferedEntry(_ entry: Entry) throws -> Data? {
            // Never silently substitute a lower-priority source when the
            // selected candidate could not be checked within the budget.
            let size = Int64(clamping: entry.uncompressedSize)
            guard size <= remaining else { throw AppContentLoaderError.fileTooLarge(zipName) }
            remaining -= size
            return try readZipEntry(entry, archive: archive, name: zipName, limit: memoryLimit)
        }
        func content(_ export: AppExport) -> AppSessionContent {
            onPhase?(.building)
            return AppSessionContent(export: export, source: .importedFile(filename: zipName))
        }
        for entry in preferred {
            if let export = try decode(entry) { return content(export) }
        }
        for (index, entry) in objects.enumerated() {
            guard let export = try decode(entry) else { continue }
            guard winner == nil else { throw AppContentLoaderError.multipleExportsInZip(zipName) }
            if index == objects.count - 1 { return content(export) }
            winner = entry
        }
        if let winner {
            guard let export = try decode(winner) else { throw AppContentLoaderError.decodeFailed(zipName) }
            return content(export)
        }
        if let first = timelines.first {
            let canonical = timelines.first { ($0.path as NSString).lastPathComponent == "location-history.json" }
            guard timelines.count == 1 || canonical != nil else {
                throw AppContentLoaderError.multipleExportsInZip(zipName)
            }
            return try streamTimelineEntry(canonical ?? first, archive: archive, zipName: zipName, onPhase: onPhase)
        }

        // 2. Try GPX entries in the ZIP
        let gpxEntries = archive.filter { isGPXCandidate($0) }
        for entry in gpxEntries {
            guard let data = try bufferedEntry(entry) else { continue }
            if let export = try? GPXImportParser.parse(data, fileName: (entry.path as NSString).lastPathComponent) {
                return content(export)
            }
        }

        // 3. Try TCX entries in the ZIP
        let tcxEntries = archive.filter { isTCXCandidate($0) }
        for entry in tcxEntries {
            guard let data = try bufferedEntry(entry) else { continue }
            if let export = try? TCXImportParser.parse(data, fileName: (entry.path as NSString).lastPathComponent) {
                return content(export)
            }
        }

        throw AppContentLoaderError.jsonNotFoundInZip(zipName)
    }

    private static func readZipEntry(
        _ entry: Entry, archive: Archive, name: String, limit: Int64
    ) throws -> Data? {
        try Task.checkCancellation()
        func checkSize(_ bytes: Int64) throws {
            if bytes > limit {
                throw AppContentLoaderError.importTooLargeForInMemoryLoad(filename: name, bytes: bytes, limit: limit)
            }
        }
        try checkSize(Int64(clamping: entry.uncompressedSize))
        var data = Data()
        do {
            let crc = try archive.extract(entry, bufferSize: 65536) { chunk in
                try Task.checkCancellation()
                try checkSize(Int64(data.count) + Int64(chunk.count))
                guard UInt64(data.count) + UInt64(chunk.count) <= entry.uncompressedSize else {
                    throw AppContentLoaderError.decodeFailed(name)
                }
                data.append(chunk)
            }
            guard crc == entry.checksum, data.count == entry.uncompressedSize else {
                throw AppContentLoaderError.decodeFailed(name)
            }
            return data
        } catch let error as AppContentLoaderError {
            throw error
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }

    private static func streamTimelineEntry(
        _ chosen: Entry, archive: Archive, zipName: String,
        onPhase: (@Sendable (ImportPhase) -> Void)?
    ) throws -> AppSessionContent {
        let converter = GoogleTimelineConverter.incrementalStreamConverter()
        do {
            ImportMemoryProbe.log("zip.stream.start")
            ImportMemoryProbe.log("zipStream.beforeExtract")
            var streamedChunks = 0
            var bytes: UInt64 = 0
            let crc = try archive.extract(chosen, bufferSize: 256 * 1024) { chunk in
                bytes += UInt64(chunk.count)
                guard bytes <= chosen.uncompressedSize else { throw AppContentLoaderError.decodeFailed(zipName) }
                try Task.checkCancellation()
                try converter.feed(chunk)
                streamedChunks += 1
                // Tightened from every 64 to every 8 chunks (~2 MB) per
                // 2026-05-08 P0 brief: the previous 64-chunk cadence missed
                // the post-stream peak window because finalize() landed
                // before the next probe fired.
                ImportMemoryProbe.logEvery("zip.stream.chunk", counter: streamedChunks, every: 8)
            }
            guard bytes == chosen.uncompressedSize, crc == chosen.checksum else {
                throw AppContentLoaderError.decodeFailed(zipName)
            }
            ImportMemoryProbe.log("converter.beforeFinalize")
            ImportMemoryProbe.log("zipStream.beforeFinalize")
            onPhase?(.building)
            let export = try converter.finalize()
            ImportMemoryProbe.log("converter.afterFinalize days=\(export.data.days.count)")
            ImportMemoryProbe.log("zipStream.afterFinalize days=\(export.data.days.count)")
            ImportMemoryProbe.log("loader.beforeSessionContent")
            let content = AppSessionContent(export: export, source: .importedFile(filename: zipName))
            ImportMemoryProbe.log("loader.afterSessionContent")
            ImportMemoryProbe.log("zipStream.afterSessionInit")
            return content
        } catch {
            try Task.checkCancellation()
            throw AppContentLoaderError.decodeFailed(zipName)
        }
    }

    private static func isJsonCandidate(_ entry: Entry) -> Bool {
        guard entry.type == .file else { return false }
        guard entry.uncompressedSize <= maxSupportedFileSizeBytes else { return false }
        let path = entry.path
        guard !path.hasPrefix("__MACOSX/"), !path.contains("/__MACOSX/") else { return false }
        let filename = (path as NSString).lastPathComponent
        guard !filename.hasPrefix(".") else { return false }
        return filename.lowercased().hasSuffix(".json")
    }

    private static func isGPXCandidate(_ entry: Entry) -> Bool {
        guard entry.type == .file else { return false }
        guard entry.uncompressedSize <= maxSupportedFileSizeBytes else { return false }
        let path = entry.path
        guard !path.hasPrefix("__MACOSX/"), !path.contains("/__MACOSX/") else { return false }
        let filename = (path as NSString).lastPathComponent
        guard !filename.hasPrefix(".") else { return false }
        return filename.lowercased().hasSuffix(".gpx")
    }

    private static func isTCXCandidate(_ entry: Entry) -> Bool {
        guard entry.type == .file else { return false }
        guard entry.uncompressedSize <= maxSupportedFileSizeBytes else { return false }
        let path = entry.path
        guard !path.hasPrefix("__MACOSX/"), !path.contains("/__MACOSX/") else { return false }
        let filename = (path as NSString).lastPathComponent
        guard !filename.hasPrefix(".") else { return false }
        return filename.lowercased().hasSuffix(".tcx")
    }

    public static func loadFixtureContent(named name: String, from bundle: Bundle, source: AppContentSource) throws -> AppSessionContent {
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw AppContentLoaderError.fixtureNotFound(name)
        }
        let export = try decodeFile(at: url, sourceName: "\(name).json")
        return AppSessionContent(export: export, source: source)
    }

    private static func decodeFile(at url: URL, sourceName: String, onPhase: (@Sendable (ImportPhase) -> Void)? = nil) throws -> AppExport {
        // Size check before loading into memory
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? Int64,
           size > maxSupportedFileSizeBytes {
            throw AppContentLoaderError.fileTooLarge(sourceName)
        }

        // Cheap head-sniff before committing to a full Data load. For Google
        // Timeline raw JSON we hand the URL straight to the streaming
        // converter — that path peaks at ~one element worth of Foundation
        // objects (a few KB) instead of holding the whole file in memory
        // alongside the JSONSerialization tree.
        if let head = peekFileHead(url: url, byteLimit: 1024) {
            if GoogleTimelineConverter.isGoogleTimeline(head) {
                do {
                    let result = try GoogleTimelineConverter.convertStreaming(contentsOf: url)
                    onPhase?(.building)
                    return result
                } catch {
                    throw AppContentLoaderError.unsupportedFormat(sourceName)
                }
            }
        }

        // Deep Audit 2026-05-09 L-01 — Letztes Gate vor blinder
        // `Data(contentsOf:)`-Vollladung. Google-Timeline ist oben bereits in
        // den Streaming-Pfad geroutet; hier landen LH2GPX-JSON, GPX, TCX und
        // unbekannte JSON-Inhalte, die ihre Parser unvermeidbar mit einem
        // vollständigen `Data` aufrufen. Wir lehnen Full-Reads über
        // `maximumInMemoryImportBytes` kontrolliert ab, statt das Foundation-
        // /JSONSerialization-Peak (~5–8x file size) auf iOS-Geräten in Jetsam
        // laufen zu lassen.
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? Int64,
           size > maximumInMemoryImportBytes {
            throw AppContentLoaderError.importTooLargeForInMemoryLoad(
                filename: sourceName,
                bytes: size,
                limit: maximumInMemoryImportBytes
            )
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw AppContentLoaderError.fileReadFailed(sourceName)
        }

        return try decodeData(data, sourceName: sourceName)
    }

    /// Reads at most `byteLimit` bytes from the start of a file. Used to
    /// classify the top-level JSON kind (`[` vs `{`) before committing to a
    /// full read. Distinct from `sniffFileHead` (auto-restore guard) so each
    /// caller can pick its own byte limit and error semantics.
    private static func peekFileHead(url: URL, byteLimit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: byteLimit)
    }

    /// Decodes raw data into an `AppExport`, routing by format detection.
    static func decodeData(_ data: Data, sourceName: String) throws -> AppExport {
        // GPX format detection
        if GPXImportParser.isGPX(data) {
            return try GPXImportParser.parse(data, fileName: sourceName)
        }

        // TCX format detection
        if TCXImportParser.isTCX(data) {
            do {
                return try TCXImportParser.parse(data, fileName: sourceName)
            } catch is TCXImportError {
                throw AppContentLoaderError.decodeFailed(sourceName)
            }
        }

        // If the file is a JSON array, try Google Timeline conversion before giving up.
        if GoogleTimelineConverter.isGoogleTimeline(data) {
            do {
                return try GoogleTimelineConverter.convert(data: data)
            } catch {
                throw AppContentLoaderError.unsupportedFormat(sourceName)
            }
        }

        do {
            return try AppExportDecoder.decode(data: data)
        } catch {
            throw AppContentLoaderError.decodeFailed(sourceName)
        }
    }
}
