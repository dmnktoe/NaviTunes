import Testing
@testable import DesignSystem

@Suite("Compilation mosaic")
struct CompilationMosaicTests {
    @Test("Two or three covers fill all four tiles, repeating along the diagonal")
    func fillsFourTiles() {
        #expect(CompilationMosaic.tiles(["a", "b"]) == ["a", "b", "b", "a"])
        #expect(CompilationMosaic.tiles(["a", "b", "c"]) == ["a", "b", "c", "a"])
    }

    @Test("One cover stays alone, more than four are cut to four")
    func keepsOneAndCutsMany() {
        #expect(CompilationMosaic.tiles([]) == [])
        #expect(CompilationMosaic.tiles(["a"]) == ["a"])
        #expect(CompilationMosaic.tiles(["a", "b", "c", "d", "e"]) == ["a", "b", "c", "d"])
    }
}
