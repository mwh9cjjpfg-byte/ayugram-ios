import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import AccountContext
import ComponentFlow
import GiftAnimationComponent

private typealias Attribute = StarGift.UniqueGift.Attribute
private typealias Ledger = VisualNFTLedger<NFTArtwork>
private typealias Item = VisualNFTItem<NFTArtwork>

/// Visual assets and public catalog metadata only; no owner, invoice, address,
/// payment method, reference to an actual gift, or exportable transaction.
private struct NFTArtwork: Codable {
    let title: String
    let number: Int32?
    let total: Int32?
    let attributes: [Attribute]

    init(title: String, number: Int32? = nil, total: Int32? = nil, attributes: [Attribute]) {
        self.title = title
        self.number = number
        self.total = total
        self.attributes = attributes.filter { $0.attributeType != .originalInfo }
    }

    init(_ gift: StarGift.UniqueGift) {
        self.init(title: gift.title, number: gift.number, total: gift.availability.total, attributes: gift.attributes)
    }

    var displayName: String {
        if let number { return "\(title) #\(number)" }
        return title
    }

    var emojiStatus: PeerEmojiStatus? {
        guard case let .model(_, model, _, _)? = attributes.first(where: { $0.attributeType == .model }),
              case let .pattern(_, pattern, _)? = attributes.first(where: { $0.attributeType == .pattern }),
              case let .backdrop(_, _, inner, outer, patternColor, text, _)? = attributes.first(where: { $0.attributeType == .backdrop }) else { return nil }
        // Passed only to the profile header renderer, not to the peer model or engine.
        return PeerEmojiStatus(content: .starGift(id: 0, fileId: model.fileId.id, title: displayName, slug: "", patternFileId: pattern.fileId.id, innerColor: inner, outerColor: outer, patternColor: patternColor, textColor: text), expirationDate: nil)
    }
}

public enum AyuVisualNFT {
    public struct Preferences {
        public let enabled: Bool
        public let stars: Bool
        public let gram: Bool
    }

    public enum Setting {
        case enabled, stars, gram
    }

    public static let didChange = Notification.Name("AyuVisualNFT.didChange")
    private static let store: VisualNFTStore<NFTArtwork>? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first.map {
        VisualNFTStore(directory: $0.appendingPathComponent("AyuVisualNFT-v1", isDirectory: true))
    }

    fileprivate static func read(_ account: Int64) throws -> Ledger {
        guard let store else { throw CocoaError(.fileNoSuchFile) }
        return try store.read(account)
    }

    @discardableResult
    fileprivate static func edit<T>(_ account: Int64, _ edit: (inout Ledger) throws -> T) throws -> T {
        guard let store else { throw CocoaError(.fileNoSuchFile) }
        let result = try store.edit(account, edit)
        NotificationCenter.default.post(name: didChange, object: nil)
        return result
    }

    public static func preferences(_ context: AccountContext) -> Preferences {
        let state = try? read(context.account.peerId.toInt64())
        return Preferences(enabled: state?.enabled == true, stars: state?.currencies.contains(.stars) == true, gram: state?.currencies.contains(.gram) == true)
    }

    public static func set(_ setting: Setting, enabled: Bool, context: AccountContext) throws {
        try edit(context.account.peerId.toInt64()) { ledger in
            switch setting {
            case .enabled: ledger.enabled = enabled
            case .stars, .gram:
                let currency: VisualNFTCurrency = setting == .stars ? .stars : .gram
                if enabled { ledger.currencies.insert(currency) } else { ledger.currencies.remove(currency) }
            }
        }
    }

    public static func supports(_ peerId: EnginePeer.Id) -> Bool {
        peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudChannel
    }

    public static func count(_ context: AccountContext, peer: EnginePeer.Id) -> Int {
        (try? read(context.account.peerId.toInt64()).collection(of: peer.toInt64()).count) ?? 0
    }

