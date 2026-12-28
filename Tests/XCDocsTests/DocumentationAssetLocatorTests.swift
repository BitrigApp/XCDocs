import Foundation
import TestSupport
import Testing
import XCDocs

@testable import XCDocsBridge
@testable import XCDocsSupport

@Suite("Documentation Asset Locator")
struct DocumentationAssetLocatorTests {
    @Test
    func throwsWhenTheAssetRootIsMissing() throws {
        let rootURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )

        let error = try #require(
            captureBridgeError { try DocumentationAssetLocator(assetRootURL: rootURL).databaseDirectoryURL() }
        )

        #expect(error.code == .assetNotFound)
        #expect(error.message.contains(rootURL.path))
        #expect((error.underlyingError as NSError?)?.domain == NSCocoaErrorDomain)
        #expect((error.underlyingError as NSError?)?.code == NSFileReadNoSuchFileError)
    }

    @Test
    func rethrowsNonMissingAssetRootLookupErrors() throws {
        let rootURL = URL(fileURLWithPath: "/tmp/asset-root", isDirectory: true)
        let underlyingError = NSError(
            domain: NSCocoaErrorDomain,
            code: NSFileReadNoPermissionError,
            userInfo: [NSLocalizedDescriptionKey: "Permission denied"]
        )
        let locator = DocumentationAssetLocator(
            assetRootURL: rootURL,
            fileManager: StubFileManager(contentsOfDirectory: .failure(underlyingError))
        )

        do {
            _ = try locator.databaseDirectoryURL()
            Issue.record("Expected non-missing filesystem error to be rethrown.")
        } catch let error as BridgeError {
            Issue.record("Expected underlying filesystem error, got BridgeError: \(error)")
        } catch {
            let nsError = error as NSError
            #expect(nsError.domain == underlyingError.domain)
            #expect(nsError.code == underlyingError.code)
            #expect(nsError.localizedDescription == underlyingError.localizedDescription)
        }
    }

    @Test
    func rethrowsNonMissingIndexReadErrorsDuringCandidateFiltering() throws {
        let rootURL = try makeTemporaryDirectory()
        let assetURL = rootURL.appendingPathComponent("blocked.asset", isDirectory: true)
        let databaseDirectoryURL = try createAsset(
            at: assetURL,
            includesIndex: true,
            modificationDate: Date(timeIntervalSinceReferenceDate: 10)
        )
        let indexURL = databaseDirectoryURL.appendingPathComponent("index.sql")

        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: indexURL.path)
            try? FileManager.default.removeItem(at: rootURL)
        }

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: indexURL.path)

        do {
            _ = try DocumentationAssetLocator(assetRootURL: rootURL).databaseDirectoryURL()
            Issue.record("Expected unreadable index error to be rethrown.")
        } catch let error as BridgeError {
            Issue.record("Expected underlying filesystem error, got BridgeError: \(error)")
        } catch {
            let nsError = error as NSError
            #expect(nsError.domain == NSCocoaErrorDomain)
            #expect(nsError.code == NSFileReadNoPermissionError || nsError.code == NSFileWriteNoPermissionError)
        }
    }

    @Test
    func ignoresInvalidAssetsWhenSelectingTheDatabaseDirectory() throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let olderValidAssetURL = rootURL.appendingPathComponent("older.asset", isDirectory: true)
        let newerInvalidAssetURL = rootURL.appendingPathComponent("newer.asset", isDirectory: true)
        let olderValidDatabaseURL = try createAsset(
            at: olderValidAssetURL,
            includesIndex: true,
            modificationDate: Date(timeIntervalSinceReferenceDate: 10)
        )
        _ = try createAsset(
            at: newerInvalidAssetURL,
            includesIndex: false,
            modificationDate: Date(timeIntervalSinceReferenceDate: 20)
        )

        let locator = DocumentationAssetLocator(assetRootURL: rootURL)
        let databaseDirectoryURL = try locator.databaseDirectoryURL()

        #expect(canonicalFileURL(databaseDirectoryURL) == canonicalFileURL(olderValidDatabaseURL))
    }

    @Test
    func selectsSingleValidAsset() throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let assetURL = rootURL.appendingPathComponent("only.asset", isDirectory: true)
        let databaseURL = try createAsset(
            at: assetURL,
            includesIndex: true,
            modificationDate: Date(timeIntervalSinceReferenceDate: 10)
        )

        let locator = DocumentationAssetLocator(assetRootURL: rootURL)
        let result = try locator.databaseDirectoryURL()

        #expect(canonicalFileURL(result) == canonicalFileURL(databaseURL))
    }

    @Test
    func selectsEitherAssetWhenModificationTimestampsAreIdentical() throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let timestamp = Date(timeIntervalSinceReferenceDate: 100)
        let assetAURL = rootURL.appendingPathComponent("a.asset", isDirectory: true)
        let assetBURL = rootURL.appendingPathComponent("b.asset", isDirectory: true)
        let dbA = try createAsset(at: assetAURL, includesIndex: true, modificationDate: timestamp)
        let dbB = try createAsset(at: assetBURL, includesIndex: true, modificationDate: timestamp)

        let locator = DocumentationAssetLocator(assetRootURL: rootURL)
        let result = try locator.databaseDirectoryURL()
        let canonical = canonicalFileURL(result)

        #expect(canonical == canonicalFileURL(dbA) || canonical == canonicalFileURL(dbB))
    }

    @Test
    func throwsWhenAllCandidateAssetsAreInvalid() throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        _ = try createAsset(
            at: rootURL.appendingPathComponent("bad1.asset", isDirectory: true),
            includesIndex: false,
            modificationDate: Date(timeIntervalSinceReferenceDate: 10)
        )
        _ = try createAsset(
            at: rootURL.appendingPathComponent("bad2.asset", isDirectory: true),
            includesIndex: false,
            modificationDate: Date(timeIntervalSinceReferenceDate: 20)
        )

        let error = try #require(
            captureBridgeError { try DocumentationAssetLocator(assetRootURL: rootURL).databaseDirectoryURL() }
        )

        #expect(error.code == .assetNotFound)
    }

    @Test(arguments: [10.0, 30.0])
    func ignoresAnEmptyIndexWhetherOlderOrNewerThanAGoodOne(emptyAssetOffset: TimeInterval) throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let goodDatabaseURL = try createAsset(
            at: rootURL.appendingPathComponent("good.asset", isDirectory: true),
            includesIndex: true,
            modificationDate: Date(timeIntervalSinceReferenceDate: 20)
        )
        _ = try createAsset(
            at: rootURL.appendingPathComponent("empty.asset", isDirectory: true),
            includesIndex: true,
            indexContents: Data(),
            modificationDate: Date(timeIntervalSinceReferenceDate: emptyAssetOffset)
        )

        let databaseDirectoryURL = try DocumentationAssetLocator(assetRootURL: rootURL).databaseDirectoryURL()

        #expect(canonicalFileURL(databaseDirectoryURL) == canonicalFileURL(goodDatabaseURL))
        #expect(DocumentationAssetRoot(url: rootURL).containsAsset)
    }

    @Test(arguments: [true, false])
    func suggestsDownloadingAgainInXcodeOnlyWhenEverySystemIndexIsEmpty(isSystemRoot: Bool) throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        for (name, offset) in [("older.asset", 10.0), ("newer.asset", 20.0)] {
            _ = try createAsset(
                at: rootURL.appendingPathComponent(name, isDirectory: true),
                includesIndex: true,
                indexContents: Data(),
                modificationDate: Date(timeIntervalSinceReferenceDate: offset)
            )
        }

        // Lists the temporary assets as the system folder's, so the test never touches the real one.
        let assetURLs = try FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil)
        let assetRootURL = isSystemRoot ? DocumentationAssetLocator.systemAssetRootURL : rootURL
        let locator = DocumentationAssetLocator(
            assetRootURL: assetRootURL,
            fileManager: StubFileManager(contentsOfDirectory: .success(assetURLs))
        )
        let error = try #require(captureBridgeError { try locator.databaseDirectoryURL() })

        #expect(error.code == .assetNotFound)
        #expect(error.message.contains("\(assetRootURL.path) is empty"))
        #expect(error.message.contains("Settings > Components") == isSystemRoot)
    }

    @Test
    func propagatesErrorWhenModificationDateLookupFails() throws {
        let nonexistentURL = URL(fileURLWithPath: "/tmp/nonexistent-\(UUID().uuidString).asset")
        let locator = DocumentationAssetLocator()

        #expect(throws: (any Error).self) { try locator.modificationDate(for: nonexistentURL) }
    }

    @Test
    func selectsTheNewestValidAsset() throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let olderAssetURL = rootURL.appendingPathComponent("older.asset", isDirectory: true)
        let newerAssetURL = rootURL.appendingPathComponent("newer.asset", isDirectory: true)
        _ = try createAsset(
            at: olderAssetURL,
            includesIndex: true,
            modificationDate: Date(timeIntervalSinceReferenceDate: 10)
        )
        let newerDatabaseURL = try createAsset(
            at: newerAssetURL,
            includesIndex: true,
            modificationDate: Date(timeIntervalSinceReferenceDate: 20)
        )

        let locator = DocumentationAssetLocator(assetRootURL: rootURL)
        let databaseDirectoryURL = try locator.databaseDirectoryURL()

        #expect(canonicalFileURL(databaseDirectoryURL) == canonicalFileURL(newerDatabaseURL))
    }
}

