import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import PromptUI
import AlertUI

private enum AyuSettingsToggle {
    case readReceipts
    case typing
    case online
    case stories
    case keepDeleted
    case keepSecret
    case screenshotNotices
    case ads
    case localPremium
    case keepMedia
    case allowShots
    case bypassCopyProtection
    case chatActivity
    case hidePhone
    case visualNft
    case keepPrivate
    case keepGroups
    case keepChannels
    case keepBots
}

private enum AyuSettingsInput {
    case deletedMark
    case editedMark
    case filterUserIds
    case filterRegex
    case maskedPhone
    case keepExcluded
}

private enum AyuSettingsAction {
    case ticTacToe
    case addNft
    case clearNfts
    case nftConstructor
}

private struct AyuSettingsSnapshot: Equatable {
    var values: [Bool]
    var deletedMark: String
    var editedMark: String
    var filterUserIds: String
    var filterRegex: String
    var maskedPhone: String
    var keepExcluded: String
    var nftCount: Int
    
    static func current() -> AyuSettingsSnapshot {
        return AyuSettingsSnapshot(
            values: [
                AyuConfig.dontSendReadReceipts,
                AyuConfig.dontSendTyping,
                AyuConfig.dontSendOnline,
                AyuConfig.dontReadStories,
                AyuConfig.keepDeletedMessages,
                AyuConfig.keepSecretChatMessages,
                AyuConfig.dontSendScreenshotNotifications,
                AyuConfig.disableAds,
                AyuConfig.localPremium,
                AyuConfig.keepSelfDestructingMedia,
                AyuConfig.allowScreenshots,
                AyuConfig.bypassCopyProtection,
                AyuConfig.showChatActivity,
                AyuConfig.hidePhone,
                AyuConfig.visualNft,
                AyuConfig.keepInPrivateChats,
                AyuConfig.keepInGroups,
                AyuConfig.keepInChannels,
                AyuConfig.keepInBots
            ],
            deletedMark: AyuConfig.deletedMark,
            editedMark: AyuConfig.editedMark ?? "",
            filterUserIds: AyuConfig.filterUserIds,
            filterRegex: AyuConfig.filterRegex,
            maskedPhone: AyuConfig.maskedPhone,
            keepExcluded: AyuConfig.keepExcludedChats,
            nftCount: AyuConfig.visualNftGifts.count
        )
    }
}

private final class AyuSettingsArguments {
    let toggle: (AyuSettingsToggle, Bool) -> Void
    let setGhostMode: (Bool) -> Void
    let edit: (AyuSettingsInput) -> Void
    let perform: (AyuSettingsAction) -> Void
    
    init(toggle: @escaping (AyuSettingsToggle, Bool) -> Void, setGhostMode: @escaping (Bool) -> Void, edit: @escaping (AyuSettingsInput) -> Void, perform: @escaping (AyuSettingsAction) -> Void) {
        self.toggle = toggle
        self.setGhostMode = setGhostMode
        self.edit = edit
        self.perform = perform
    }
}

private enum AyuSettingsEntry: ItemListNodeEntry {
    case header(Int32, Int32, String)
    case ghostAll(Int32, Int32, Bool)
    case toggle(Int32, Int32, String, AyuSettingsToggle, Bool)
    case input(Int32, Int32, String, String, AyuSettingsInput)
    case action(Int32, Int32, String, AyuSettingsAction)
    case footer(Int32, Int32, String)
    
    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .ghostAll(_, section, _), let .toggle(_, section, _, _, _), let .input(_, section, _, _, _), let .action(_, section, _, _), let .footer(_, section, _):
            return section
        }
    }
    
    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .ghostAll(id, _, _), let .toggle(id, _, _, _, _), let .input(id, _, _, _, _), let .action(id, _, _, _), let .footer(id, _, _):
            return id
        }
    }
    
    static func ==(lhs: AyuSettingsEntry, rhs: AyuSettingsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(a, b, c), .header(d, e, f)):
            return a == d && b == e && c == f
        case let (.ghostAll(a, b, c), .ghostAll(d, e, f)):
            return a == d && b == e && c == f
        case let (.toggle(a, b, c, _, e), .toggle(f, g, h, _, j)):
            return a == f && b == g && c == h && e == j
        case let (.input(a, b, c, d, _), .input(e, f, g, h, _)):
            return a == e && b == f && c == g && d == h
        case let (.action(a, b, c, _), .action(d, e, f, _)):
            return a == d && b == e && c == f
        case let (.footer(a, b, c), .footer(d, e, f)):
            return a == d && b == e && c == f
        default:
            return false
        }
    }
    
    static func <(lhs: AyuSettingsEntry, rhs: AyuSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }
    
    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuSettingsArguments
        switch self {
        case let .header(_, section, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .ghostAll(_, section, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: "Режим призрака", value: value, sectionId: section, style: .blocks, updated: { value in
                arguments.setGhostMode(value)
            })
        case let .toggle(_, section, title, toggle, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: section, style: .blocks, updated: { value in
                arguments.toggle(toggle, value)
            })
        case let .input(_, section, title, label, input):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, action: {
                arguments.edit(input)
            })
        case let .action(_, section, title, action):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .footer(_, section, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        }
    }
}

