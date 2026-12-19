import Foundation
import Postbox
import SwiftSignalKit

/// Marks a message that was deleted on the server but kept locally ("keep deleted messages").
public final class AyuDeletedMessageAttribute: MessageAttribute {
    public let deletionTimestamp: Int32

    public init(deletionTimestamp: Int32) {
        self.deletionTimestamp = deletionTimestamp
    }

    required public init(decoder: PostboxDecoder) {
        self.deletionTimestamp = decoder.decodeInt32ForKey("ts", orElse: 0)
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.deletionTimestamp, forKey: "ts")
    }
}

extension Message {
    public var isAyuDeleted: Bool {
        return self.attributes.contains(where: { $0 is AyuDeletedMessageAttribute })
    }
}

private final class AyuExcludedCache {
    var source: String = ""
    var ids: Set<String> = []
}

private let ayuExcludedCache = Atomic(value: AyuExcludedCache())

/// The id of a chat as the profile shows it: a user's id, "-<id>" for a group, "-100<id>" for a channel.
func ayuDisplayId(_ peerId: PeerId) -> String {
    let raw = peerId.id._internalGetInt64Value()
    switch peerId.namespace {
    case Namespaces.Peer.CloudChannel:
        return "-100\(raw)"
    case Namespaces.Peer.CloudGroup:
        return "-\(raw)"
    default:
        return "\(raw)"
    }
}

/// Whether a message deleted in this chat is kept here: the main switch, the switch of the chat's kind and the
/// list of excluded chats. Secret chats are left to their own switch, which the callers check.
func ayuShouldKeepDeleted(transaction: Transaction, peerId: PeerId) -> Bool {
    if !AyuConfig.keepDeletedMessages {
        return false
    }
    let source = AyuConfig.keepExcludedChats
    if !source.isEmpty {
        let excluded = ayuExcludedCache.with { cache -> Set<String> in
            if cache.source != source {
                cache.source = source
                cache.ids = Set(source.components(separatedBy: CharacterSet(charactersIn: ", \n\t;")).filter { !$0.isEmpty })
            }
            return cache.ids
        }
        if excluded.contains(ayuDisplayId(peerId)) {
            return false
        }
    }
    switch peerId.namespace {
    case Namespaces.Peer.CloudGroup:
        return AyuConfig.keepInGroups
    case Namespaces.Peer.CloudChannel:
        if let channel = transaction.getPeer(peerId) as? TelegramChannel, case .broadcast = channel.info {
            return AyuConfig.keepInChannels
        }
        return AyuConfig.keepInGroups
    case Namespaces.Peer.CloudUser:
        if let user = transaction.getPeer(peerId) as? TelegramUser, user.botInfo != nil {
            return AyuConfig.keepInBots
        }
        return AyuConfig.keepInPrivateChats
    default:
        return true
    }
}

/// Instead of removing the messages, tags them with `AyuDeletedMessageAttribute`.
/// The caller decides whether secret chats are included.
func ayuKeepMessagesInsteadOfDeleting(transaction: Transaction, ids: [MessageId]) {
    let timestamp = Int32(Date().timeIntervalSince1970)
    for id in ids {
        transaction.updateMessage(id, update: { currentMessage in
            if currentMessage.attributes.contains(where: { $0 is AyuDeletedMessageAttribute }) {
                return .skip
            }
            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
            var attributes = currentMessage.attributes
            attributes.append(AyuDeletedMessageAttribute(deletionTimestamp: timestamp))
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
        })
    }
}

/// "Clear history" and "delete chat" with "keep deleted messages" on: tags the stored regular messages of a chat
/// (optionally only those inside a time range) as deleted instead of clearing them. Returns the namespaces the usual
/// clearing still has to handle. Secret chats and topics are left entirely to the usual clearing.
func ayuKeepHistoryInsteadOfClearing(transaction: Transaction, peerId: PeerId, threadId: Int64?, minTimestamp: Int32?, maxTimestamp: Int32?, namespaces: MessageIdNamespaces) -> MessageIdNamespaces {
    guard ayuShouldKeepDeleted(transaction: transaction, peerId: peerId), threadId == nil, peerId.namespace != Namespaces.Peer.SecretChat, namespaces.contains(Namespaces.Message.Cloud) else {
        return namespaces
    }
    var ids: [MessageId] = []
    transaction.withAllMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, { message in
        if let minTimestamp = minTimestamp, message.timestamp < minTimestamp {
            return true
        }
        if let maxTimestamp = maxTimestamp, message.timestamp > maxTimestamp {
            return true
        }
        if !message.isAyuDeleted {
            ids.append(message.id)
        }
        return true
    })
    ayuKeepMessagesInsteadOfDeleting(transaction: transaction, ids: ids)
    switch namespaces {
    case .all:
        return .not([Namespaces.Message.Cloud])
    case let .just(set):
        return .just(set.subtracting([Namespaces.Message.Cloud]))
    case let .not(set):
        return .not(set.union([Namespaces.Message.Cloud]))
    }
}
