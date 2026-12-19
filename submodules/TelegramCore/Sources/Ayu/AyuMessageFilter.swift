import Foundation
import Postbox
import SwiftSignalKit

private final class AyuFilterCache {
    var pattern: String = ""
    var regexes: [NSRegularExpression] = []
    var literals: [String] = []
    var userIdsSource: String = ""
    var userIds: Set<Int64> = []
}

private let ayuFilterCache = Atomic(value: AyuFilterCache())

/// Local-only message filter: hides messages from chosen user ids and messages matching a pattern.
/// The pattern field takes one entry per line (or separated by ";;"). Every entry is tried as a regular expression
/// (case-insensitive) and also as a plain substring, so a bare word works even if it is not a valid regex.
/// Own messages are filtered too, so the filter can be tested in any chat.
public func ayuShouldHideMessage(_ message: Message) -> Bool {
    let userIdsSource = AyuConfig.filterUserIds
    let pattern = AyuConfig.filterRegex
    if userIdsSource.isEmpty && pattern.isEmpty {
        return false
    }
    return ayuFilterCache.with { cache -> Bool in
        if cache.userIdsSource != userIdsSource {
            cache.userIdsSource = userIdsSource
            var ids = Set<Int64>()
            for part in userIdsSource.components(separatedBy: CharacterSet(charactersIn: ", \n\t;")) {
                if let value = Int64(part) {
                    ids.insert(value)
                }
            }
            cache.userIds = ids
        }
        if cache.pattern != pattern {
            cache.pattern = pattern
            var regexes: [NSRegularExpression] = []
            var literals: [String] = []
            let normalized = pattern.replacingOccurrences(of: ";;", with: "\n")
            for line in normalized.components(separatedBy: CharacterSet.newlines) {
                let entry = line.trimmingCharacters(in: .whitespaces)
                if entry.isEmpty {
                    continue
                }
                literals.append(entry.lowercased())
                if let regex = try? NSRegularExpression(pattern: entry, options: [.caseInsensitive, .dotMatchesLineSeparators]) {
                    regexes.append(regex)
                }
            }
            cache.regexes = regexes
            cache.literals = literals
        }
        if let author = message.author, cache.userIds.contains(author.id.id._internalGetInt64Value()) {
            return true
        }
        if !message.text.isEmpty && (!cache.regexes.isEmpty || !cache.literals.isEmpty) {
            let text = message.text
            let lowered = text.lowercased()
            for literal in cache.literals {
                if lowered.contains(literal) {
                    return true
                }
            }
            let range = NSRange(location: 0, length: (text as NSString).length)
            for regex in cache.regexes {
                if regex.firstMatch(in: text, options: [], range: range) != nil {
                    return true
                }
            }
        }
        return false
    }
}
