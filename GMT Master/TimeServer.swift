import Foundation
import Network

/// A server that tells the time over NTP (RFC 5905), as time.apple.com does.
struct TimeServer {
    struct Answer {
        /// The server's time, in seconds since 1970, less `ExactTime.uptime`.
        let offset: Double
        /// How long the question and the answer were under way. The offset is wrong by at most half of it.
        let roundTrip: Double
    }

    enum Failure: Error { case badAddress, badAnswer, noAnswer }

    private let endpoint: NWEndpoint

    /// - Parameter address: a name or an address, with a port if it isn't 123. IPv6 with a port is "[::1]:123".
    init?(_ address: String) {
        var host = address[...]
        var port = NWEndpoint.Port(integerLiteral: 123)
        if host.hasPrefix("["), let end = host.lastIndex(of: "]") {
            let rest = host[host.index(after: end)...]
            host = host[host.index(after: host.startIndex)..<end]
            guard rest.isEmpty || Self.port(in: rest, to: &port) else { return nil }
        } else if let colon = host.firstIndex(of: ":"), colon == host.lastIndex(of: ":") {
            guard Self.port(in: host[colon...], to: &port) else { return nil }
            host = host[..<colon]
        }
        guard !host.isEmpty, !host.contains(where: { $0.isWhitespace || "/?#@[]".contains($0) }) else { return nil }
        endpoint = .hostPort(host: NWEndpoint.Host(String(host)), port: port)
    }

    /// Reads ":123".
    private static func port(in text: Substring, to port: inout NWEndpoint.Port) -> Bool {
        guard text.first == ":", let number = UInt16(text.dropFirst()), number > 0,
              let value = NWEndpoint.Port(rawValue: number) else { return false }
        port = value
        return true
    }

    /// Asks several times, as often as servers allow. An answer that gets lost is left out, but not two before any came.
    func answers() -> AsyncThrowingStream<Answer, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    var connection = NetworkConnection(to: endpoint) { UDP() }
                    var answered = false
                    for number in 0..<6 {
                        if number > 0 { try await Task.sleep(for: .seconds(2)) }
                        do {
                            continuation.yield(try await Self.ask(over: connection))
                            answered = true
                        } catch Failure.badAnswer {
                            throw Failure.badAnswer
                        } catch {
                            guard answered || number == 0 else { throw error }
                            // Giving up on an answer ends the connection.
                            connection = NetworkConnection(to: endpoint) { UDP() }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func ask(over connection: NetworkConnection<UDP>) async throws -> Answer {
        try await withThrowingTaskGroup(of: Answer.self) { group in
            group.addTask { try await exchange(over: connection) }
            group.addTask {
                try await Task.sleep(for: .seconds(3))
                throw Failure.noAnswer
            }
            defer { group.cancelAll() }
            guard let answer = try await group.next() else { throw Failure.noAnswer }
            return answer
        }
    }

    private static func exchange(over connection: NetworkConnection<UDP>) async throws -> Answer {
        // Version 4, from a client. The server gives the last eight bytes back, which tells its answer from any other.
        // They're random, as nobody needs to know what this Mac's clock says.
        var question = Data(count: 48)
        question[0] = 0x23
        let mark = Data((0..<8).map { _ in UInt8.random(in: 0...255) })
        question.replaceSubrange(40..<48, with: mark)

        let sent = ExactTime.uptime
        try await connection.send(question)
        while true {
            let bytes = [UInt8](try await connection.receive().content)
            let received = ExactTime.uptime
            guard bytes.count >= 48, Data(bytes[24..<32]) == mark else { continue }
            return try read(bytes, sent: sent, received: received)
        }
    }

    static func read(_ bytes: [UInt8], sent: Double, received: Double) throws -> Answer {
        // From a server, which knows the time itself and isn't telling people to go away.
        guard bytes[0] & 7 == 4, bytes[0] >> 6 != 3, (1...15).contains(bytes[1]),
              let arrival = time(bytes[32..<40]), let departure = time(bytes[40..<48]), departure >= arrival else {
            throw Failure.badAnswer
        }
        return Answer(offset: ((arrival - sent) + (departure - received)) / 2,
                      roundTrip: max(0, (received - sent) - (departure - arrival)))
    }

    /// Seconds since 1970, from 32 bits of seconds and 32 of their fraction. The seconds start from 1900, and once more
    /// in 2036.
    private static func time(_ bytes: ArraySlice<UInt8>) -> Double? {
        let value = bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard value != 0 else { return nil }
        let seconds = Double(value >> 32) + (value >> 63 == 0 ? 4_294_967_296 : 0)
        return seconds - 2_208_988_800 + Double(value & 0xFFFF_FFFF) / 4_294_967_296
    }
}
