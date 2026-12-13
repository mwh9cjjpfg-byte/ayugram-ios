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

// MARK: - Generic picker list

private enum AyuNftPickerEntry: ItemListNodeEntry {
    case option(Int32, String, String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case let .option(index, _, _):
            return index
        }
    }

    static func ==(lhs: AyuNftPickerEntry, rhs: AyuNftPickerEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.option(a, b, c), .option(d, e, f)):
            return a == d && b == e && c == f
        }
    }

    static func <(lhs: AyuNftPickerEntry, rhs: AyuNftPickerEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let select = arguments as! (Int32) -> Void
        switch self {
        case let .option(index, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                select(index)
            })
        }
    }
}

private func ayuNftPickerController(context: AccountContext, title: String, options: [(String, String)], completion: @escaping (Int) -> Void) -> ViewController {
    var dismissImpl: (() -> Void)?
    let select: (Int32) -> Void = { index in
        completion(Int(index))
        dismissImpl?()
    }
    let signal = context.sharedContext.presentationData
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        var entries: [AyuNftPickerEntry] = []
        for i in 0 ..< options.count {
            entries.append(.option(Int32(i), options[i].0, options[i].1))
        }
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, select))
    }
    let controller = ItemListController(context: context, state: signal)
    dismissImpl = { [weak controller] in
        controller?.dismiss()
    }
    return controller
}

// MARK: - Constructor screen

private final class AyuNftConstructorData {
    var baseGifts: [StarGift.Gift] = []
    var base: StarGift.Gift?
    var models: [StarGift.UniqueGift.Attribute] = []
    var patterns: [StarGift.UniqueGift.Attribute] = []
    var backdrops: [StarGift.UniqueGift.Attribute] = []
    var model: StarGift.UniqueGift.Attribute?
    var pattern: StarGift.UniqueGift.Attribute?
    var backdrop: StarGift.UniqueGift.Attribute?
    var number: Int32 = Int32.random(in: 1 ... 9999)
}

private struct AyuNftConstructorSnapshot: Equatable {
    var baseName: String
    var modelName: String
    var patternName: String
    var backdropName: String
    var number: Int32
    var loading: Bool
}

private enum AyuNftConstructorRow {
    case base
    case model
    case pattern
    case backdrop
    case number
    case add
}

private enum AyuNftConstructorEntry: ItemListNodeEntry {
    case row(Int32, String, String, AyuNftConstructorRow)
    case footer(Int32, String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case let .row(id, _, _, _), let .footer(id, _):
            return id
        }
    }

    static func ==(lhs: AyuNftConstructorEntry, rhs: AyuNftConstructorEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.row(a, b, c, _), .row(d, e, f, _)):
            return a == d && b == e && c == f
        case let (.footer(a, b), .footer(c, d)):
            return a == c && b == d
        default:
            return false
        }
    }

    static func <(lhs: AyuNftConstructorEntry, rhs: AyuNftConstructorEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let perform = arguments as! (AyuNftConstructorRow) -> Void
        switch self {
        case let .row(_, title, label, row):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                perform(row)
            })
        case let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func ayuNftRarityText(_ rarity: StarGift.UniqueGift.Attribute.Rarity) -> String {
    switch rarity {
    case let .permille(value):
        let percent = Double(value) / 10.0
        return String(format: "%.1f%%", percent)
    case .rare:
        return "rare"
    case .epic:
        return "epic"
    case .legendary:
        return "legendary"
    case .uncommon:
        return "uncommon"
    }
}

private func ayuNftAttributeName(_ attribute: StarGift.UniqueGift.Attribute?) -> String {
    guard let attribute else {
        return "не выбрано"
    }
    switch attribute {
    case let .model(name, _, _, _):
        return name
    case let .pattern(name, _, _):
        return name
    case let .backdrop(name, _, _, _, _, _, _):
        return name
    case .originalInfo:
        return ""
    }
}

private func ayuNftAttributeRarity(_ attribute: StarGift.UniqueGift.Attribute) -> String {
    switch attribute {
    case let .model(_, _, rarity, _):
        return ayuNftRarityText(rarity)
    case let .pattern(_, _, rarity):
        return ayuNftRarityText(rarity)
    case let .backdrop(_, _, _, _, _, _, rarity):
        return ayuNftRarityText(rarity)
    case .originalInfo:
        return ""
    }
}

