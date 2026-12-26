import Foundation
import Testing

@testable import XCDocsBridge

@Suite("Vector search errors")
struct VectorSearchErrorOwnershipTests {
    /// VectorSearch autoreleases the errors it returns. Releasing one as if it were owned crashes the process when
    /// the autorelease pool drains, so each failure drains its own pool.
    @Test
    @PrivateObjectActor
    func failuresDoNotOverReleaseTheirErrors() {
        let missingURL = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString)")

        for _ in 0..<20 {
            autoreleasepool {
                #expect(throws: BridgeError.self) {
                    try VSKConfigObject(baseDirectoryURL: missingURL, numberOfProbes: 8, readOnly: true)
                }
            }
        }
    }
}
