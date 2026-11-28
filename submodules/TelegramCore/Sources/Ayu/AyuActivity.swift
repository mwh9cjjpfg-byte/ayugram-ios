import Foundation
import Postbox

/// Local record of when a person last did something visible in a chat with you
/// (wrote a message, started typing, read your message). Nothing is requested from the server.
public enum AyuActivity {
    private static let key = "ayu.chatActivity"
    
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
    }
    
    public static func lastActivity(_ peerId: PeerId) -> Int32? {
        let id = String(peerId.id._internalGetInt64Value())
        let dict = (UserDefaults.standard.dictionary(forKey: key) as? [String: Int32]) ?? [:]
        return dict[id]
    }
    
    /// Compact text for the chat title: "23:40" for today, "28.11" for earlier days.
    public static func shortDescription(_ peerId: PeerId) -> String? {
        guard let value = lastActivity(peerId) else {
            return nil
        }
        let date = Date(timeIntervalSince1970: Double(value))
        let calendar = Calendar.current
        let components = calendar.dateComponents([.day, .month, .hour, .minute], from: date)
        if calendar.isDateInToday(date) {
            return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
        } else {
            return String(format: "%02d.%02d", components.day ?? 0, components.month ?? 0)
        }
    }
}
