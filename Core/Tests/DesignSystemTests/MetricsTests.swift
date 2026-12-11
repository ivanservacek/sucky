import Testing
@testable import DesignSystem

@Suite struct MetricsTests {
    @Test func keySizeFillsAvailableWidth() {
        #expect(Metrics.keySize(forWidth: 400, columns: 4, spacing: 8) == 94)
    }

    @Test func keySizeNeverDropsBelowMinimumTouchTarget() {
        #expect(Metrics.keySize(forWidth: 100, columns: 4, spacing: 8) == 44)
        #expect(Metrics.keySize(forWidth: 100, columns: 0, spacing: 8) == 44)
    }

    @Test func everyColorwayHasItsOwnPalette() {
        #expect(Colorway.standard.palette == .standard)
        #expect(Colorway.darkAmbient.palette == .darkAmbient)
        #expect(Palette.standard != Palette.darkAmbient)
    }
}
