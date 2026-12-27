import Foundation

/// "200K" is English. Before a translation it becomes 200,000 again, because "250k €" isn't what people write in Spanish.
/// The Mac app and the mobile app have the same file: changes belong in both.
enum FullNumbers {
    static func write(_ text: String, from language: String) -> String {
        guard language.hasPrefix("en"), text.contains("K") else { return text }
        // Not "4K video" or a "10K run".
        return text.replacingOccurrences(of: "(?<![\\p{L}\\p{N}.,:/_-])([1-9]\\d{1,2})K(?![\\p{L}\\p{N}_-]| (?:run|race|video|display|monitor|resolution|TV)\\b)", with: "$1,000", options: .regularExpression)
    }
}
