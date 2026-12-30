import Foundation

/// The wozmon text format — shared by tape recording, the custom-tape
/// loader, and the verifier, so what we write always reloads.
enum TapeText {
    static func encode(bytes: [UInt8], from address: Int) -> String {
        var lines: [String] = []
        var cursor = address
        for chunk in stride(from: 0, to: bytes.count, by: 8) {
            let slice = bytes[chunk..<min(chunk + 8, bytes.count)]
            let hex = slice.map { String(format: "%02X", $0) }
                .joined(separator: " ")
            lines.append(String(format: "%04X: ", cursor) + hex)
            cursor += 8
        }
        return lines.joined(separator: "\n")
    }

    /// A line without an address (": A9 0D") goes on where the last one ended,
    /// as it does when typed into the monitor.
    static func parse(_ text: String) -> [(address: UInt16, bytes: [UInt8])] {
        var chunks: [(UInt16, [UInt8])] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let label = parts[0].trimmingCharacters(in: .whitespaces)
            let next = label.isEmpty ? chunks.last.map { $0.0 &+ UInt16($0.1.count) } : nil
            guard let address = next ?? UInt16(label, radix: 16) else { continue }
            // A dump may separate hex bytes with any run of spaces or tabs.
            let bytes = parts[1].split(whereSeparator: { $0 == " " || $0 == "\t" }).compactMap {
                UInt8($0, radix: 16)
            }
            guard !bytes.isEmpty else { continue }
            chunks.append((address, bytes))
        }
        return chunks
    }

    /// The run command a dump ends with ("280R"), if it has one.
    static func runAddress(_ text: String) -> UInt16? {
        guard let last = text.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces).uppercased() })
            .last(where: { !$0.isEmpty }), last.hasSuffix("R") else { return nil }
        return UInt16(last.dropLast(), radix: 16)
    }
}
