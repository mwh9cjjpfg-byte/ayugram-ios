import Foundation

/// Local-only switches for the "ghost mode" and "keep deleted messages" features.
/// Values live in UserDefaults and never leave the device.
public enum AyuConfig {
    private static let defaults = UserDefaults.standard

    private enum Key: String {
        case visualMessageEditor = "ayu.visualMessageEditor"
        case dontSendReadReceipts = "ayu.dontSendReadReceipts"
        case dontSendTyping = "ayu.dontSendTyping"
        case dontSendOnline = "ayu.dontSendOnline"
        case dontReadStories = "ayu.dontReadStories"
        case keepDeletedMessages = "ayu.keepDeletedMessages"
        case keepSecretChatMessages = "ayu.keepSecretChatMessages"
        case dontSendScreenshotNotifications = "ayu.dontSendScreenshotNotifications"
        case disableAds = "ayu.disableAds"
        case localPremium = "ayu.localPremium"
        case keepSelfDestructingMedia = "ayu.keepSelfDestructingMedia"
        case allowScreenshots = "ayu.allowScreenshots"
        case bypassCopyProtection = "ayu.bypassCopyProtection"
        case showChatActivity = "ayu.showChatActivity"
        case hidePhone = "ayu.hidePhone"
        case localTranscription = "ayu.localTranscription"
    }

    private static func get(_ key: Key) -> Bool {
        return defaults.bool(forKey: key.rawValue)
    }

    private static func set(_ key: Key, _ value: Bool) {
        defaults.set(value, forKey: key.rawValue)
    }


    /// Enable local-only visual overrides for message text and attached media.
    public static var visualMessageEditor: Bool {
        get { return get(.visualMessageEditor) }
        set {
            set(.visualMessageEditor, newValue)
            NotificationCenter.default.post(name: Notification.Name("AyuVisualMessageEditorChanged"), object: nil)
        }
    }

    private static func visualMessageKey(accountPeerId: Int64, peerId: Int64, namespace: Int32, messageId: Int32) -> String {
        return "\(accountPeerId):\(peerId):\(namespace):\(messageId)"
    }

    public static func visualMessageText(accountPeerId: Int64, peerId: Int64, namespace: Int32, messageId: Int32) -> String? {
        let values = defaults.dictionary(forKey: "ayu.visualMessageTexts") as? [String: String] ?? [:]
        return values[visualMessageKey(accountPeerId: accountPeerId, peerId: peerId, namespace: namespace, messageId: messageId)]
    }

    public static func setVisualMessageText(_ text: String?, accountPeerId: Int64, peerId: Int64, namespace: Int32, messageId: Int32) {
        let key = visualMessageKey(accountPeerId: accountPeerId, peerId: peerId, namespace: namespace, messageId: messageId)
        var values = defaults.dictionary(forKey: "ayu.visualMessageTexts") as? [String: String] ?? [:]
        values[key] = text
        if text == nil {
            values.removeValue(forKey: key)
        }
        defaults.set(values, forKey: "ayu.visualMessageTexts")
    }

    public static func visualMediaOverride(accountPeerId: Int64, peerId: Int64, namespace: Int32, messageId: Int32) -> (fileName: String, mediaType: String)? {
        let values = defaults.dictionary(forKey: "ayu.visualMessageMedia") as? [String: [String: String]] ?? [:]
        let key = visualMessageKey(accountPeerId: accountPeerId, peerId: peerId, namespace: namespace, messageId: messageId)
        guard let value = values[key], let fileName = value["fileName"], let mediaType = value["mediaType"] else {
            return nil
        }
        return (fileName, mediaType)
    }

