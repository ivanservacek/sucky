import Model

/// Fixed limits the render thread preallocates for. Nothing here changes while audio runs.
public struct EngineConfiguration: Sendable, Hashable {
    public var sampleRate: Double
    public var maxVoices: Int
    public var channelCount: Int

    public init(sampleRate: Double = 48_000, maxVoices: Int = 64, channelCount: Int = 2) {
        self.sampleRate = sampleRate
        self.maxVoices = maxVoices
        self.channelCount = channelCount
    }

    public static let `default` = EngineConfiguration()

    /// Total number of pads the engine must be able to address.
    public var padCount: Int { GroupID.allCases.count * PadGroup.padCount }
}