@Suite("Documentation Asset Root")
struct DocumentationAssetRootTests {
    @Test
    func theSystemRootIsWhereXcodesAssetIsKept() {
        #expect(DocumentationAssetRoot.system.url == DocumentationAssetLocator.systemAssetRootURL)
    }

    @Test
    func containsAnAssetOnlyOnceItsIndexHasContents() throws {
        let rootURL = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }
        let root = DocumentationAssetRoot(url: rootURL)
        let assetURL = rootURL.appendingPathComponent("download.asset", isDirectory: true)
        let modificationDate = Date(timeIntervalSinceReferenceDate: 10)

        #expect(!root.containsAsset)

        _ = try createAsset(at: assetURL, includesIndex: false, modificationDate: modificationDate)
        #expect(!root.containsAsset)

        _ = try createAsset(
            at: assetURL,
            includesIndex: true,
            indexContents: Data(),
            modificationDate: modificationDate
        )
        #expect(!root.containsAsset)

        _ = try createAsset(at: assetURL, includesIndex: true, modificationDate: modificationDate)
        #expect(root.containsAsset)
    }

    @Test
    func aMissingFolderContainsNoAsset() {
        let rootURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )

        #expect(!DocumentationAssetRoot(url: rootURL).containsAsset)
    }
}

