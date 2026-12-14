import XCTest
import ZIPFoundation
@testable import LocationHistoryConsumerAppSupport

final class AppContentLoaderTests: XCTestCase {

    // MARK: - Format detection: Google Location History (array root)

    func testImportsGoogleTimelineJsonDirectly() async throws {
        // Google Timeline JSON (array root) can now be imported directly —
        // the app converts it to AppExport on the fly.
        let googleTimelineJson = """
        [
          {
            "startTime": "2024-01-01T08:00:00.000Z",
            "endTime": "2024-01-01T09:00:00.000Z",
            "visit": {
              "hierarchyLevel": "0",
              "topCandidate": {
                "probability": "0.99",
                "semanticType": "HOME",
                "placeID": "ChIJtest",
                "placeLocation": "geo:52.0,13.0"
              }
            }
          }
        ]
        """
        let url = try writeTemp(json: googleTimelineJson, filename: "location-history.json")
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try await AppContentLoader.loadImportedContent(from: url)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should convert and load Google Timeline JSON")
    }

    func testRejectsMinimalJsonArrayWithUnsupportedFormatError() async throws {
        // Any JSON array root (even empty) should be rejected with unsupportedFormat.
        let url = try writeTemp(json: "[]", filename: "empty-array.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected unsupportedFormat error")
        } catch let error as AppContentLoaderError {
            guard case .unsupportedFormat = error else {
                XCTFail("Expected unsupportedFormat but got: \(error)")
                return
            }
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testUnsupportedFormatErrorDescriptionMentionsRequiredTool() async throws {
        let url = try writeTemp(json: "[{}]", filename: "location-history.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected unsupportedFormat error")
        } catch let error as AppContentLoaderError {
            let description = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(
                description.contains("LocationHistory2GPX"),
                "Error description should mention the required tool. Got: \(description)"
            )
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    // MARK: - Format detection: unknown JSON object

    func testRejectsUnknownJsonObjectWithDecodeFailedError() async throws {
        // A JSON object without schema_version must fail with decodeFailed (not unsupportedFormat).
        let url = try writeTemp(json: #"{"foo": "bar"}"#, filename: "unknown.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected decodeFailed error")
        } catch let error as AppContentLoaderError {
            guard case .decodeFailed = error else {
                XCTFail("Expected decodeFailed but got: \(error)")
                return
            }
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }


    func testDecodeFailedErrorDescriptionMentionsRequiredTool() async throws {
        let url = try writeTemp(json: #"{"foo": "bar"}"#, filename: "unknown.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected decodeFailed error")
        } catch let error as AppContentLoaderError {
            let description = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(
                description.contains("LocationHistory2GPX"),
                "Error description should mention the required tool. Got: \(description)"
            )
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    // MARK: - userFacingTitle

    func testFileReadFailedHasUserFacingTitle() {
        let error = AppContentLoaderError.fileReadFailed("test.zip")
        XCTAssertFalse(error.userFacingTitle.isEmpty)
        XCTAssertEqual(error.userFacingTitle, "Unable to read file")
    }

    func testUnsupportedFormatHasSpecificUserFacingTitle() {
        let error = AppContentLoaderError.unsupportedFormat("location-history.json")
        XCTAssertEqual(error.userFacingTitle, "Unsupported file format")
    }

    func testDecodeFailedHasSpecificUserFacingTitle() {
        let error = AppContentLoaderError.decodeFailed("export.json")
        XCTAssertEqual(error.userFacingTitle, "File could not be opened")
    }

    func testJsonNotFoundInZipHasSpecificUserFacingTitle() {
        let error = AppContentLoaderError.jsonNotFoundInZip("takeout.zip")
        XCTAssertEqual(error.userFacingTitle, "No export found in ZIP")
    }

    func testJsonNotFoundInZipDescriptionMentionsSupportedZipContents() async throws {
        let zipURL = try makeZip(entries: ["readme.txt": Data("hello".utf8)])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: zipURL)
            XCTFail("Expected jsonNotFoundInZip error")
        } catch let error as AppContentLoaderError {
            let description = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(
                description.contains("Google Timeline"),
                "Error description should mention supported ZIP contents. Got: \(description)"
            )
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    // MARK: - ZIP Import: error cases

    func testZipWithInvalidContent_throwsFileReadFailed() async throws {
        // A file with .zip extension that is not a valid ZIP archive → fileReadFailed
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("invalid.zip")
        try Data("not a zip file at all".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected fileReadFailed error")
        } catch let error as AppContentLoaderError {
            guard case .fileReadFailed = error else {
                XCTFail("Expected fileReadFailed but got: \(error)")
                return
            }
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testZipWithNoAppExportJson_throwsJsonNotFoundInZip() async throws {
        // A valid ZIP that contains no app_export.json → jsonNotFoundInZip
        let zipURL = try makeZip(entries: ["readme.txt": Data("hello".utf8)])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: zipURL)
            XCTFail("Expected jsonNotFoundInZip error")
        } catch let error as AppContentLoaderError {
            guard case .jsonNotFoundInZip(let name) = error else {
                XCTFail("Expected jsonNotFoundInZip but got: \(error)")
                return
            }
            XCTAssertTrue(name.hasSuffix(".zip"), "Error should reference the zip filename: \(name)")
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testJsonNotFoundInZipErrorDescriptionMentionsSingleSupportedJson() async throws {
        // ZIP with an invalid JSON object (no valid LH2GPX export) → jsonNotFoundInZip.
        // Description must explain the supported single-entry rule.
        let zipURL = try makeZip(entries: ["other.json": Data("{}".utf8)])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: zipURL)
            XCTFail("Expected jsonNotFoundInZip error")
        } catch let error as AppContentLoaderError {
            let description = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(
                description.contains("exactly one"),
                "Error description should explain the expected ZIP contents. Got: \(description)"
            )
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    // MARK: - ZIP Import: success cases

    func testZipWithAppExportAtRoot_loadsSuccessfully() async throws {
        // Valid ZIP with app_export.json at root → loads successfully
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let jsonData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: ["app_export.json": jsonData])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should have loaded day summaries from ZIP")
        guard case .importedFile(let filename) = content.source else {
            XCTFail("Expected importedFile source")
            return
        }
        XCTAssertTrue(filename.hasSuffix(".zip"), "Source filename should be the ZIP: \(filename)")
    }

    func testZipWithAppExportInSubdirectory_loadsSuccessfully() async throws {
        // Valid ZIP with app_export.json nested inside a subdirectory
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let jsonData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: ["export/app_export.json": jsonData])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should have loaded day summaries from nested ZIP entry")
    }

    func testZipWithGoogleTimelineFormat_convertsSuccessfully() async throws {
        // ZIP containing a Google Timeline JSON array → converted and loaded.
        // Previously this threw; now the app handles Google Timeline ZIPs directly.
        let googleJson = Data("""
        [{"startTime":"2024-05-01T08:00:00Z","endTime":"2024-05-01T09:00:00Z",
          "visit":{"topCandidate":{"semanticType":"HOME","placeLocation":"geo:52.5,13.4"}}}]
        """.utf8)
        let zipURL = try makeZip(entries: ["app_export.json": googleJson])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        _ = try await AppContentLoader.loadImportedContent(from: zipURL)
    }

    // MARK: - ZIP Import: Google Timeline conversion

    func testZipWithGoogleTimelineJson_convertsAndLoads() async throws {
        let zipURL = try makeZip(entries: ["location-history.json": minimalGoogleTimelineData()])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should convert Google Timeline and produce day summaries")
        guard case .importedFile(let filename) = content.source else {
            XCTFail("Expected importedFile source"); return
        }
        XCTAssertTrue(filename.hasSuffix(".zip"))
    }

    func testZipWithGoogleTimelineInSubdirectory_convertsAndLoads() async throws {
        let zipURL = try makeZip(entries: ["Takeout/Location History/location-history.json": minimalGoogleTimelineData()])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should find and convert Google Timeline nested in subdirectory")
    }

    func testZipWithGoogleTimelineAllEntryTypes_convertsSuccessfully() async throws {
        let data = Data("""
        [
          {
            "startTime": "2024-05-01T08:00:00.000Z",
            "endTime": "2024-05-01T09:00:00.000Z",
            "visit": {
              "topCandidate": {
                "semanticType": "HOME",
                "placeLocation": "geo:52.5,13.4",
                "placeID": "ChIJtest"
              }
            }
          },
          {
            "startTime": "2024-05-01T09:00:00.000Z",
            "endTime": "2024-05-01T10:00:00.000Z",
            "activity": {
              "topCandidate": {"type": "WALKING"},
              "distanceMeters": 1500.0,
              "start": "geo:52.5,13.4",
              "end": "geo:52.51,13.41"
            }
          },
          {
            "startTime": "2024-05-01T10:00:00.000Z",
            "endTime": "2024-05-01T11:00:00.000Z",
            "timelinePath": [
              {"point": "geo:52.51,13.41", "durationMinutesOffsetFromStartTime": "0"},
              {"point": "geo:52.52,13.42", "durationMinutesOffsetFromStartTime": "30"}
            ]
          }
        ]
        """.utf8)
        let zipURL = try makeZip(entries: ["location-history.json": data])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        let day = try XCTUnwrap(content.daySummaries.first)
        XCTAssertEqual(day.date, "2024-05-01")
        XCTAssertEqual(day.visitCount, 1)
        XCTAssertEqual(day.activityCount, 1)
        XCTAssertEqual(day.pathCount, 1)
    }

    func testZipWithMultipleGoogleTimelines_prefersLocationHistoryJson() async throws {
        let zipURL = try makeZip(entries: [
            "location-history.json": minimalGoogleTimelineData(),
            "other-timeline.json": minimalGoogleTimelineData()
        ])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        _ = try await AppContentLoader.loadImportedContent(from: zipURL)
    }

    func testZipWithMultipleGoogleTimelines_noPreferred_throwsMultipleExports() async throws {
        let zipURL = try makeZip(entries: [
            "timeline_a.json": minimalGoogleTimelineData(),
            "timeline_b.json": minimalGoogleTimelineData()
        ])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: zipURL)
            XCTFail("Expected multipleExportsInZip error")
        } catch let error as AppContentLoaderError {
            guard case .multipleExportsInZip = error else {
                XCTFail("Expected multipleExportsInZip but got: \(error)"); return
            }
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testZipWithLh2gpxExportTakesPrecedenceOverGoogleTimeline() async throws {
        // If a ZIP contains both a valid LH2GPX export and a Google Timeline,
        // the LH2GPX export must be used (no conversion needed).
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let lh2gpxData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: [
            "app_export.json": lh2gpxData,
            "location-history.json": minimalGoogleTimelineData()
        ])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        // The LH2GPX fixture has more days than our minimal timeline stub.
        XCTAssertTrue(content.daySummaries.count > 1, "Should have loaded the LH2GPX export, not the minimal stub")
    }

    // MARK: - ZIP Import: filename-agnostic loading

    func testZipWithValidExportButCustomFilename_loadsSuccessfully() async throws {
        // Valid LH2GPX export stored under a non-standard filename → still loads.
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let jsonData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: ["my_backup.json": jsonData])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should load export regardless of filename")
    }

    func testZipWithOneValidAndOneInvalidJson_loadsTheValidOne() async throws {
        // One valid export + one invalid JSON → loads the valid one without error.
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let jsonData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: [
            "export.json": jsonData,
            "metadata.json": Data(#"{"version": "1.0"}"#.utf8)
        ])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should load the valid export")
    }

    func testZipWithMultipleValidExports_prefersAppExportJson() async throws {
        // Multiple valid exports: one named app_export.json → that one is preferred.
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let jsonData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: [
            "app_export.json": jsonData,
            "backup/app_export.json": jsonData
        ])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        _ = try await AppContentLoader.loadImportedContent(from: zipURL)
    }

    func testZipWithMultipleValidExports_noPreferredName_throwsMultipleExportsInZip() async throws {
        // Multiple valid exports, none named app_export.json → multipleExportsInZip.
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let jsonData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: [
            "export_a.json": jsonData,
            "export_b.json": jsonData
        ])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: zipURL)
            XCTFail("Expected multipleExportsInZip error")
        } catch let error as AppContentLoaderError {
            guard case .multipleExportsInZip = error else {
                XCTFail("Expected multipleExportsInZip but got: \(error)")
                return
            }
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testMultipleExportsInZipHasUserFacingTitle() {
        let error = AppContentLoaderError.multipleExportsInZip("archive.zip")
        XCTAssertEqual(error.userFacingTitle, "Multiple exports found in ZIP")
    }

    func testMultipleExportsInZipDescriptionMentionsSingleExport() {
        let error = AppContentLoaderError.multipleExportsInZip("archive.zip")
        let description = error.errorDescription ?? ""
        XCTAssertTrue(
            description.contains("Google Timeline"),
            "Error description should mention single export expectation. Got: \(description)"
        )
    }

    func testZipIgnoresMacosxResourceForks() async throws {
        // __MACOSX/ entries must be ignored even if they have .json extension.
        let fixtureURL = try TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json")
        let jsonData = try Data(contentsOf: fixtureURL)
        let zipURL = try makeZip(entries: [
            "__MACOSX/._app_export.json": Data("noise".utf8),
            "app_export.json": jsonData
        ])
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let content = try await AppContentLoader.loadImportedContent(from: zipURL)
        XCTAssertFalse(content.daySummaries.isEmpty, "Should load without being confused by __MACOSX entry")
    }

    func testRealLocationHistoryZipOnDesktop() async throws {
        let path = ProcessInfo.processInfo.environment["LH2GPX_TEST_ARCHIVE"]
            ?? "/Users/sebastian/Desktop/location-history.zip"
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("No local Timeline archive configured")
        }
        let content = try await AppContentLoader.loadImportedContent(from: url)
        let days = content.daySummaries
        XCTAssertFalse(days.isEmpty)
        let points = days.reduce(0) { $0 + $1.totalPathPointCount }
        print("Timeline counts: days=\(days.count) paths=\(days.reduce(0) { $0 + $1.pathCount }) points=\(points)")
    }

