import Testing
import Foundation
@testable import FirstLight

/// The compiled CRT shader must load on the oldest macOS the app supports.
/// 1.0.0 to 1.0.2 shipped one compiled for macOS 26: on macOS 15 it did not
/// load, and the monitor stayed black while View > CRT Effects was on.
struct CRTShaderTests {
    /// Package.swift's `platforms`, and LSMinimumSystemVersion in the app.
    static let minimumMacOS = 15

    @Test func compiledForTheOldestSupportedMacOS() throws {
        let url = try #require(FirstLightResources.bundle.url(forResource: "CRT",
                                                              withExtension: "metallib",
                                                              subdirectory: "Resources"))
        let header = [UInt8](try Data(contentsOf: url).prefix(16))
        try #require(header.count == 16)
        #expect(Array(header[0..<4]) == Array("MTLB".utf8))
        // Bytes 12-13, little endian: the major macOS version it was compiled for.
        let target = Int(header[12]) | Int(header[13]) << 8
        #expect(target == Self.minimumMacOS,
                "CRT.metallib is compiled for macOS \(target); rebuild it with Scripts/build-shader.sh")
    }
}