@Suite("Documentation Asset Locator Live Smoke", .enabled(if: LiveEnvironment.isAvailable), .serialized)
struct DocumentationAssetLocatorLiveSmokeTests {
    @Test
    func resolvesALiveDatabaseDirectoryContainingIndexSQL() throws {
        let databaseDirectoryURL = try DocumentationAssetLocator().databaseDirectoryURL()
        let indexURL = databaseDirectoryURL.appendingPathComponent("index.sql")

        #expect(FileManager.default.fileExists(atPath: databaseDirectoryURL.path))
        #expect(FileManager.default.fileExists(atPath: indexURL.path))
    }
}

private func makeTemporaryDirectory() throws -> URL {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString,
        isDirectory: true
    )
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    return directoryURL
}

/// Modification dates must be ones APFS can store. It clamps dates near `Date.distantPast` to a single value, which
/// would make every asset the same age.
private func createAsset(
    at assetURL: URL,
    includesIndex: Bool,
    indexContents: Data = Data("index".utf8),
    modificationDate: Date
) throws -> URL {
    let fileManager = FileManager.default
    let databaseDirectoryURL = assetURL.appendingPathComponent("AssetData", isDirectory: true).appendingPathComponent(
        "documentation-db",
        isDirectory: true
    )

    try fileManager.createDirectory(at: databaseDirectoryURL, withIntermediateDirectories: true)
    if includesIndex { try indexContents.write(to: databaseDirectoryURL.appendingPathComponent("index.sql")) }
    try fileManager.setAttributes([.modificationDate: modificationDate], ofItemAtPath: assetURL.path)
    return databaseDirectoryURL
}

private func canonicalFileURL(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }

private final class StubFileManager: FileManager {
    private let contentsOfDirectory: Result<[URL], Error>

    init(contentsOfDirectory: Result<[URL], Error>) {
        self.contentsOfDirectory = contentsOfDirectory
        super.init()
    }

    override func contentsOfDirectory(
        at url: URL,
        includingPropertiesForKeys keys: [URLResourceKey]?,
        options mask: DirectoryEnumerationOptions = []
    ) throws -> [URL] { try contentsOfDirectory.get() }
}