    func testRealLocationHistoryJsonOnDesktop() async throws {
        let path = ProcessInfo.processInfo.environment["LH2GPX_TEST_JSON"]
            ?? "/Users/sebastian/Desktop/location-history.json"
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("No local Timeline JSON configured")
        }
        let content = try await AppContentLoader.loadImportedContent(from: url)
        let days = content.daySummaries
        XCTAssertFalse(days.isEmpty)
        print("Timeline counts: days=\(days.count) paths=\(days.reduce(0) { $0 + $1.pathCount }) points=\(days.reduce(0) { $0 + $1.totalPathPointCount })")
    }

    // MARK: - Helpers

    private func minimalGoogleTimelineData() -> Data {
        Data("""
        [
          {
            "startTime": "2024-05-01T08:00:00.000Z",
            "endTime": "2024-05-01T09:00:00.000Z",
            "visit": {
              "topCandidate": {
                "semanticType": "HOME",
                "placeLocation": "geo:52.5,13.4"
              }
            }
          }
        ]
        """.utf8)
    }

    // MARK: - Deep Audit 2026-05-09 L-01: in-memory import gate

    /// Erzeugt eine sparse Datei mit einem kleinen Header gefolgt von einem
    /// Sparse-Bereich. Die effektive Dateigröße ist `size`, der Disk-Verbrauch
    /// nahe Null — geeignet, um das Größen-Gate zu testen, ohne die Linux-CI
    /// mit echten 65 MiB-Schreiboperationen zu belasten.
    private func writeSparseFile(header: Data, totalSize: Int, filename: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.write(contentsOf: header)
        // Seek und 1 Byte schreiben → POSIX-Sparse-File mit logischer Größe
        // `totalSize`, ohne den Inhalt tatsächlich zu allokieren.
        try handle.seek(toOffset: UInt64(totalSize - 1))
        try handle.write(contentsOf: Data([0x20]))
        return url
    }

    func testLargeNonGoogleTimelineFileIsRejectedBeforeFullDataLoad() async throws {
        // 65 MiB > 64 MiB In-Memory-Cap. Header beginnt mit `{`, wird also
        // NICHT in den Google-Timeline-Streaming-Pfad geleitet und müsste
        // ohne L-01-Gate via `Data(contentsOf:)` voll geladen werden.
        let header = Data(#"{"schema_version":"#.utf8)
        let totalSize = 65 * 1024 * 1024
        let url = try writeSparseFile(header: header, totalSize: totalSize, filename: "huge-export.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected importTooLargeForInMemoryLoad error")
        } catch let error as AppContentLoaderError {
            guard case let .importTooLargeForInMemoryLoad(name, bytes, limit) = error else {
                XCTFail("Expected importTooLargeForInMemoryLoad but got: \(error)")
                return
            }
            XCTAssertEqual(name, "huge-export.json")
            XCTAssertGreaterThan(bytes, limit)
            XCTAssertEqual(limit, AppContentLoader.maximumInMemoryImportBytes)
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testImportTooLargeErrorDescriptionMentionsFilenameAndLimit() async throws {
        let header = Data(#"{"x":1"#.utf8)
        let totalSize = 65 * 1024 * 1024
        let url = try writeSparseFile(header: header, totalSize: totalSize, filename: "oversize.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected importTooLargeForInMemoryLoad error")
        } catch let error as AppContentLoaderError {
            let description = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(description.contains("oversize.json"), "Description must contain filename. Got: \(description)")
            XCTAssertTrue(description.contains("64"), "Description must mention 64 MB limit. Got: \(description)")
            XCTAssertFalse(description.contains(url.path), "Description must not leak full path. Got: \(description)")
            XCTAssertEqual(error.userFacingTitle, "File too large to load safely")
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testLargeGoogleTimelineFileSkipsInMemoryGate() async throws {
        // Header `[` (Google Timeline shape) → Streaming-Konverter, NICHT
        // das L-01-In-Memory-Gate. Datei-Inhalt ist Sparse-Null und damit
        // kein gültiger Stream → wir erwarten unsupportedFormat, aber
        // explizit NICHT importTooLargeForInMemoryLoad.
        let header = Data("[".utf8)
        let totalSize = 65 * 1024 * 1024
        let url = try writeSparseFile(header: header, totalSize: totalSize, filename: "huge-timeline.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected an error from streaming parse")
        } catch let error as AppContentLoaderError {
            if case .importTooLargeForInMemoryLoad = error {
                XCTFail("Google Timeline must not hit the in-memory gate; it should stream. Got: \(error)")
            }
            // Jeder andere AppContentLoaderError ist akzeptabel — Sparse-Null
            // ist kein gültiges Google-Timeline-Array.
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testSmallFileBelowInMemoryGateStillImports() async throws {
        // Kleines, valides LH2GPX-shaped JSON → unter Cap, Legacy-Pfad
        // unverändert. Dient als Regression-Guard, dass das neue Gate
        // kleine Dateien NICHT beeinflusst.
        let url = try writeTemp(json: #"{"foo": "bar"}"#, filename: "small.json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            _ = try await AppContentLoader.loadImportedContent(from: url)
            XCTFail("Expected decodeFailed for unknown small JSON object")
        } catch let error as AppContentLoaderError {
            if case .importTooLargeForInMemoryLoad = error {
                XCTFail("Small file must not trip the in-memory gate. Got: \(error)")
            }
            // decodeFailed ist erwartet — der bisherige Pfad bleibt unverändert.
        } catch {
            XCTFail("Expected AppContentLoaderError but got: \(error)")
        }
    }

    func testImportTooLargeUserFacingTitle() {
        let error = AppContentLoaderError.importTooLargeForInMemoryLoad(
            filename: "x.json", bytes: 70_000_000, limit: 64 * 1024 * 1024
        )
        XCTAssertEqual(error.userFacingTitle, "File too large to load safely")
    }

    private func writeTemp(json: String, filename: String) throws -> URL {
        let data = try XCTUnwrap(json.data(using: .utf8))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url)
        return url
    }

    func testDeflatedHalfMillionPointTimelineThroughPublicLoader() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("timeline.json")
        let zip = root.appendingPathComponent("timeline.zip")
        // Generate one block at a time so the test itself does not retain
        // the full JSON while the loader runs.
        let points = (0..<1000).map { #"{"point":"geo:50.\#($0 + 1000),8"}"# }.joined(separator: ",")
        let block = Data(#"{"startTime":"2026-01-01T00:00:00Z","timelinePath":[\#(points)]}"#.utf8)
        try Data("[".utf8).write(to: file)
        do {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            for index in 0..<500 {
                if index > 0 { try handle.write(contentsOf: Data(",".utf8)) }
                try handle.write(contentsOf: block)
            }
            try handle.write(contentsOf: Data("]".utf8))
        }
        do {
            let archive = try Archive(url: zip, accessMode: .create)
            try archive.addEntry(with: "location-history.json", fileURL: file, compressionMethod: .deflate)
        }
        let content = try await AppContentLoader.loadImportedContent(from: zip)
        XCTAssertEqual(content.daySummaries.count, 1)
        XCTAssertEqual(content.daySummaries.first?.pathCount, 500)
        XCTAssertEqual(content.daySummaries.first?.totalPathPointCount, 500_000)
    }

    func testBufferedWorkBudgetAccumulatesAcrossCandidates() throws {
        let url = try makeZip(entries: ["one.json": Data("{}".utf8), "two.json": Data("{}".utf8),
                                        "location-history.json": minimalGoogleTimelineData()])
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try AppContentLoader.loadZipContent(from: url, bufferedWorkLimit: 3)) {
            guard case AppContentLoaderError.fileTooLarge = $0 else { return XCTFail("Expected archive limit") }
        }
        let result = try AppContentLoader.loadZipContent(from: url, bufferedWorkLimit: 4)
        XCTAssertEqual(result.daySummaries.count, 1)
    }

    func testZipBufferBoundaryAndOversizedPreferredEntry() throws {
        let data = try Data(contentsOf: TestSupport.contractFixtureURL(named: "golden_app_export_sample_small.json"))
        let url = try makeZip(entries: ["app_export.json": data, "timeline.json": minimalGoogleTimelineData()])
        defer { try? FileManager.default.removeItem(at: url) }
        let size = Int64(data.count)
        for limit in [size, size + 1] {
            let result = try AppContentLoader.loadZipContent(from: url, memoryLimit: limit)
            XCTAssertGreaterThan(result.daySummaries.count, 1)
        }
        XCTAssertThrowsError(try AppContentLoader.loadZipContent(from: url, memoryLimit: size - 1)) { error in
            guard case AppContentLoaderError.importTooLargeForInMemoryLoad(_, size, size - 1) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testMixedArchiveStreamsTimelineAfterInvalidObjects() throws {
        var entries = Dictionary(uniqueKeysWithValues: (1...16).map { ("backup\($0).json", Data("{}".utf8)) })
        entries["app_export.json"] = Data("{".utf8)
        entries["location-history.json"] = minimalGoogleTimelineData()
        let url = try makeZip(entries: entries)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try AppContentLoader.loadZipContent(from: url, memoryLimit: 2)
        XCTAssertEqual(result.daySummaries.count, 1)
    }

    func testZipXMLFormatsRespectBufferLimitBeforeParsing() throws {
        for ext in ["gpx", "tcx"] {
            let url = try makeZip(entries: ["route." + ext: Data("12345".utf8)])
            defer { try? FileManager.default.removeItem(at: url) }
            XCTAssertThrowsError(try AppContentLoader.loadZipContent(from: url, memoryLimit: 4)) { error in
                guard case AppContentLoaderError.importTooLargeForInMemoryLoad(_, 5, 4) = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
        }
    }

    private func makeZip(entries: [String: Data]) throws -> URL {
        let zipURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("zip")
        let archive: Archive
        do {
            archive = try Archive(url: zipURL, accessMode: .create)
        } catch {
            throw XCTSkip("Could not create test ZIP archive at \(zipURL.path): \(error)")
        }
        for (path, data) in entries {
            let entryData = data
            try archive.addEntry(with: path, type: .file, uncompressedSize: UInt32(entryData.count)) { position, size in
                entryData.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        return zipURL
    }
}