    public static func wornStatus(_ context: AccountContext) -> PeerEmojiStatus? {
        let id = context.account.peerId.toInt64()
        return (try? read(id))?.wearing(by: id, premium: AyuConfig.localPremium)?.art.emojiStatus
    }

    public static func profile(context: AccountContext, peer: EnginePeer.Id, name: String) -> ViewController {
        VisualNFTScreen(context: context, mode: .profile(NFTPeer(id: peer, name: name)))
    }

    public static func gift(context: AccountContext, peer: EnginePeer.Id, name: String) -> ViewController {
        VisualNFTScreen(context: context, mode: .giftSources(NFTPeer(id: peer, name: name)))
    }

    public static func marketItem(context: AccountContext, gift: StarGift.UniqueGift, recipient: EnginePeer.Id?) -> ViewController {
        let peer = recipient.flatMap { supports($0) ? $0 : nil } ?? context.account.peerId
        let isSelf = peer == context.account.peerId
        return VisualNFTScreen(context: context, mode: .marketItem(gift, NFTPeer(id: peer, name: isSelf ? "Себе" : "Выбранному получателю"), isGift: !isSelf, canImport: true))
    }
}

private struct NFTPeer {
    let id: EnginePeer.Id
    let name: String
    var key: Int64 { id.toInt64() }
}

private func attributeName(_ attribute: Attribute) -> String {
    switch attribute {
    case let .model(name, _, _, _), let .pattern(name, _, _), let .backdrop(name, _, _, _, _, _, _): return name
    case .originalInfo: return ""
    }
}

private func attributeRarity(_ attribute: Attribute) -> String {
    let rarity: Attribute.Rarity
    switch attribute {
    case let .model(_, _, value, _), let .pattern(_, _, value), let .backdrop(_, _, _, _, _, _, value): rarity = value
    case .originalInfo: return ""
    }
    switch rarity {
    case let .permille(value): return "\(value / 10),\(value % 10)%"
    case .uncommon: return "необычный"
    case .rare: return "редкий"
    case .epic: return "эпический"
    case .legendary: return "легендарный"
    }
}

private func attributeTitle(_ type: Attribute.AttributeType) -> String {
    switch type {
    case .model: return "Модель"
    case .pattern: return "Узор"
    case .backdrop: return "Фон"
    case .originalInfo: return "История"
    }
}

private func marketPrices(_ gift: StarGift.UniqueGift) -> [VisualNFTPrice] {
    return (gift.resellAmounts ?? []).compactMap { value in
        // The fork's Market presents the .ton TL amount in GRAM. Use the same
        // numerical units for the unrelated device-only balance, no conversion.
        let currency: VisualNFTCurrency = value.currency == .stars ? .stars : .gram
        return VisualNFTPrice.marketQuote(currency: currency, value: value.amount.value, nanos: value.amount.nanos)
    }
}

private final class NFTDesign {
    let title: String
    let attributes: [Attribute]
    var selected: [Attribute]
    init(title: String, attributes: [Attribute]) {
        self.title = title
        self.attributes = attributes
        self.selected = [Attribute.AttributeType.model, .pattern, .backdrop].compactMap { type in attributes.first(where: { $0.attributeType == type }) }
    }
}

private final class ArtView: UIView {
    private let component = ComponentView<Empty>()
    private let context: AccountContext
    private let theme: PresentationTheme
    private let art: NFTArtwork

    init(context: AccountContext, theme: PresentationTheme, art: NFTArtwork) {
        self.context = context
        self.theme = theme
        self.art = art
        super.init(frame: .zero)
        clipsToBounds = true
        layer.cornerRadius = 16
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let size = component.update(
            transition: .immediate,
            component: AnyComponent(GiftCompositionComponent(context: context, theme: theme, subject: .preview(art.attributes), requestUpdate: { [weak self] _ in self?.setNeedsLayout() })),
            environment: {},
            containerSize: bounds.size
        )
        if let content = component.view {
            if content.superview !== self { addSubview(content) }
            content.frame = CGRect(origin: .zero, size: size)
        }
    }
}

