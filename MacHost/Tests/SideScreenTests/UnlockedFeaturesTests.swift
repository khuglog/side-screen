import Foundation
import Network
import XCTest
@testable import SideScreen

final class UnlockedFeaturesTests: XCTestCase {
    // MARK: - Audio Wire & PCM Conversion

    func testAudioPacketHeaderAndPayload() {
        let pcm = Data([0x01, 0x02, 0x03, 0x04])
        let packet = AudioWireCodec.encodeAudioPacket(pcmData: pcm, sampleRate: 48000, channels: 2)

        XCTAssertEqual(packet.count, AudioWireCodec.headerLength + pcm.count)
        XCTAssertEqual(packet[0], AudioWireCodec.audioFrameMessageType)

        let payloadLen = packet.subdata(in: 1..<5).withUnsafeBytes {
            Int(Int32(bigEndian: $0.load(as: Int32.self)))
        }
        let sampleRate = packet.subdata(in: 5..<9).withUnsafeBytes {
            Int(Int32(bigEndian: $0.load(as: Int32.self)))
        }
        let channels = Int(packet[9])

        XCTAssertEqual(payloadLen, 4)
        XCTAssertEqual(sampleRate, 48000)
        XCTAssertEqual(channels, 2)
        XCTAssertEqual(packet.subdata(in: 10..<14), pcm)
    }

    func testPlanarFloat32ConvertsToInterleavedPCM16LE() {
        let left: [Float] = [0.0, 1.0, -1.0, 2.0] // 2.0 clamps to +1.0
        let right: [Float] = [0.5, -0.5, Float.nan, -2.0] // -2.0 clamps to -1.0

        let pcm = left.withUnsafeBufferPointer { lBuf in
            right.withUnsafeBufferPointer { rBuf in
                AudioPCMConverter.convertPlanarFloat32(planes: [lBuf, rBuf], frameCount: 4)
            }
        }

        XCTAssertEqual(pcm.count, 4 * 2 * 2)
        let samples: [Int16] = pcm.withUnsafeBytes { raw in
            let bound = raw.bindMemory(to: Int16.self)
            return bound.map { Int16(littleEndian: $0) }
        }
        XCTAssertEqual(samples[0], 0)
        XCTAssertEqual(samples[1], 16384)
        XCTAssertEqual(samples[2], 32767)
        XCTAssertEqual(samples[3], -16384)
        XCTAssertEqual(samples[4], -32767)
        XCTAssertEqual(samples[5], 0) // NaN -> 0
        XCTAssertEqual(samples[6], 32767)
        XCTAssertEqual(samples[7], -32767)
    }

    func testInterleavedFloat32ConvertsCorrectly() {
        let interleaved: [Float] = [0.0, 1.0, -1.0, 0.5]
        let pcm = interleaved.withUnsafeBufferPointer { buf in
            AudioPCMConverter.convertInterleavedFloat32(
                samples: buf,
                sourceChannels: 2,
                outputChannels: 2,
                frameCount: 2
            )
        }

        let samples: [Int16] = pcm.withUnsafeBytes { raw in
            raw.bindMemory(to: Int16.self).map { Int16(littleEndian: $0) }
        }
        XCTAssertEqual(samples, [0, 32767, -32767, 16384])
    }

    // MARK: - Multi-Display Slot Configuration

    func testDisplaySlotPortsAreConsecutiveFromBase() {
        let slot0 = DisplaySlotConfig.makeDefault(id: 0)
        let slot1 = DisplaySlotConfig.makeDefault(id: 1)
        let slot2 = DisplaySlotConfig.makeDefault(id: 2)

        XCTAssertEqual(slot0.port(basePort: 54321), 54321)
        XCTAssertEqual(slot1.port(basePort: 54321), 54322)
        XCTAssertEqual(slot2.port(basePort: 54321), 54323)
    }

    func testDisplaySlotRotationSwapsWidthAndHeight() {
        var slot = DisplaySlotConfig.makeDefault(id: 0)
        slot.resolution = "2560x1600"
        slot.rotation = 0
        XCTAssertEqual(slot.resolutionSize.width, 2560)
        XCTAssertEqual(slot.resolutionSize.height, 1600)

        slot.rotation = 90
        XCTAssertEqual(slot.resolutionSize.width, 1600)
        XCTAssertEqual(slot.resolutionSize.height, 2560)
    }

