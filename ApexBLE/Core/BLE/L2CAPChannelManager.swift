@preconcurrency import CoreBluetooth
import Foundation

/// Status of the Bluetooth Low Energy L2CAP Connection-Oriented Channel (CoC).
public enum L2CAPChannelState: Sendable, Equatable {
    case closed
    case opening(psm: UInt16)
    case active(psm: UInt16, bytesReceived: UInt64)
    case fault(String)

    public var label: String {
        switch self {
        case .closed: return "L2CAP CLOSED"
        case .opening(let psm): return String(format: "OPENING PSM 0x%04X", psm)
        case .active(let psm, _): return String(format: "CHANNEL 0x%04X ACTIVE", psm)
        case .fault(let msg): return "L2CAP FAULT: \(msg)"
        }
    }
}

/// Thread-safe transfer box for `CBL2CAPChannel`, whose Foundation `InputStream`/`OutputStream`
/// properties are non-`Sendable` in Swift 6 strict concurrency.
public final class L2CAPChannelBox: @unchecked Sendable {
    public let channel: CBL2CAPChannel

    public init(_ channel: CBL2CAPChannel) {
        self.channel = channel
    }
}

/// Manages direct L2CAP socket streaming (`CBL2CAPChannel`) for high-throughput bulk telemetry.
public actor L2CAPChannelManager {
    private var activeChannel: L2CAPChannelBox?
    private var activePSM: UInt16?
    private var bytesReceived: UInt64 = 0
    private var streamTask: Task<Void, Never>?

    private let stateHub = AsyncStreamHub<L2CAPChannelState>(bufferingPolicy: .bufferingNewest(32))
    private let inboundHub = AsyncStreamHub<Data>(bufferingPolicy: .bufferingNewest(256))

    public init() {}

    public func stateStream() async -> AsyncStream<L2CAPChannelState> {
        await stateHub.subscribe()
    }

    public func dataStream() async -> AsyncStream<Data> {
        await inboundHub.subscribe()
    }

    /// Attaches an opened CoreBluetooth L2CAP channel and begins non-blocking stream reads.
    public func attach(channelBox: L2CAPChannelBox) async {
        await close()

        let channel = channelBox.channel
        let psm = channel.psm
        guard let inputStream = channel.inputStream,
              let outputStream = channel.outputStream else {
            await reportFault("Missing L2CAP input/output stream")
            return
        }

        activeChannel = channelBox
        activePSM = psm
        bytesReceived = 0

        inputStream.open()
        outputStream.open()

        await stateHub.yield(.active(psm: psm, bytesReceived: 0))

        streamTask = Task.detached(priority: .userInitiated) { [weak self, channelBox] in
            guard let stream = channelBox.channel.inputStream else { return }
            let bufferSize = 1024
            var buffer = [UInt8](repeating: 0, count: bufferSize)

            while !Task.isCancelled {
                if stream.hasBytesAvailable {
                    let readCount = stream.read(&buffer, maxLength: bufferSize)
                    if readCount > 0 {
                        let chunk = Data(buffer[0..<readCount])
                        await self?.handleInboundChunk(chunk, psm: psm)
                    } else if readCount < 0 {
                        let msg = stream.streamError?.localizedDescription ?? "Stream read error"
                        await self?.reportFault(msg)
                        break
                    }
                } else if stream.streamStatus == .atEnd || stream.streamStatus == .closed {
                    break
                } else {
                    try? await Task.sleep(for: .milliseconds(5))
                }
            }
        }
    }

    /// Marks a simulated L2CAP CoC channel active and forwards synthetic frames through the same data hub.
    public func activateSimulated(psm: UInt16 = 0x0084) async {
        await close()
        activePSM = psm
        bytesReceived = 0
        await stateHub.yield(.active(psm: psm, bytesReceived: 0))
    }

    public func injectSimulatedFrame(_ data: Data) async {
        guard let psm = activePSM else { return }
        await handleInboundChunk(data, psm: psm)
    }

    /// Writes outbound control or payload bytes directly onto the open L2CAP output stream.
    @discardableResult
    public func write(_ data: Data) -> Bool {
        guard let outputStream = activeChannel?.channel.outputStream, !data.isEmpty else {
            return false
        }
        return data.withUnsafeBytes { rawPtr in
            guard let base = rawPtr.bindMemory(to: UInt8.self).baseAddress else { return false }
            let written = outputStream.write(base, maxLength: data.count)
            return written == data.count
        }
    }

    public func close() async {
        streamTask?.cancel()
        streamTask = nil
        activeChannel?.channel.inputStream?.close()
        activeChannel?.channel.outputStream?.close()
        activeChannel = nil
        activePSM = nil
        await stateHub.yield(.closed)
    }

    private func handleInboundChunk(_ chunk: Data, psm: UInt16) async {
        bytesReceived += UInt64(chunk.count)
        await inboundHub.yield(chunk)
        await stateHub.yield(.active(psm: psm, bytesReceived: bytesReceived))
    }

    private func reportFault(_ message: String) async {
        await stateHub.yield(.fault(message))
    }
}
