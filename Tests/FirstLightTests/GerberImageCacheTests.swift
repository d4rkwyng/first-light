import Testing
import SwiftUI
import AppKit
@testable import FirstLight

/// GerberLayer.body used to read and decode its PNG on every run. The cache
/// loads each layer once per name, however many times bodies run.
@MainActor
@Suite(.serialized)
struct GerberImageCacheTests {

    @Test func manyImageLookupsLoadOnce() throws {
        GerberImageCache.reset()
        for _ in 0..<200 { #expect(GerberImageCache.image(named: "board-copper") != nil) }
        #expect(GerberImageCache.loadCounts["board-copper"] == 1)
    }

    @Test func manyBodyRunsDecodeEachLayerOnce() throws {
        GerberImageCache.reset()
        for _ in 0..<25 {
            // a fresh renderer re-runs every GerberLayer body
            let r = ImageRenderer(content: ZStack {
                GerberLayer(name: "board-copper")
                GerberLayer(name: "board-silk")
                GerberLayer(name: "board-power", opacity: 0.5)
            }.frame(width: 100, height: 60))
            #expect(r.cgImage != nil)
        }
        for name in ["board-copper", "board-silk", "board-power"] {
            #expect(GerberImageCache.loadCounts[name] == 1, "\(name): \(String(describing: GerberImageCache.loadCounts[name]))")
        }
    }

    @Test func aMissingLayerIsRememberedToo() {
        GerberImageCache.reset()
        for _ in 0..<10 { #expect(GerberImageCache.image(named: "no-such-layer") == nil) }
        #expect(GerberImageCache.loadCounts["no-such-layer"] == 1)
    }

    @Test func eachNameHasItsOwnEntry() {
        GerberImageCache.reset()
        _ = GerberImageCache.image(named: "board-copper")
        _ = GerberImageCache.image(named: "board-silk")
        _ = GerberImageCache.image(named: "board-copper")
        #expect(GerberImageCache.loadCounts == ["board-copper": 1, "board-silk": 1])
    }
}