    // MARK: - Per-Display Tablet Pinning

    func testDevicePinMatcherAllowsAutomaticAndMatchingClients() {
        XCTAssertTrue(DevicePinMatcher.allows(allowedKey: nil, clientKey: "uuid-1", clientName: "Tab S9"))
        XCTAssertTrue(DevicePinMatcher.allows(allowedKey: "", clientKey: "uuid-1", clientName: "Tab S9"))
        XCTAssertTrue(DevicePinMatcher.allows(allowedKey: "uuid-1", clientKey: "UUID-1", clientName: "Tab S9"))
        XCTAssertTrue(DevicePinMatcher.allows(allowedKey: "name:Tab S9", clientKey: "uuid-2", clientName: "Tab S9"))
        XCTAssertFalse(DevicePinMatcher.allows(allowedKey: "uuid-1", clientKey: "uuid-2", clientName: "Pixel Tablet"))
    }

    // MARK: - StreamingServer Audio & Pin Enforcement

    func testStreamingServerRejectsUnpinnedTablet() async throws {
        let server = StreamingServer(port: 0)
        server.allowedClientKey = "11111111-1111-1111-1111-111111111111"
        defer { server.stop() }

        let rejected = expectation(description: "rejected mismatched client")
        var rejectedName: String?
        server.onClientRejectedByPin = { name in
            rejectedName = name
            rejected.fulfill()
        }
        try await server.start()

        let port = try XCTUnwrap(server.boundPort)
        let conn = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let ready = expectation(description: "connected")
        conn.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        conn.start(queue: DispatchQueue(label: "UnlockedFeaturesTests.pinClient"))
        defer { conn.cancel() }
        await fulfillment(of: [ready], timeout: 2)

        let otherIdentity = DeviceIdentity(id: "22222222-2222-2222-2222-222222222222", name: "Other Tab")
        var hello = Data([18])
        hello.append(try XCTUnwrap(DeviceIdentityCodec.encode(otherIdentity)))
        hello.append(8)
        conn.send(content: hello, completion: .contentProcessed { _ in })

        await fulfillment(of: [rejected], timeout: 2)
        XCTAssertEqual(rejectedName, "Other Tab")
    }

    func testStreamingServerSendsAudioOnlyToOptedInClient() async throws {
        let server = StreamingServer(port: 0)
        server.audioEnabled = true
        defer { server.stop() }

        let connected = expectation(description: "server connected")
        server.onClientConnected = { connected.fulfill() }
        try await server.start()

        let port = try XCTUnwrap(server.boundPort)
        let conn = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let ready = expectation(description: "client ready")
        conn.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        conn.start(queue: DispatchQueue(label: "UnlockedFeaturesTests.audioClient"))
        defer { conn.cancel() }
        await fulfillment(of: [ready], timeout: 2)

        // Opt-in to audio (type 15) + frame metadata (type 8)
        conn.send(content: Data([AudioWireCodec.clientSupportsAudioMessageType, 8]), completion: .contentProcessed { _ in })
        await fulfillment(of: [connected], timeout: 2)

        // Drain the initial display config (13 bytes: type 1 + width + height + transform)
        let gotConfig = expectation(description: "display config received")
        conn.receive(minimumIncompleteLength: 13, maximumLength: 13) { _, _, _, _ in
            gotConfig.fulfill()
        }
        await fulfillment(of: [gotConfig], timeout: 2)

        let payload = Data([0x10, 0x20, 0x30, 0x40])
        server.sendAudioFrame(payload, sampleRate: 48000, channels: 2)

        let gotAudio = expectation(description: "audio packet received")
        var receivedPacket: Data?
        conn.receive(minimumIncompleteLength: AudioWireCodec.headerLength + payload.count, maximumLength: 64) { data, _, _, _ in
            receivedPacket = data
            gotAudio.fulfill()
        }
        await fulfillment(of: [gotAudio], timeout: 2)

        let packet = try XCTUnwrap(receivedPacket)
        XCTAssertEqual(packet.first, AudioWireCodec.audioFrameMessageType)
        XCTAssertEqual(packet.suffix(payload.count), payload)
    }
}