public func ayuNftConstructorController(context: AccountContext) -> ViewController {
    let data = AyuNftConstructorData()

    func makeSnapshot(loading: Bool) -> AyuNftConstructorSnapshot {
        return AyuNftConstructorSnapshot(
            baseName: data.base.flatMap { $0.title ?? "Gift \($0.id)" } ?? "не выбрано",
            modelName: ayuNftAttributeName(data.model),
            patternName: ayuNftAttributeName(data.pattern),
            backdropName: ayuNftAttributeName(data.backdrop),
            number: data.number,
            loading: loading
        )
    }

    let statePromise = ValuePromise(makeSnapshot(loading: true), ignoreRepeated: true)
    var pushControllerImpl: ((ViewController) -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?
    let disposable = MetaDisposable()

    disposable.set((context.engine.payments.cachedStarGifts()
    |> take(1)
    |> deliverOnMainQueue).start(next: { gifts in
        var result: [StarGift.Gift] = []
        for gift in gifts ?? [] {
            if case let .generic(generic) = gift, generic.upgradeStars != nil || generic.upgradeVariantsCount != nil {
                result.append(generic)
            }
        }
        data.baseGifts = result
        statePromise.set(makeSnapshot(loading: false))
    }))

    let alert: (String) -> Void = { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
    }

    let perform: (AyuNftConstructorRow) -> Void = { row in
        switch row {
        case .base:
            if data.baseGifts.isEmpty {
                alert("Список подарков ещё не загрузился. Подожди секунду или открой магазин подарков и вернись.")
                return
            }
            let options = data.baseGifts.map { ($0.title ?? "Gift \($0.id)", "") }
            pushControllerImpl?(ayuNftPickerController(context: context, title: "Подарок", options: options, completion: { index in
                let gift = data.baseGifts[index]
                data.base = gift
                data.model = nil
                data.pattern = nil
                data.backdrop = nil
                data.models = []
                data.patterns = []
                data.backdrops = []
                statePromise.set(makeSnapshot(loading: true))
                disposable.set((context.engine.payments.getStarGiftUpgradeAttributes(giftId: gift.id)
                |> deliverOnMainQueue).start(next: { attributes in
                    for attribute in attributes ?? [] {
                        switch attribute {
                        case .model:
                            data.models.append(attribute)
                        case .pattern:
                            data.patterns.append(attribute)
                        case .backdrop:
                            data.backdrops.append(attribute)
                        case .originalInfo:
                            break
                        }
                    }
                    data.model = data.models.first
                    data.pattern = data.patterns.first
                    data.backdrop = data.backdrops.first
                    statePromise.set(makeSnapshot(loading: false))
                }))
            }))
        case .model, .pattern, .backdrop:
            guard data.base != nil else {
                alert("Сначала выбери подарок.")
                return
            }
            let list: [StarGift.UniqueGift.Attribute]
            let title: String
            switch row {
            case .model:
                list = data.models
                title = "Модель"
            case .pattern:
                list = data.patterns
                title = "Узор (эмодзи на фоне)"
            default:
                list = data.backdrops
                title = "Фон"
            }
            if list.isEmpty {
                alert("Варианты ещё загружаются или недоступны для этого подарка.")
                return
            }
            let options = list.map { (ayuNftAttributeName($0), ayuNftAttributeRarity($0)) }
            pushControllerImpl?(ayuNftPickerController(context: context, title: title, options: options, completion: { index in
                switch row {
                case .model:
                    data.model = list[index]
                case .pattern:
                    data.pattern = list[index]
                default:
                    data.backdrop = list[index]
                }
                statePromise.set(makeSnapshot(loading: false))
            }))
        case .number:
            presentControllerImpl?(promptController(context: context, text: "Номер (1–999999)", value: "\(data.number)", apply: { result in
                guard let result = result, let value = Int32(result.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0, value <= 999999 else {
                    return
                }
                data.number = value
                statePromise.set(makeSnapshot(loading: false))
            }))
        case .add:
            guard let base = data.base, let model = data.model, let pattern = data.pattern, let backdrop = data.backdrop else {
                alert("Выбери подарок, модель, узор и фон.")
                return
            }
            let title = base.title ?? "Gift"
            let total = max(base.availability?.total ?? 10000, data.number)
            let slugTitle = String(title.filter { $0.isLetter || $0.isNumber })
            let gift = StarGift.UniqueGift(
                id: -Int64.random(in: 1 ... Int64.max / 2),
                giftId: base.id,
                title: title,
                number: data.number,
                slug: "visual\(slugTitle)-\(data.number)-\(Int.random(in: 1000 ... 9999))",
                owner: .peerId(context.account.peerId),
                attributes: [model, pattern, backdrop],
                availability: StarGift.UniqueGift.Availability(issued: total, total: total),
                giftAddress: nil,
                resellAmounts: nil,
                resellForTonOnly: false,
                releasedBy: nil,
                valueAmount: nil,
                valueCurrency: nil,
                valueUsdAmount: nil,
                flags: [],
                themePeerId: nil,
                peerColor: nil,
                hostPeerId: nil,
                minOfferStars: nil,
                craftChancePermille: nil
            )
            AyuConfig.addVisualNft(gift)
            AyuConfig.visualNft = true
            alert("Визуальный NFT добавлен. Заново открой свой профиль: он появится в подарках с пометкой «визуал».")
        }
    }

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        statePromise.get()
    )
    |> map { presentationData, snapshot -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Конструктор NFT"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        var entries: [AyuNftConstructorEntry] = []
        entries.append(.row(1, "Подарок", snapshot.loading ? "загрузка…" : snapshot.baseName, .base))
        entries.append(.row(2, "Модель", snapshot.modelName, .model))
        entries.append(.row(3, "Узор (эмодзи на фоне)", snapshot.patternName, .pattern))
        entries.append(.row(4, "Фон", snapshot.backdropName, .backdrop))
        entries.append(.row(5, "Номер", "#\(snapshot.number)", .number))
        entries.append(.row(6, "Добавить в мой профиль", "", .add))
        entries.append(.footer(7, "Собери NFT из настоящих моделей, узоров и фонов Telegram. Он появится только в твоём профиле на этом устройстве и всегда помечен «визуал»."))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, perform))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
