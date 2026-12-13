import Foundation

/// Text of a message as the person typed it. Photos travel as `@.rbit/attachments/<name>` references
/// (the computer writes them there), and those references are hidden from the chat.
enum PromptText {
    static let attachmentMarker = "@.rbit/attachments/"

    private static let referencePattern = try? NSRegularExpression(
        pattern: #"\s*@\.rbit/attachments/[0-9a-f]{32}\.(?:png|jpe?g|webp|gif)"#
    )

    static func visible(_ raw: String) -> String {
        guard raw.contains(attachmentMarker), let pattern = referencePattern else { return raw }
        let range = NSRange(raw.startIndex..., in: raw)
        let cleaned = pattern.stringByReplacingMatches(in: raw, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Фото" : cleaned
    }
}
