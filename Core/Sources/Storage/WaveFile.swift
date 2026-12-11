import Foundation

/// Reads and writes the mono 32-bit float WAV files kept inside a project package.
public enum WaveFile {
    public enum Failure: Error {
        case notAWaveFile
        case unsupportedFormat
    }

    public static func encode(samples: [Float], sampleRate: Double) -> Data {
        let dataSize = UInt32(samples.count * 4)
        var data = Data(capacity: 44 + samples.count * 4)
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(little: 36 + dataSize)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.append(little: UInt32(16))
        data.append(little: UInt16(3)) // IEEE float
        data.append(little: UInt16(1)) // mono
        data.append(little: UInt32(sampleRate))
        data.append(little: UInt32(sampleRate) * 4)
        data.append(little: UInt16(4))
        data.append(little: UInt16(32))
        data.append(contentsOf: Array("data".utf8))
        data.append(little: dataSize)
        samples.withUnsafeBufferPointer { data.append(Data(buffer: $0)) }
        return data
    }

    /// A stereo 16-bit file, the format every player and music app opens.
    public static func encodeStereo16(left: [Float], right: [Float], sampleRate: Double) -> Data {
        let frames = min(left.count, right.count)
        let dataSize = UInt32(frames * 4)
        var data = Data(capacity: 44 + frames * 4)
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(little: 36 + dataSize)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.append(little: UInt32(16))
        data.append(little: UInt16(1)) // integer PCM
        data.append(little: UInt16(2)) // stereo
        data.append(little: UInt32(sampleRate))
        data.append(little: UInt32(sampleRate) * 4)
        data.append(little: UInt16(4))
        data.append(little: UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        data.append(little: dataSize)
        var interleaved = [Int16](repeating: 0, count: frames * 2)
        for frame in 0..<frames {
            interleaved[frame * 2] = Int16((max(-1, min(1, left[frame])) * 32767).rounded()).littleEndian
            interleaved[frame * 2 + 1] = Int16((max(-1, min(1, right[frame])) * 32767).rounded()).littleEndian
        }
        interleaved.withUnsafeBufferPointer { data.append(Data(buffer: $0)) }
        return data
    }

    public static func decode(_ data: Data) throws -> (samples: [Float], sampleRate: Double) {
        let bytes = [UInt8](data)
        guard bytes.count >= 44, Array(bytes[0..<4]) == Array("RIFF".utf8), Array(bytes[8..<12]) == Array("WAVE".utf8) else {
            throw Failure.notAWaveFile
        }
        func value<T: FixedWidthInteger>(at offset: Int, as type: T.Type) -> T {
            bytes[offset..<offset + MemoryLayout<T>.size].reversed().reduce(T.zero) { ($0 << 8) | T($1) }
        }
        var offset = 12
        var sampleRate = 0.0
        while offset + 8 <= bytes.count {
            let identifier = Array(bytes[offset..<offset + 4])
            let size = Int(value(at: offset + 4, as: UInt32.self))
            let body = offset + 8
            guard body + size <= bytes.count else { throw Failure.notAWaveFile }
            if identifier == Array("fmt ".utf8) {
                guard size >= 16,
                      value(at: body, as: UInt16.self) == 3,
                      value(at: body + 2, as: UInt16.self) == 1,
                      value(at: body + 14, as: UInt16.self) == 32
                else { throw Failure.unsupportedFormat }
                sampleRate = Double(value(at: body + 4, as: UInt32.self))
            } else if identifier == Array("data".utf8) {
                guard sampleRate > 0 else { throw Failure.unsupportedFormat }
                let samples = stride(from: body, to: body + size - 3, by: 4).map {
                    Float(bitPattern: value(at: $0, as: UInt32.self))
                }
                return (samples, sampleRate)
            }
            offset = body + size + (size % 2)
        }
        throw Failure.notAWaveFile
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(little value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