private func ayuSettingsEntries(snapshot: AyuSettingsSnapshot) -> [AyuSettingsEntry] {
    let v = snapshot.values
    var entries: [AyuSettingsEntry] = []
    
    let allGhost = v[0] && v[1] && v[2] && v[3]
    entries.append(.header(0, 0, "РЕЖИМ ПРИЗРАКА"))
    entries.append(.ghostAll(1, 0, allGhost))
    entries.append(.toggle(2, 0, "Скрыть прочтение", .readReceipts, v[0]))
    entries.append(.toggle(3, 0, "Скрыть набор текста", .typing, v[1]))
    entries.append(.toggle(4, 0, "Скрыть онлайн", .online, v[2]))
    entries.append(.toggle(5, 0, "Скрыть просмотр историй", .stories, v[3]))
    entries.append(.footer(6, 0, "Чаты остаются прочитанными только на этом устройстве. Отправитель не увидит, что ты прочитал сообщение или посмотрел историю."))
    
    entries.append(.header(10, 1, "СООБЩЕНИЯ"))
    entries.append(.toggle(11, 1, "Сохранять удалённые", .keepDeleted, v[4]))
    entries.append(.input(12, 1, "Пометка «удалено»", snapshot.deletedMark.isEmpty ? "нет" : snapshot.deletedMark, .deletedMark))
    entries.append(.input(13, 1, "Пометка «изменено»", snapshot.editedMark.isEmpty ? "стандартная" : snapshot.editedMark, .editedMark))
    entries.append(.toggle(14, 1, "В личных чатах", .keepPrivate, v[15]))
    entries.append(.toggle(15, 1, "В группах", .keepGroups, v[16]))
    entries.append(.toggle(16, 1, "В каналах", .keepChannels, v[17]))
    entries.append(.toggle(17, 1, "В ботах", .keepBots, v[18]))
    entries.append(.input(18, 1, "Не сохранять в чатах (ID)", snapshot.keepExcluded.isEmpty ? "нет" : snapshot.keepExcluded, .keepExcluded))
    entries.append(.footer(19, 1, "Четыре переключателя выше работают, пока включён главный. Исключения: ID чатов через запятую, как их показывает профиль (пользователь: 123, группа: -123, канал и супергруппа: -100123). В них удалённое удаляется как обычно. Удалённые сообщения остаются в чате на этом устройстве (личные чаты, группы и каналы), и когда их удалил собеседник, и когда ты сам (у себя или у всех). Чтобы убрать такое сообщение совсем, удали его ещё раз. У изменённых сообщений в меню появляется «История правок»."))
    
    entries.append(.header(20, 2, "СЕКРЕТНЫЕ ЧАТЫ"))
    entries.append(.toggle(21, 2, "Секретные чаты: сохранять", .keepSecret, v[5]))
    entries.append(.toggle(22, 2, "Скрыть уведомл. о скрине", .screenshotNotices, v[6]))
    entries.append(.footer(23, 2, "Сохранение игнорирует удаление и таймеры самоуничтожения в секретных чатах. Нужен включённый пункт «Сохранять удалённые сообщения»."))
    
    entries.append(.header(30, 3, "СГОРАЮЩИЕ МЕДИА И СКРИНШОТЫ"))
    entries.append(.toggle(31, 3, "Сохранять сгорающие", .keepMedia, v[9]))
    entries.append(.toggle(32, 3, "Разрешить скриншоты везде", .allowShots, v[10]))
    entries.append(.toggle(33, 3, "Пересылка из защищённых", .bypassCopyProtection, v[11]))
    entries.append(.footer(34, 3, "Фото, видео и кружки «на один просмотр» остаются после открытия. Открой медиа один раз, чтобы оно скачалось. Последний пункт снимает запрет пересылки, поставленный владельцем канала или группы. Применяй на свою ответственность. После изменения перезапусти приложение."))
    
    entries.append(.header(40, 4, "ПРОЧЕЕ"))
    entries.append(.toggle(41, 4, "Отключить рекламу", .ads, v[7]))
    entries.append(.toggle(42, 4, "Активность в чате", .chatActivity, v[12]))
    entries.append(.toggle(44, 4, "Скрывать мой номер", .hidePhone, v[13]))
    entries.append(.input(45, 4, "Номер вместо настоящего", snapshot.maskedPhone, .maskedPhone))
    entries.append(.footer(46, 4, "Активность в чате: рядом со статусом собеседника показывается, когда он последний раз написал, начал печатать или прочитал твоё сообщение именно в вашем чате. Показывает только то, что человек сам сделал в вашем чате. Номер вместо настоящего: «Скрывать мой номер» показывает этот номер в профиле и настройках только у тебя; пустое значение возвращает случайный +888."))
    
    entries.append(.header(50, 5, "ЛОКАЛЬНЫЙ PREMIUM"))
    entries.append(.toggle(51, 5, "Локальный Premium", .localPremium, v[8]))
    entries.append(.footer(52, 5, "Включает Premium-интерфейс только на этом устройстве: эмодзи, реакции, стикеры, эмодзи-статус и цвета профиля. Статус и цвета ставятся обычным способом (Настройки → Изменить профиль), но их видишь только ты. Отправленные Premium-эмодзи и реакции у других выглядят обычными. Чтобы вернуть кнопку покупки Premium, выключи этот пункт и перезапусти приложение."))
    
    entries.append(.header(60, 6, "ФИЛЬТРЫ"))
    entries.append(.input(61, 6, "Скрыть от (ID)", snapshot.filterUserIds.isEmpty ? "нет" : snapshot.filterUserIds, .filterUserIds))
    entries.append(.input(62, 6, "Скрыть по regex", snapshot.filterRegex.isEmpty ? "нет" : snapshot.filterRegex, .filterRegex))
    entries.append(.footer(63, 6, "Сообщения скрываются только у тебя на устройстве. ID пользователей через запятую. В поле regex можно писать слово как есть или regex; несколько фильтров через ;; (или через |), например: реклама;;скидка. Регистр не важен. После смены заново открой чат."))
    
    entries.append(.header(80, 8, "ВИЗУАЛЬНЫЕ NFT"))
    entries.append(.toggle(81, 8, "Визуальные NFT в моём профиле", .visualNft, v[14]))
    entries.append(.action(82, 8, "Добавить NFT по ссылке", .addNft))
    entries.append(.action(85, 8, "Конструктор NFT", .nftConstructor))
    entries.append(.action(83, 8, "Убрать все визуальные NFT (\(snapshot.nftCount))", .clearNfts))
    entries.append(.footer(84, 8, "NFT из Telegram показываются только в твоём профиле и только на этом устройстве. Их не видят другие, ты ими не владеешь и не можешь их передать. На каждом стоит пометка «визуал», её нельзя убрать. Вставь ссылку вида t.me/nft/Название-123. После добавления заново открой профиль."))
    
    entries.append(.header(70, 7, "ИГРЫ"))
    entries.append(.action(71, 7, "Крестики-нолики", .ticTacToe))
    
    return entries
}

