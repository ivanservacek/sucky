import AudioToolbox
import CoreAudioKit

/// The entry point a plug-in host calls to get the instrument.
public final class AudioUnitFactory: NSObject, AUAudioUnitFactory {
    public func beginRequest(with context: NSExtensionContext) {}

    public func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        try SuckyUnitAudioUnit(componentDescription: componentDescription, options: [])
    }
}