    @discardableResult
    public static func setVisualMediaOverride(fileName: String?, mediaType: String?, accountPeerId: Int64, peerId: Int64, namespace: Int32, messageId: Int32) -> String? {
        let key = visualMessageKey(accountPeerId: accountPeerId, peerId: peerId, namespace: namespace, messageId: messageId)
        var values = defaults.dictionary(forKey: "ayu.visualMessageMedia") as? [String: [String: String]] ?? [:]
        let previous = values[key]?["fileName"]
        if let fileName, let mediaType {
            values[key] = ["fileName": fileName, "mediaType": mediaType]
        } else {
            values.removeValue(forKey: key)
        }
        defaults.set(values, forKey: "ayu.visualMessageMedia")
        return previous
    }

    public static func hasVisualMessageOverride(accountPeerId: Int64, peerId: Int64, namespace: Int32, messageId: Int32) -> Bool {
        return visualMessageText(accountPeerId: accountPeerId, peerId: peerId, namespace: namespace, messageId: messageId) != nil || visualMediaOverride(accountPeerId: accountPeerId, peerId: peerId, namespace: namespace, messageId: messageId) != nil
    }

    /// Do not tell the server that messages were read (no double check mark for the sender).
    public static var dontSendReadReceipts: Bool {
        get { return get(.dontSendReadReceipts) }
        set { set(.dontSendReadReceipts, newValue) }
    }

    /// Do not send "typing...", "recording voice..." and similar activities.
    public static var dontSendTyping: Bool {
        get { return get(.dontSendTyping) }
        set { set(.dontSendTyping, newValue) }
    }

    /// Never report "online" to the server: the account stays offline for everyone else.
    public static var dontSendOnline: Bool {
        get { return get(.dontSendOnline) }
        set { set(.dontSendOnline, newValue) }
    }

    /// Do not mark stories as viewed on the server.
    public static var dontReadStories: Bool {
        get { return get(.dontReadStories) }
        set { set(.dontReadStories, newValue) }
    }

    /// Keep messages locally when the other side deletes them on the server.
    public static var keepDeletedMessages: Bool {
        get { return get(.keepDeletedMessages) }
        set { set(.keepDeletedMessages, newValue) }
    }

    /// "Keep deleted messages" per kind of chat (all on by default; they only matter while the main switch is on).
    public static var keepInPrivateChats: Bool {
        get { return (defaults.object(forKey: "ayu.keepInPrivate") as? Bool) ?? true }
        set { defaults.set(newValue, forKey: "ayu.keepInPrivate") }
    }
    
    public static var keepInGroups: Bool {
        get { return (defaults.object(forKey: "ayu.keepInGroups") as? Bool) ?? true }
        set { defaults.set(newValue, forKey: "ayu.keepInGroups") }
    }
    
    public static var keepInChannels: Bool {
        get { return (defaults.object(forKey: "ayu.keepInChannels") as? Bool) ?? true }
        set { defaults.set(newValue, forKey: "ayu.keepInChannels") }
    }
    
    public static var keepInBots: Bool {
        get { return (defaults.object(forKey: "ayu.keepInBots") as? Bool) ?? true }
        set { defaults.set(newValue, forKey: "ayu.keepInBots") }
    }
    
    /// Chats where deleted messages are never kept, whatever the switches say. The ids as the profile shows them:
    /// a user's id, "-<id>" for a group, "-100<id>" for a channel or a supergroup. Comma or newline separated.
    public static var keepExcludedChats: String {
        get { return defaults.string(forKey: "ayu.keepExcludedChats") ?? "" }
        set { defaults.set(newValue, forKey: "ayu.keepExcludedChats") }
    }
    
    /// Also keep messages of secret chats (remote deletes and self-destruct timers).
    public static var keepSecretChatMessages: Bool {
        get { return get(.keepSecretChatMessages) }
        set { set(.keepSecretChatMessages, newValue) }
    }
    
    /// Do not tell the other side about screenshots taken in secret chats.
    public static var dontSendScreenshotNotifications: Bool {
        get { return get(.dontSendScreenshotNotifications) }
        set { set(.dontSendScreenshotNotifications, newValue) }
    }
    