public func ayuSettingsController(context: AccountContext) -> ViewController {
    let statePromise = ValuePromise(AyuSettingsSnapshot.current(), ignoreRepeated: true)
    var presentControllerImpl: ((ViewController) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?
    let nftDisposable = MetaDisposable()
    
    let arguments = AyuSettingsArguments(
        toggle: { toggle, value in
            switch toggle {
            case .readReceipts:
                AyuConfig.dontSendReadReceipts = value
            case .typing:
                AyuConfig.dontSendTyping = value
            case .online:
                AyuConfig.dontSendOnline = value
            case .stories:
                AyuConfig.dontReadStories = value
            case .keepDeleted:
                AyuConfig.keepDeletedMessages = value
            case .keepSecret:
                AyuConfig.keepSecretChatMessages = value
            case .screenshotNotices:
                AyuConfig.dontSendScreenshotNotifications = value
            case .ads:
                AyuConfig.disableAds = value
            case .localPremium:
                AyuConfig.localPremium = value
            case .keepMedia:
                AyuConfig.keepSelfDestructingMedia = value
            case .allowShots:
                AyuConfig.allowScreenshots = value
            case .bypassCopyProtection:
                AyuConfig.bypassCopyProtection = value
            case .chatActivity:
                AyuConfig.showChatActivity = value
            case .hidePhone:
                AyuConfig.hidePhone = value
            case .visualNft:
                AyuConfig.visualNft = value
            case .keepPrivate:
                AyuConfig.keepInPrivateChats = value
            case .keepGroups:
                AyuConfig.keepInGroups = value
            case .keepChannels:
                AyuConfig.keepInChannels = value
            case .keepBots:
                AyuConfig.keepInBots = value
            }
            statePromise.set(AyuSettingsSnapshot.current())
        },
        setGhostMode: { value in
            AyuConfig.setGhostMode(value)
            statePromise.set(AyuSettingsSnapshot.current())
        },
        edit: { input in
            let title: String
            let value: String
            switch input {
            case .deletedMark:
                title = "Пометка «удалено»"
                value = AyuConfig.deletedMark
            case .editedMark:
                title = "Пометка «изменено» (пусто = стандартная)"
                value = AyuConfig.editedMark ?? ""
            case .filterUserIds:
                title = "ID пользователей через запятую"
                value = AyuConfig.filterUserIds
            case .filterRegex:
                title = "Слово или regex; несколько — через ;; (после смены откройте чат заново)"
                value = AyuConfig.filterRegex
            case .maskedPhone:
                title = "Номер, который показывается вместо настоящего"
                value = AyuConfig.maskedPhone
            case .keepExcluded:
                title = "ID чатов через запятую, где не сохранять удалённое"
                value = AyuConfig.keepExcludedChats
            }
            presentControllerImpl?(promptController(context: context, text: title, value: value, apply: { result in
                guard let result = result else {
                    return
                }
                let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
                switch input {
                case .deletedMark:
                    AyuConfig.deletedMark = trimmed
                case .editedMark:
                    AyuConfig.editedMark = trimmed.isEmpty ? nil : trimmed
                case .filterUserIds:
                    AyuConfig.filterUserIds = trimmed
                case .filterRegex:
                    AyuConfig.filterRegex = trimmed
                case .maskedPhone:
                    // Empty input brings the generated "+888 xxxx xxxx" number back.
                    AyuConfig.maskedPhone = trimmed
                case .keepExcluded:
                    AyuConfig.keepExcludedChats = trimmed
                }
                statePromise.set(AyuSettingsSnapshot.current())
            }))
        },
        perform: { action in
            switch action {
            case .ticTacToe:
                pushControllerImpl?(AyuTicTacToeController(context: context))
            case .nftConstructor:
                pushControllerImpl?(ayuNftConstructorController(context: context))
            case .clearNfts:
                AyuConfig.visualNftGifts = []
                statePromise.set(AyuSettingsSnapshot.current())
            case .addNft:
                presentControllerImpl?(promptController(context: context, text: "Ссылка на NFT (t.me/nft/Название-123)", value: "", apply: { result in
                    guard let result = result else {
                        return
                    }
                    var slug = result.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let range = slug.range(of: "/nft/") {
                        slug = String(slug[range.upperBound...])
                    }
                    if let end = slug.firstIndex(where: { $0 == "?" || $0 == "#" || $0 == "/" }) {
                        slug = String(slug[..<end])
                    }
                    if slug.isEmpty {
                        return
                    }
                    nftDisposable.set((context.engine.payments.getUniqueStarGift(slug: slug)
                    |> deliverOnMainQueue).start(next: { gift in
                        AyuConfig.addVisualNft(gift)
                        statePromise.set(AyuSettingsSnapshot.current())
                        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                        presentControllerImpl?(textAlertController(context: context, title: nil, text: "NFT добавлен как визуальный. Включи переключатель выше и заново открой свой профиль.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
                    }, error: { _ in
                        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                        presentControllerImpl?(textAlertController(context: context, title: nil, text: "Не удалось найти такой NFT. Проверь ссылку.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
                    }))
                }))
            }
        }
    )
    
    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        statePromise.get()
    )
    |> map { presentationData, snapshot -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("AyuGram"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: ayuSettingsEntries(snapshot: snapshot), style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }
    
    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    return controller
}
