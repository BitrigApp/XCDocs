import Foundation
import XCDocsBridge

/// A folder a client looks in for a documentation asset.
///
/// An asset is a bundle with the asset extension, laid out as Xcode's download is, with its index at
/// AssetData/documentation-db/index.sql. The folder can hold several, and a client reads the newest
/// one whose index isn't empty.
public struct DocumentationAssetRoot: Hashable, Sendable {
    /// The folder that holds the asset bundles.
    public var url: URL

    /// Creates a root for the asset bundles in a folder.
    ///
    /// - Parameter url: The folder that holds the asset bundles.
    public init(url: URL) { self.url = url }

    /// The folder where macOS keeps the documentation asset that Xcode downloads.
    public static let system = DocumentationAssetRoot(url: DocumentationAssetLocator.systemAssetRootURL)

    /// Whether the folder holds an asset whose index can be read and isn't empty.
    public var containsAsset: Bool { (try? DocumentationAssetLocator(assetRootURL: url).databaseDirectoryURL()) != nil }
}