private final class NFTButton: UIButton {
    var run: (() -> Void)?
    @objc func pressed() { run?() }
}

private final class VisualNFTScreen: ViewController {
    enum Mode {
        case profile(NFTPeer)
        case giftSources(NFTPeer)
        case collectionGift(NFTPeer)
        case catalog(NFTPeer, gift: Bool)
        case marketList(StarGift.Gift, NFTPeer, gift: Bool)
        case marketItem(StarGift.UniqueGift, NFTPeer, isGift: Bool, canImport: Bool)
        case localMarket(NFTPeer, gift: Bool)
        case item(UUID, NFTPeer, gift: Bool)
        case constructor
        case design(NFTDesign)
        case variants(NFTDesign, Attribute.AttributeType)
        case listingCurrency(Item)
    }

    private let context: AccountContext
    private let presentationData: PresentationData
    private let mode: Mode
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let networkRead = MetaDisposable()
    private var observer: NSObjectProtocol?
    private var giftCatalog: [StarGift.Gift]?
    private var resale: ResaleGiftsContext?
    private var resaleState: ResaleGiftsContext.State?
    private var notice: String?
    private var busy = false

    init(context: AccountContext, mode: Mode) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.mode = mode
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentationData))
        self.title = "Визуальные NFT"
        switch mode {
        case .catalog, .marketList: self.title = "Каталог Telegram Market"
        case .constructor, .design, .variants: self.title = "Визуальный конструктор"
        case .listingCurrency: self.title = "Валюта продажи"
        default: break
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        networkRead.dispose()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private var own: NFTPeer { NFTPeer(id: context.account.peerId, name: "Себе") }
    private var theme: PresentationTheme { presentationData.theme }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = theme.list.blocksBackgroundColor
        self.displayNodeDidLoad()
        scroll.contentInsetAdjustmentBehavior = .never
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        displayNode.view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
        observer = NotificationCenter.default.addObserver(forName: AyuVisualNFT.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.render()
        }
        render()
        startCatalogIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        render()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = navigationLayout(layout: layout).navigationFrame.maxY
        scroll.frame = CGRect(x: 0, y: top, width: layout.size.width, height: max(0, layout.size.height - top - layout.safeInsets.bottom))
    }

    private func open(_ mode: Mode) { push(VisualNFTScreen(context: context, mode: mode)) }

    private func label(_ text: String, heading: Bool = false) {
        let label = UILabel()
        label.text = text
        label.textColor = heading ? theme.list.itemPrimaryTextColor : theme.list.itemSecondaryTextColor
        label.font = UIFont.preferredFont(forTextStyle: heading ? .headline : .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        if heading { label.accessibilityTraits.insert(.header) }
        stack.addArrangedSubview(label)
    }

    private func button(_ text: String, _ action: @escaping (VisualNFTScreen) -> Void) {
        let button = NFTButton(type: .system)
        button.setTitle(text, for: .normal)
        button.setTitleColor(theme.list.itemAccentColor, for: .normal)
        button.titleLabel?.font = UIFont.preferredFont(forTextStyle: .body)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.textAlignment = .center
        button.contentEdgeInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        button.backgroundColor = theme.list.itemBlocksBackgroundColor
        button.layer.cornerRadius = 10
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
        button.run = { [weak self] in if let self { action(self) } }
        button.addTarget(button, action: #selector(NFTButton.pressed), for: .touchUpInside)
        stack.addArrangedSubview(button)
    }

    private func art(_ art: NFTArtwork) {
        label(art.displayName, heading: true)
        if art.attributes.contains(where: { $0.attributeType == .model }) {
            let view = ArtView(context: context, theme: theme, art: art)
            view.heightAnchor.constraint(equalToConstant: 220).isActive = true
            stack.addArrangedSubview(view)
        }
        for type in [Attribute.AttributeType.model, .backdrop, .pattern] {
            if let attribute = art.attributes.first(where: { $0.attributeType == type }) {
                label("\(attributeTitle(type)): \(attributeName(attribute)) · \(attributeRarity(attribute))")
            }
        }
        if let total = art.total, total > 0 { label("Размер серии: \(total)") }
    }

    private func list(_ items: [Item], target: NFTPeer, gift: Bool) {
        if items.isEmpty { label("Здесь пока нет визуальных NFT.") }
        for item in items {
            let listing = item.listing.map { " · На продаже: \($0.label)" } ?? ""
            let received = item.giftedBy != nil ? " · Подарок" : ""
            button(item.art.displayName + listing + received) { $0.open(.item(item.id, target, gift: gift)) }
        }
    }

    private func render() {
        for view in stack.arrangedSubviews { view.removeFromSuperview() }
        let ledger: Ledger
        do { ledger = try AyuVisualNFT.read(own.key) } catch {
            label("Не удалось прочитать локальные данные. Они не были перезаписаны.")
            return
        }
        guard ledger.enabled else { label("Визуальные NFT выключены в настройках AyuGram."); return }
        label("Локальная симуляция. Telegram не получит платёж, подарок или смену владельца.")
        if let notice { label(notice, heading: true) }
        if busy { label("Загрузка…"); return }
        switch mode {
        case let .profile(peer):
            label(peer.id == own.id ? "Моя локальная коллекция" : "Локальная коллекция: \(peer.name)", heading: true)
            let balances = VisualNFTCurrency.allCases.compactMap { currency in ledger.balance(peer.key, currency).map { "\(currency.format($0)) \(currency.label)" } }
            if !balances.isEmpty { label("Визуальный баланс: " + balances.joined(separator: " · ")) }
            if peer.id == own.id {
                button("Добавить по ссылке") { $0.enterLink() }
                button("Открыть Telegram Market") { $0.open(.catalog(peer, gift: false)) }
                button("Локальная витрина") { $0.open(.localMarket(peer, gift: false)) }
                button("Конструктор NFT") { $0.open(.constructor) }
            }
            button("Подарить визуальный NFT") { $0.open(.giftSources(peer)) }
            list(ledger.collection(of: peer.key), target: own, gift: false)
        case let .giftSources(peer):
            label("Получатель: \(peer.name)", heading: true)
            button("Из моей коллекции — бесплатно") { $0.open(.collectionGift(peer)) }
            button("Из Telegram Market") { $0.open(.catalog(peer, gift: true)) }
            button("Из локальной витрины") { $0.open(.localMarket(peer, gift: true)) }
        case let .collectionGift(peer):
            label("Выбрать подарок для: \(peer.name)", heading: true)
            list(ledger.collection(of: own.key), target: peer, gift: true)
        case let .localMarket(peer, gift):
            label("Локальная витрина", heading: true)
            list(ledger.offers().filter { $0.owner != own.key && $0.owner != peer.key }, target: peer, gift: gift)
        case let .item(id, target, gift):
            guard let item = ledger.item(id) else { label("Визуальный NFT недоступен."); return }
            art(item.art)
            if let listing = item.listing { label("На продаже: \(listing.label)") }
            if item.giftedBy != nil { label("Получен визуально в подарок") }
            if gift && item.owner == own.key {
                button("Подарить бесплатно: \(target.name)") { $0.confirmTransfer(item, to: target, gift: true) }
            } else if item.owner == own.key {
                if AyuConfig.localPremium {
                    let wearing = ledger.wearing(by: own.key, premium: true)?.id == id
                    button(wearing ? "Снять с имени" : "Носить возле имени") { screen in
                        screen.mutate { try $0.wear(wearing ? nil : id, by: screen.own.key, premium: AyuConfig.localPremium) }
                    }
                } else { label("Для ношения возле имени включите Локальный Premium.") }
                button("Передать бесплатно") { screen in screen.selectPeer("Кому передать") { $0.confirmTransfer(item, to: $1, gift: false) } }
                button(item.listing == nil ? "Продать визуально" : "Изменить цену") { $0.open(.listingCurrency(item)) }
                if let listing = item.listing {
                    button("Снять с продажи") { screen in screen.mutate { try $0.setListing(id, by: screen.own.key, price: nil) } }
                    button("Симулировать покупку другим участником") { screen in
                        screen.selectPeer("Визуальный покупатель") { $0.confirmLocalBuy(item, price: listing, buyer: $1, recipient: $1, gift: false) }
                    }
                }
            } else {
                if let listing = item.listing, item.owner != target.key {
                    button(gift ? "Подарить за \(listing.label)" : "Купить визуально за \(listing.label)") {
                        $0.confirmLocalBuy(item, price: listing, buyer: $0.own, recipient: target, gift: gift)
                    }
                }
                if !gift {
                    button(item.listing == nil ? "Симулировать выставление владельцем" : "Симулировать изменение цены владельцем") { $0.open(.listingCurrency(item)) }
                    if item.listing != nil {
                        button("Симулировать снятие с продажи владельцем") { screen in
                            screen.mutate { try $0.setListing(id, by: item.owner, price: nil) }
                        }
                    }
                }
            }
        case let .catalog(peer, gift):
            button("Найти по ссылке из Telegram Market") { $0.enterLink(peer: peer, gift: gift) }
            if let giftCatalog {
                if giftCatalog.isEmpty { label("В локальном каталоге нет серий. Можно воспользоваться ссылкой.") }
                for base in giftCatalog {
                    button(base.title ?? "Серия \(base.id)") { $0.open(.marketList(base, peer, gift: gift)) }
                }
            } else { label("Загрузка серий…") }
        case let .marketList(_, peer, gift):
            if let resaleState {
                for case let .unique(item) in resaleState.gifts {
                    let price = marketPrices(item).map(\.label).joined(separator: " / ")
                    let info = NFTArtwork(item).displayName + (price.isEmpty ? "" : " · \(price)")
                    button(info) { $0.open(.marketItem(item, peer, isGift: gift, canImport: false)) }
                }
                switch resaleState.dataState {
                case .loading: label("Загрузка предложений…")
                case let .ready(canLoadMore, _):
                    if resaleState.gifts.isEmpty { label("В этой серии нет доступных предложений.") }
                    if canLoadMore { button("Показать ещё") { $0.resale?.loadMore() } }
                }
            } else { label("Загрузка предложений…") }
        case let .marketItem(gift, peer, isGift, canImport):
            let artwork = NFTArtwork(gift)
            art(artwork)
            if canImport && !isGift && peer.id == own.id {
                button("Добавить копию без покупки") { screen in
                    screen.mutate("Копия добавлена в мою локальную коллекцию.") {
                        try $0.acquire(artwork, sourceKey: gift.slug, buyer: screen.own.key, recipient: screen.own.key)
                    }
                }
            }
            let prices = marketPrices(gift)
            if prices.isEmpty { label("У этого NFT нет цены в Stars или GRAM в каталоге.") }
            for price in prices {
                if ledger.currencies.contains(price.currency) {
                    button(isGift ? "Подарить за \(price.label)" : "Купить визуально за \(price.label)") {
                        $0.confirmMarketBuy(gift, price: price, recipient: peer, isGift: isGift)
                    }
                } else { label("\(price.label) — включите визуальные \(price.currency.label) в настройках.") }
            }
            if !isGift && peer.id == own.id {
                button("Выбрать получателя подарка") { screen in
                    screen.selectPeer("Получатель визуального подарка", includeSelf: true) { $0.open(.marketItem(gift, $1, isGift: true, canImport: false)) }
                }
            }
        case let .listingCurrency(item):
            guard let current = ledger.item(item.id), current.owner == item.owner else {
                label("Владелец визуального NFT изменился.")
                return
            }
            label(current.art.displayName, heading: true)
            label("Выберите валюту симуляции. Настоящее объявление в Market не создаётся.")
            let currencies = VisualNFTCurrency.allCases.filter { ledger.currencies.contains($0) }
            if currencies.isEmpty { label("Включите Визуальные Stars или Визуальные GRAM в настройках AyuGram.") }
            for currency in currencies {
                button(currency.label) { $0.enterPrice(for: current, currency: currency) }
            }
        case .constructor:
            label("Выберите серию для локального дизайна.", heading: true)
            if let giftCatalog {
                if giftCatalog.isEmpty { label("В локальном каталоге нет серий с вариантами.") }
                for base in giftCatalog {
                    button(base.title ?? "Серия \(base.id)") { $0.getDesign(base) }
                }
            } else { label("Загрузка серий…") }
        case let .design(design):
            let artwork = NFTArtwork(title: design.title, attributes: design.selected)
            art(artwork)
            for type in [Attribute.AttributeType.model, .backdrop, .pattern] {
                button("Выбрать: \(attributeTitle(type).lowercased())") { $0.open(.variants(design, type)) }
            }
            button("Добавить оформленный NFT в профиль") { screen in
                screen.confirm("Сохранить дизайн?", text: "Это локальная копия без настоящего номера и владения.") { screen in
                    screen.mutate {
                        let id = try $0.acquire(artwork, sourceKey: nil, buyer: screen.own.key, recipient: screen.own.key)
                        DispatchQueue.main.async { [weak screen] in
                            if let screen { screen.open(.item(id, screen.own, gift: false)) }
                        }
                    }
                }
            }
        case let .variants(design, type):
            label(attributeTitle(type), heading: true)
            for variant in design.attributes where variant.attributeType == type {
                button("\(attributeName(variant)) · \(attributeRarity(variant))") { screen in
                    design.selected.removeAll(where: { $0.attributeType == type })
                    design.selected.append(variant)
                    (screen.navigationController as? NavigationController)?.popViewController(animated: true)
                }
            }
        }
    }

    private func startCatalogIfNeeded() {
        guard AyuVisualNFT.preferences(context).enabled else { return }
        switch mode {
        case .catalog, .constructor:
            networkRead.set((context.engine.payments.cachedStarGifts() |> take(1) |> deliverOnMainQueue).start(next: { [weak self] value in
                guard let self else { return }
                let forConstructor: Bool
                if case .constructor = self.mode { forConstructor = true } else { forConstructor = false }
                self.giftCatalog = (value ?? []).compactMap { gift in
                    guard case let .generic(base) = gift else { return nil }
                    if forConstructor {
                        guard base.upgradeStars != nil || base.upgradeVariantsCount != nil else { return nil }
                    } else {
                        guard (base.availability?.resale ?? 0) > 0 else { return nil }
                    }
                    return base
                }
                self.render()
            }))
        case let .marketList(base, _, _):
            // This instance is for catalog reads only. No transaction method is called.
            let resale = ResaleGiftsContext(account: context.account, giftId: base.id, forCrafting: false)
            self.resale = resale
            networkRead.set((resale.state |> deliverOnMainQueue).start(next: { [weak self] state in
                self?.resaleState = state
                self?.render()
            }))
        default: break
        }
    }

    private func enterLink(peer: NFTPeer? = nil, gift: Bool = false) {
        guard AyuVisualNFT.preferences(context).enabled else { return }
        input("Ссылка на коллекционный подарок", detail: "Например: https://t.me/nft/Name-123", initial: "", keyboard: .URL) { screen, link in
            guard let slug = VisualNFTLink.slug(link) else {
                screen.alert("Нужна ссылка Telegram на вид t.me/nft/Имя-123.")
                return
            }
            screen.busy = true
            screen.render()
            screen.networkRead.set((screen.context.engine.payments.getUniqueStarGift(slug: slug) |> take(1) |> deliverOnMainQueue).start(next: { [weak screen] result in
                guard let screen else { return }
                screen.busy = false
                screen.render()
                if AyuVisualNFT.preferences(screen.context).enabled, screen.navigationController?.topViewController === screen {
                    screen.open(.marketItem(result, peer ?? screen.own, isGift: gift, canImport: !gift))
                }
            }, error: { [weak screen] _ in
                guard let screen else { return }
                screen.busy = false
                screen.notice = "Не удалось получить подарок по ссылке. Проверьте ссылку и подключение."
                screen.render()
            }))
        }
    }

    private func getDesign(_ base: StarGift.Gift) {
        guard AyuVisualNFT.preferences(context).enabled else { return }
        busy = true
        render()
        networkRead.set((context.engine.payments.getStarGiftUpgradeAttributes(giftId: base.id) |> take(1) |> deliverOnMainQueue).start(next: { [weak self] attributes in
            guard let self else { return }
            self.busy = false
            let design = NFTDesign(title: base.title ?? "Серия \(base.id)", attributes: attributes ?? [])
            if design.selected.count != 3 { self.notice = "Telegram не вернул все варианты модели, фона и узора." }
            self.render()
            if design.selected.count == 3, AyuVisualNFT.preferences(self.context).enabled, self.navigationController?.topViewController === self {
                self.open(.design(design))
            }
        }))
    }

    private func selectPeer(_ title: String, includeSelf: Bool = false, picked: @escaping (VisualNFTScreen, NFTPeer) -> Void) {
        guard AyuVisualNFT.preferences(context).enabled else { return }
        let filter: ChatListNodePeersFilter = includeSelf ? [.excludeSecretChats, .excludeGroups, .excludeBots, .includeSelf] : [.excludeSecretChats, .excludeGroups, .excludeBots, .excludeSavedMessages]
        let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: filter, title: title, selectForumThreads: false))
        controller.peerSelected = { [weak self, weak controller] peer, _ in
            guard let self, AyuVisualNFT.supports(peer.id) else { return }
            if !includeSelf && peer.id == self.own.id { return }
            let target = peer.id == self.own.id ? self.own : NFTPeer(id: peer.id, name: peer.compactDisplayTitle)
            guard let controller, let navigation = controller.navigationController as? NavigationController else { return }
            navigation.setViewControllers(navigation.viewControllers.filter { $0 !== controller }, animated: false)
            DispatchQueue.main.async { [weak self] in
                if let self, AyuVisualNFT.preferences(self.context).enabled { picked(self, target) }
            }
        }
        push(controller)
    }

    private func enterPrice(for item: Item, currency: VisualNFTCurrency) {
        let current = item.listing.flatMap { $0.currency == currency ? currency.format($0.units) : nil }
        let title = item.listing == nil ? "Выставить на визуальную продажу" : "Изменить визуальную цену"
        input(title, detail: "\(item.art.displayName) · цена в \(currency.label). Только на этом устройстве.", initial: current ?? "", keyboard: currency == .stars ? .numberPad : .decimalPad, buttonTitle: "Подтвердить") { screen, amount in
            guard let units = currency.parse(amount), units > 0 else {
                screen.notice = "Введите положительную цену."
                screen.render()
                return
            }
            let price = VisualNFTPrice(currency: currency, units: units)
            screen.mutate("Цена сохранена: \(price.label).") {
                try $0.setListing(item.id, by: item.owner, price: price)
            }
        }
    }

    private func confirmTransfer(_ item: Item, to: NFTPeer, gift: Bool) {
        confirm(gift ? "Подарить визуально?" : "Передать визуально?", text: "\(item.art.displayName) → \(to.name). Бесплатно, только на этом устройстве.") { screen in
            screen.mutate("Готово. Предмет в локальной коллекции: \(to.name).") {
                try $0.transfer(item.id, from: screen.own.key, to: to.key, gift: gift)
            }
        }
    }

    private func confirmMarketBuy(_ gift: StarGift.UniqueGift, price: VisualNFTPrice, recipient: NFTPeer, isGift: Bool) {
        guard let ledger = try? AyuVisualNFT.read(own.key), ledger.enabled else { return }
        guard let balance = ledger.balance(own.key, price.currency), balance >= price.units else { alert("Недостаточно визуальных \(price.currency.label)."); return }
        let artwork = NFTArtwork(gift)
        confirm(isGift ? "Подарить визуально?" : "Купить визуально?", text: "\(artwork.displayName) → \(recipient.name). Списание только из локального баланса: \(price.label).") { screen in
            screen.mutate("Готово. Предмет в локальной коллекции: \(recipient.name).") {
                try $0.acquire(artwork, sourceKey: gift.slug, buyer: screen.own.key, recipient: recipient.key, price: price, gift: isGift)
            }
        }
    }

    private func confirmLocalBuy(_ item: Item, price: VisualNFTPrice, buyer: NFTPeer, recipient: NFTPeer, gift: Bool) {
        guard let ledger = try? AyuVisualNFT.read(own.key), ledger.enabled else { return }
        guard let balance = ledger.balance(buyer.key, price.currency), balance >= price.units else { alert("Недостаточно визуальных \(price.currency.label) у покупателя или валюта выключена."); return }
        let text = "\(item.art.displayName) → \(recipient.name). \(price.label) перейдут от локального покупателя к локальному продавцу."
        confirm(gift ? "Подарить визуально?" : "Подтвердить локальную сделку?", text: text) { screen in
            screen.mutate("Визуальная сделка завершена. Реальные балансы и владение не менялись.") {
                try $0.buy(item.id, buyer: buyer.key, seller: item.owner, recipient: recipient.key, expected: price, gift: gift)
            }
        }
    }

    private func mutate(_ success: String? = nil, _ operation: (inout Ledger) throws -> Void) {
        do {
            try AyuVisualNFT.edit(own.key, operation)
            self.notice = success
            render()
        } catch {
            let text: String
            switch error as? VisualNFTError {
            case .disabled: text = "Визуальные NFT выключены."
            case .currencyDisabled: text = "Эта визуальная валюта отключена."
            case .premiumRequired: text = "Сначала включите Локальный Premium."
            case .insufficientFunds: text = "Недостаточно средств на визуальном балансе."
            case .alreadyImported: text = "Этот NFT уже есть в локальной коллекции на этом устройстве."
            case .changedListing, .notFound: text = "Визуальное объявление или владелец изменились. Откройте карточку заново."
            case .invalidPeer, .noSelfPurchase: text = "Выберите другого визуального участника."
            case .invalidPrice, .balanceOverflow: text = "Сумма вне допустимого диапазона."
            default: text = "Не удалось сохранить данные. Изменения не применены."
            }
            alert(text)
        }
    }

    private func alert(_ text: String) {
        let alert = UIAlertController(title: "Визуальные NFT", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }

    private func confirm(_ title: String, text: String, applied: @escaping (VisualNFTScreen) -> Void) {
        guard AyuVisualNFT.preferences(context).enabled else { return }
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Подтвердить", style: .default) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in if let self { applied(self) } }
        })
        self.present(alert, animated: true)
    }

    private func input(_ title: String, detail: String, initial: String, keyboard: UIKeyboardType, buttonTitle: String = "Далее", applied: @escaping (VisualNFTScreen, String) -> Void) {
        let alert = UIAlertController(title: title, message: detail, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = initial
            field.keyboardType = keyboard
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: buttonTitle, style: .default) { [weak self, weak alert] _ in
            guard let text = alert?.textFields?.first?.text else { return }
            DispatchQueue.main.async { [weak self] in if let self { applied(self, text) } }
        })
        self.present(alert, animated: true)
    }
}
