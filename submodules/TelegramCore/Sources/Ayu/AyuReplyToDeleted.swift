import Foundation
import Postbox

/// Telegram does not accept a reply to a message that was deleted on the server. When the original is kept
/// locally as "deleted", the reply is sent as a regular message that starts with a quote of the deleted one.
func ayuTransformReplyToDeletedMessage(transaction: Transaction, message: EnqueueMessage) -> EnqueueMessage {
    guard AyuConfig.keepDeletedMessages else {
        return message
    }
    guard case let .message(text, attributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets) = message else {
        return message
    }
    guard let reply = replyToMessageId, reply.quote == nil, let original = transaction.getMessage(reply.messageId), original.isAyuDeleted else {
        return message
    }
    
    let nick = original.author?.debugDisplayTitle ?? ""
    var body = original.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if body.isEmpty {
        body = "Удалённое сообщение"
    } else if body.count > 200 {
        body = String(body.prefix(200)) + "…"
    }
    
    let header = nick.isEmpty ? body : nick + "\n" + body
    let prefix = header + "\n"
    let shift = prefix.utf16.count
    
    var entities: [MessageTextEntity] = []
    var otherAttributes: [MessageAttribute] = []
    for attribute in attributes {
        if let entitiesAttribute = attribute as? TextEntitiesMessageAttribute {
            for entity in entitiesAttribute.entities {
                entities.append(MessageTextEntity(range: (entity.range.lowerBound + shift) ..< (entity.range.upperBound + shift), type: entity.type))
            }
        } else {
            otherAttributes.append(attribute)
        }
    }
    entities.append(MessageTextEntity(range: 0 ..< header.utf16.count, type: .BlockQuote(isCollapsed: false)))
    if !nick.isEmpty {
        entities.append(MessageTextEntity(range: 0 ..< nick.utf16.count, type: .Bold))
    }
    entities.sort(by: { $0.range.lowerBound < $1.range.lowerBound })
    otherAttributes.append(TextEntitiesMessageAttribute(entities: entities))
    
    return .message(text: prefix + text, attributes: otherAttributes, inlineStickers: inlineStickers, mediaReference: mediaReference, threadId: threadId, replyToMessageId: nil, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets)
}
