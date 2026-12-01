import Foundation
import CoreMedia
import AudioToolbox

/// Wire constants and packet encoding for Mac -> Android system audio streaming.
/// Uses the previously reserved wire types 15 (client opt-in) and 16 (PCM audio packet).
enum AudioWireCodec {
    /// Client -> Server, 1-byte payload-free opt-in sent before type 8.
    /// Older hosts consume unknown 1-byte messages safely.
    static let clientSupportsAudioMessageType: UInt8 = 15

    /// Server -> Client audio packet:
    /// `[1B type=16][4B BE payloadLen][4B BE sampleRate][1B channels][PCM16LE interleaved]`
    /// Sent ONLY to clients that opted in via type 15.
    static let audioFrameMessageType: UInt8 = 16

    static let headerLength = 10

    static func encodeAudioPacket(pcmData: Data, sampleRate: Int, channels: Int) -> Data {
        var packet = Data(capacity: headerLength + pcmData.count)
        packet.append(audioFrameMessageType)

        var len = Int32(pcmData.count).bigEndian
        withUnsafeBytes(of: &len) { packet.append(contentsOf: $0) }

        var rate = Int32(sampleRate).bigEndian
        withUnsafeBytes(of: &rate) { packet.append(contentsOf: $0) }

        packet.append(UInt8(clamping: max(1, min(2, channels))))
        packet.append(pcmData)
        return packet
    }
}

/// Converts ScreenCaptureKit audio `CMSampleBuffer` (typically non-interleaved Float32 48 kHz stereo)
/// into interleaved signed 16-bit little-endian PCM suitable for Android `AudioTrack`.
enum AudioPCMConverter {
    struct EncodedAudio {
        let pcm16LE: Data
        let sampleRate: Int
        let channels: Int
    }

    static func convert(sampleBuffer: CMSampleBuffer) -> EncodedAudio? {
        guard CMSampleBufferIsValid(sampleBuffer),
              CMSampleBufferDataIsReady(sampleBuffer),
              let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return nil
        }

        let asbd = asbdPtr.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM else { return nil }

        let sampleRate = max(8000, Int(asbd.mSampleRate.rounded()))
        let sourceChannels = Int(asbd.mChannelsPerFrame)
        guard sourceChannels >= 1 else { return nil }

        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return nil }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let isSignedInt = (asbd.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0

        // Ask CoreMedia how large the AudioBufferList needs to be (planar stereo has 2 buffers).
        var bufferListSizeNeeded = 0
        let sizeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &bufferListSizeNeeded,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard sizeStatus == noErr || sizeStatus == kCMSampleBufferError_BufferHasNoSampleSizes,
              bufferListSizeNeeded > 0 else {
            return nil
        }

        let rawBufferList = UnsafeMutableRawPointer.allocate(
            byteCount: bufferListSizeNeeded,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawBufferList.deallocate() }
        let audioBufferListPtr = rawBufferList.assumingMemoryBound(to: AudioBufferList.self)

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: audioBufferListPtr,
            bufferListSize: bufferListSizeNeeded,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferListPtr)
        guard !buffers.isEmpty else { return nil }

        let outChannels = min(2, sourceChannels)

        if isFloat && asbd.mBitsPerChannel == 32 {
            if isNonInterleaved {
                var planes: [UnsafeBufferPointer<Float>] = []
                for ch in 0..<outChannels {
                    guard ch < buffers.count, let ptr = buffers[ch].mData else { return nil }
                    let count = Int(buffers[ch].mDataByteSize) / MemoryLayout<Float>.size
                    planes.append(UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: Float.self), count: count))
                }
                let data = convertPlanarFloat32(planes: planes, frameCount: frameCount)
                return data.isEmpty ? nil : EncodedAudio(pcm16LE: data, sampleRate: sampleRate, channels: outChannels)
            } else {
                guard let ptr = buffers[0].mData else { return nil }
                let sampleCount = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
                let samples = UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: Float.self), count: sampleCount)
                let data = convertInterleavedFloat32(
                    samples: samples,
                    sourceChannels: sourceChannels,
                    outputChannels: outChannels,
                    frameCount: frameCount
                )
                return data.isEmpty ? nil : EncodedAudio(pcm16LE: data, sampleRate: sampleRate, channels: outChannels)
            }
        }

        if isSignedInt && asbd.mBitsPerChannel == 16 && !isNonInterleaved && sourceChannels == outChannels {
            guard let ptr = buffers[0].mData else { return nil }
            let byteCount = min(Int(buffers[0].mDataByteSize), frameCount * outChannels * 2)
            guard byteCount > 0 else { return nil }
            return EncodedAudio(pcm16LE: Data(bytes: ptr, count: byteCount), sampleRate: sampleRate, channels: outChannels)
        }

        return nil
    }

    static func convertPlanarFloat32(planes: [UnsafeBufferPointer<Float>], frameCount: Int) -> Data {
        let channels = planes.count
        guard channels > 0, frameCount > 0 else { return Data() }
        let safeFrames = planes.reduce(frameCount) { min($0, $1.count) }
        guard safeFrames > 0 else { return Data() }

        var output = Data(count: safeFrames * channels * 2)
        output.withUnsafeMutableBytes { rawOut in
            let dst = rawOut.bindMemory(to: Int16.self)
            var outIndex = 0
            for frame in 0..<safeFrames {
                for ch in 0..<channels {
                    dst[outIndex] = floatToInt16LE(planes[ch][frame])
                    outIndex += 1
                }
            }
        }
        return output
    }

    static func convertInterleavedFloat32(
        samples: UnsafeBufferPointer<Float>,
        sourceChannels: Int,
        outputChannels: Int,
        frameCount: Int
    ) -> Data {
        guard sourceChannels > 0, outputChannels > 0, frameCount > 0 else { return Data() }
        let safeFrames = min(frameCount, samples.count / sourceChannels)
        guard safeFrames > 0 else { return Data() }

        var output = Data(count: safeFrames * outputChannels * 2)
        output.withUnsafeMutableBytes { rawOut in
            let dst = rawOut.bindMemory(to: Int16.self)
            var outIndex = 0
            for frame in 0..<safeFrames {
                let base = frame * sourceChannels
                for ch in 0..<outputChannels {
                    dst[outIndex] = floatToInt16LE(samples[base + ch])
                    outIndex += 1
                }
            }
        }
        return output
    }

    @inline(__always)
    static func floatToInt16LE(_ sample: Float) -> Int16 {
        if sample.isNaN { return 0 }
        let clamped = max(-1.0, min(1.0, sample))
        let scaled = clamped >= 1.0 ? 32767.0 : Double(clamped) * 32767.0
        return Int16(clamping: Int(scaled.rounded())).littleEndian
    }
}
