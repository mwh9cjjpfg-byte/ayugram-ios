import Foundation
import Postbox

/// Local record of when a person last did something visible in a chat with you
/// (wrote a message, started typing, read your message). Nothing is requested from the server.
public enum AyuActivity {
    private static let key = "ayu.chatActivity"
    
    /// Posted (any thread) whenever a stored activity time changes, so a visible chat title can redraw its second row.
    public static let didChangeNotification = Notification.Name("ayu.chatActivity.didChange")
    
    public static func record(_ peerId: PeerId, timestamp: Int32? = nil) {
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return
        }
        let value = timestamp ?? Int32(Date().timeIntervalSince1970)
        let id = String(peerId.id._internalGetInt64Value())
        var dict = (UserDefaults.standard.dictionary(forKey: key) as? [String: Int32]) ?? [:]
        if let current = dict[id], current >= value {
            return
        }
        dict[id] = value
        UserDefaults.standard.set(dict, forKey: key)
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }
    
    public static func lastActivity(_ peerId: PeerId) -> Int32? {
        let id = String(peerId.id._internalGetInt64Value())
        let dict = (UserDefaults.standard.dictionary(forKey: key) as? [String: Int32]) ?? [:]
        return dict[id]
    }
    
    /// Second row of the chat title for a person who hides their exact "last seen":
    /// "в чате ~14:32:07" (today), "в чате ~вчера 23:15", "в чате ~28.11 09:40".
    /// nil when the status is exact (online / seen at an exact time) or nothing was ever recorded.
    public static func approximateLine(_ peerId: PeerId, status: UserPresenceStatus) -> String? {
        switch status {
        case .present:
            return nil
        case .none, .recently, .lastWeek, .lastMonth:
            break
        }
        guard let value = lastActivity(peerId) else {
            return nil
        }
        let date = Date(timeIntervalSince1970: Double(value))
        let calendar = Calendar.current
        let c = calendar.dateComponents([.day, .month, .hour, .minute, .second], from: date)
        let hour = c.hour ?? 0
        let minute = c.minute ?? 0
        if calendar.isDateInToday(date) {
            return String(format: "в чате ~%02d:%02d:%02d", hour, minute, c.second ?? 0)
        } else if calendar.isDateInYesterday(date) {
            return String(format: "в чате ~вчера %02d:%02d", hour, minute)
        } else {
            return String(format: "в чате ~%02d.%02d %02d:%02d", c.day ?? 0, c.month ?? 0, hour, minute)
        }
    }
}