    /// Do not request sponsored messages (ads in channels).
    public static var disableAds: Bool {
        get { return get(.disableAds) }
        set { set(.disableAds, newValue) }
    }
    
    /// Unlock Premium-gated interface features locally. The server still treats the account as non-Premium.
    public static var localPremium: Bool {
        get { return get(.localPremium) }
        set { set(.localPremium, newValue) }
    }
    
    /// Keep view-once / self-destructing photos, videos and round videos instead of turning them into "expired" stubs.
    public static var keepSelfDestructingMedia: Bool {
        get { return get(.keepSelfDestructingMedia) }
        set { set(.keepSelfDestructingMedia, newValue) }
    }
    
    /// Allow normal screenshots and screen recording where the app normally blanks the screen (secret chats, protected content).
    public static var allowScreenshots: Bool {
        get { return get(.allowScreenshots) }
        set { set(.allowScreenshots, newValue) }
    }
    
    /// AyuForward: ignore "restrict saving content" so messages in protected chats can be copied, saved and selected.
    public static var bypassCopyProtection: Bool {
        get { return get(.bypassCopyProtection) }
        set { set(.bypassCopyProtection, newValue) }
    }
    
    /// Hide my own phone number in my profile and in the settings header (shown as dots).
    public static var hidePhone: Bool {
        get { return get(.hidePhone) }
        set { set(.hidePhone, newValue) }
    }
    
    /// Voice-message transcription runs on the device (Apple speech recognition, on-device only). On by default.
    public static var localTranscription: Bool {
        get { return (defaults.object(forKey: Key.localTranscription.rawValue) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: Key.localTranscription.rawValue) }
    }
    
    /// Shown instead of the real number when "hide my number" is on. Any text the user typed; by default a random
    /// "+888 xxxx xxxx" number, generated once and kept.
    public static var maskedPhone: String {
        get {
            if let value = defaults.string(forKey: "ayu.maskedPhone"), !value.isEmpty {
                return value
            }
            let generated = String(format: "+888 %04d %04d", Int.random(in: 0 ... 9999), Int.random(in: 0 ... 9999))
            defaults.set(generated, forKey: "ayu.maskedPhone")
            return generated
        }
        set { defaults.set(newValue, forKey: "ayu.maskedPhone") }
    }
    
    /// Show "last active in chat with you" next to the status in the chat header.
    public static var showChatActivity: Bool {
        get { return get(.showChatActivity) }
        set { set(.showChatActivity, newValue) }
    }
    
    // MARK: Text settings
    
    public static var deletedMark: String {
        get { return defaults.string(forKey: "ayu.deletedMark") ?? "удалено" }
        set { defaults.set(newValue, forKey: "ayu.deletedMark") }
    }
    
    public static var editedMark: String? {
        get { return defaults.string(forKey: "ayu.editedMark") }
        set { defaults.set(newValue, forKey: "ayu.editedMark") }
    }
    
    /// Comma/newline separated list of numeric user ids whose messages are hidden locally.
    public static var filterUserIds: String {
        get { return defaults.string(forKey: "ayu.filterUserIds") ?? "" }
        set { defaults.set(newValue, forKey: "ayu.filterUserIds") }
    }
    
    /// Regular expression: messages matching it are hidden locally.
    public static var filterRegex: String {
        get { return defaults.string(forKey: "ayu.filterRegex") ?? "" }
        set { defaults.set(newValue, forKey: "ayu.filterRegex") }
    }
    
    /// Convenience for the settings screen: turns all ghost switches on or off at once.
    public static var isGhostModeFullyEnabled: Bool {
        return dontSendReadReceipts && dontSendTyping && dontSendOnline && dontReadStories
    }

    public static func setGhostMode(_ value: Bool) {
        dontSendReadReceipts = value
        dontSendTyping = value
        dontSendOnline = value
        dontReadStories = value
    }
}
