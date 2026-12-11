import Testing
@testable import AudioEngine

@Suite struct EngineConfigurationTests {
    @Test func defaultsMatchTheQualityBar() {
        let configuration = EngineConfiguration()
        #expect(configuration.maxVoices == 64)
        #expect(configuration.channelCount == 2)
        #expect(configuration.padCount == 48)
    }
}
