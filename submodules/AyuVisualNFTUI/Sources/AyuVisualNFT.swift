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
import PresentationDataUtils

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
    var regularFile: TelegramMediaFile? = nil
    /// The catalog entry itself, so the gift can be shown in a profile the way Telegram shows it.
    var fullGift: StarGift? = nil

    init(title: String, number: Int32? = nil, total: Int32? = nil, attributes: [Attribute]) {
        self.title = title
        self.number = number
        self.total = total
        self.attributes = attributes.filter { $0.attributeType != .originalInfo }
    }

    init(_ gift: StarGift.UniqueGift) {
        self.init(title: gift.title, number: gift.number, total: gift.availability.total, attributes: gift.attributes)
        self.fullGift = .unique(gift)
    }

    init(_ gift: StarGift.Gift) {
        self.init(title: gift.title ?? "Подарок Telegram", attributes: [])
        self.regularFile = gift.file
        self.fullGift = .generic(gift)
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

    private static var activeAccounts = Set<Int64>()
    private static let saleTimer: Foundation.Timer = {
        let timer = Foundation.Timer(timeInterval: 1, repeats: true) { _ in
            let now = Date()
            for id in activeAccounts {
                guard let store, let snapshot = try? store.read(id), snapshot.hasDueSales(at: now) else { continue }
                try? edit(id) { $0.settleSales(at: now) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }()

    fileprivate static func read(_ account: Int64) throws -> Ledger {
        if Thread.isMainThread, activeAccounts.insert(account).inserted {
            _ = saleTimer
            mirror(account)
            installGiftProvider()
        }
        guard let store else { throw CocoaError(.fileNoSuchFile) }
        return try store.read(account)
    }

    private static func installGiftProvider() {
        guard AyuVisualWallet.giftProvider == nil else { return }
        AyuVisualWallet.giftProvider = { accountId, peerId in
            guard supports(peerId), let store, let ledger = try? store.read(accountId) else { return [] }
            return ledger.collection(of: peerId.toInt64()).compactMap { item -> ProfileGiftsContext.State.StarGift? in
                guard let gift = item.art.fullGift else { return nil }
                let reference: StarGiftReference?
                if case let .unique(unique) = gift {
                    reference = .slug(slug: unique.slug)
                } else {
                    reference = nil
                }
                return ProfileGiftsContext.State.StarGift(
                    gift: gift,
                    reference: reference,
                    fromPeer: nil,
                    date: Int32(clamping: Int((item.acquiredAt ?? Date(timeIntervalSince1970: 0)).timeIntervalSince1970)),
                    text: nil,
                    entities: nil,
                    nameHidden: false,
                    savedToProfile: true,
                    pinnedToTop: false,
                    convertStars: nil,
                    canUpgrade: false,
                    canExportDate: nil,
                    upgradeStars: nil,
                    transferStars: nil,
                    canTransferDate: nil,
                    canResaleDate: nil,
                    collectionIds: nil,
                    prepaidUpgradeHash: nil,
                    upgradeSeparate: false,
                    dropOriginalDetailsStars: nil,
                    number: nil,
                    isRefunded: false,
                    canCraftAt: nil
                )
            }
        }
    }

    /// Copies the numbers the core needs (balances shown by `StarsContext`, the real-payment guard) out of the ledger.
    private static func mirror(_ account: Int64) {
        guard let store, let ledger = try? store.read(account) else { return }
        AyuVisualWallet.publish(
            accountId: account,
            active: ledger.enabled,
            stars: ledger.balance(account, .stars),
            gram: ledger.balance(account, .gram)
        )
    }

    @discardableResult
    fileprivate static func edit<T>(_ account: Int64, _ edit: (inout Ledger) throws -> T) throws -> T {
        guard let store else { throw CocoaError(.fileNoSuchFile) }
        let result = try store.edit(account, edit)
        mirror(account)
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

    public static func balance(_ context: AccountContext, gram: Bool = false) -> Int64? {
        let account = context.account.peerId.toInt64()
        return (try? read(account))?.balance(account, gram ? .gram : .stars)
    }

    public static func presentBalances(context: AccountContext, from controller: ViewController) {
        let values = VisualNFTCurrency.allCases.compactMap { currency in
            balance(context, gram: currency == .gram).map { "\(currency.format($0)) \(currency.label)" }
        }
        showNotice(values.isEmpty ? "Включите Визуальные Stars или GRAM в настройках AyuGram." : values.joined(separator: " · ") + "\nТолько для визуальных подарков, не для реальных платежей.", from: controller)
    }

    public static func editBalance(context: AccountContext, gram: Bool = false, from controller: ViewController) {
        let currency: VisualNFTCurrency = gram ? .gram : .stars
        guard let initial = balance(context, gram: gram) else { return }
        let alert = UIAlertController(title: "Изменить визуальный баланс \(currency.label)", message: "Только для симуляции подарков. Настоящие средства и кошелёк не меняются.", preferredStyle: .alert)
        alert.addTextField { field in
            field.text = currency.format(initial)
            field.keyboardType = gram ? .decimalPad : .numberPad
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak alert, weak controller] _ in
            guard let controller else { return }
            guard let text = alert?.textFields?.first?.text, let value = currency.parse(text) else {
                showNotice("Введите допустимую сумму от нуля.", from: controller)
                return
            }
            let id = context.account.peerId.toInt64()
            do { try edit(id) { try $0.setBalance(value, peer: id, currency: currency) } }
            catch { showNotice(errorText(error), from: controller) }
        })
        controller.present(alert, animated: true)
    }

    public static func importScreen(context: AccountContext) -> ViewController {
        VisualNFTScreen(context: context, mode: .importLink)
    }

    public static func constructor(context: AccountContext) -> ViewController {
        VisualNFTScreen(context: context, mode: .constructor)
    }

    public struct ProfileGift {
        public let id: UUID
        public let title: String
        fileprivate let art: NFTArtwork
    }

    public static func profileGifts(_ context: AccountContext, peer: EnginePeer.Id) -> [ProfileGift] {
        guard supports(peer) else { return [] }
        return (try? read(context.account.peerId.toInt64()))?.collection(of: peer.toInt64()).map {
            ProfileGift(id: $0.id, title: $0.art.displayName + ($0.listing.map { " · \($0.label)" } ?? ""), art: $0.art)
        } ?? []
    }

    public static func profileGiftView(_ context: AccountContext, theme: PresentationTheme, gift: ProfileGift) -> UIView {
        ArtView(context: context, theme: theme, art: gift.art)
    }

    /// The local copy of a collectible that this account holds, by its link name.
    public static func localItemId(_ context: AccountContext, slug: String) -> UUID? {
        let account = context.account.peerId.toInt64()
        let key = slug.lowercased()
        return (try? read(account))?.collection(of: account).first(where: { $0.sourceKey == key })?.id
    }

    public static func openProfileGift(_ context: AccountContext, id: UUID) -> ViewController {
        VisualNFTScreen(context: context, mode: .item(id))
    }

    public struct ChatGift {
        public let id: UUID
        public let title: String
        public let detail: String
        fileprivate let art: NFTArtwork
    }

    /// The plaque under the chat header is retired; gifts show in the profile's gifts list.
    public static func latestChatGift(_ context: AccountContext, peer: EnginePeer.Id) -> ChatGift? {
        return nil
    }

    public static func chatGiftView(_ context: AccountContext, theme: PresentationTheme, gift: ChatGift) -> UIView {
        ArtView(context: context, theme: theme, art: gift.art)
    }

    public static func giftHistory(context: AccountContext, peer: EnginePeer.Id) -> ViewController {
        VisualNFTScreen(context: context, mode: .history(peer))
    }

    private static func showNotice(_ text: String, from controller: ViewController) {
        DispatchQueue.main.async { [weak controller] in
            guard let controller, controller.viewIfLoaded?.window != nil else { return }
            let alert = UIAlertController(title: "Визуальные подарки", message: text, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            controller.present(alert, animated: true)
        }
    }

    fileprivate static func errorText(_ error: Error) -> String {
        switch error as? VisualNFTError {
        case .disabled: return "Визуальные NFT выключены."
        case .currencyDisabled: return "Включите эту визуальную валюту в настройках AyuGram."
        case .insufficientFunds: return "Недостаточно средств на визуальном балансе."
        case .alreadyImported: return "Этот NFT уже есть в локальной коллекции на этом устройстве."
        default: return "Не удалось сохранить визуальную операцию."
        }
    }

    /// In visual mode this path owns the entire action, including errors. Never fall back to a real checkout.
    public static func buyMarketIfEnabled(context: AccountContext, gift: StarGift.UniqueGift, recipient: EnginePeer.Id, from controller: ViewController?) -> Bool {
        guard preferences(context).enabled else { return false }
        if let controller {
            confirmPurchase(context: context, art: NFTArtwork(gift), sourceKey: gift.slug, recipient: recipient, prices: marketPrices(gift), from: controller, completion: nil)
        }
        return true
    }

    public static func buyRegularIfEnabled(context: AccountContext, gift: StarGift.Gift, recipient: EnginePeer.Id, price: Int64, from controller: ViewController?, completion: (() -> Void)?) -> Bool {
        guard preferences(context).enabled else { return false }
        if let controller {
            let prices = gift.flags.contains(.isAuction) || gift.soldOut != nil || price <= 0 ? [] : [VisualNFTPrice(currency: .stars, units: price)]
            confirmPurchase(context: context, art: NFTArtwork(gift), sourceKey: nil, recipient: recipient, prices: prices, from: controller, completion: completion)
        }
        return true
    }

    private static func showAlert(_ context: AccountContext, _ text: String, from controller: ViewController) {
        DispatchQueue.main.async { [weak controller] in
            guard let controller, controller.viewIfLoaded?.window != nil else { return }
            let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
            controller.present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: {})], parseMarkdown: false), in: .window(.root))
        }
    }

    private static func confirmPurchase(context: AccountContext, art: NFTArtwork, sourceKey: String?, recipient: EnginePeer.Id, prices: [VisualNFTPrice], from controller: ViewController, completion: (() -> Void)?) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = presentationData.strings
        guard supports(recipient), !prices.isEmpty else {
            showAlert(context, strings.Gift_Buy_ErrorUnknown, from: controller)
            return
        }
        let id = context.account.peerId.toInt64()
        let gift = recipient != context.account.peerId
        let affordable = prices.filter { price in
            guard let balance = balance(context, gram: price.currency == .gram) else { return false }
            return balance >= price.units
        }
        guard !affordable.isEmpty else {
            showAlert(context, "Недостаточно средств на балансе.", from: controller)
            return
        }
        var actions: [TextAlertAction] = [TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {})]
        var priceTexts: [String] = []
        for price in affordable {
            let buttonTitle: String
            switch price.currency {
            case .stars:
                buttonTitle = strings.Gift_Buy_Confirm_BuyFor(Int32(clamping: price.units))
                priceTexts.append(strings.Gift_Buy_Confirm_Text_Stars(Int32(clamping: price.units)))
            case .gram:
                let value = formatTonAmountText(price.units, dateTimeFormat: presentationData.dateTimeFormat, maxDecimalPositions: nil)
                buttonTitle = strings.Gift_Buy_Confirm_BuyForTon(value).string
                priceTexts.append(value + " GRAM")
            }
            actions.append(TextAlertAction(type: .defaultAction, title: buttonTitle, action: { [weak controller] in
                guard let controller else { return }
                do {
                    try edit(id) { try $0.acquire(art, sourceKey: sourceKey, buyer: id, recipient: recipient.toInt64(), price: price, gift: gift) }
                    completion?()
                } catch { showAlert(context, errorText(error), from: controller) }
            }))
        }
        let text = strings.Gift_Buy_Confirm_Text(art.displayName, priceTexts.joined(separator: " / ")).string
        controller.present(textAlertController(context: context, title: strings.Gift_Buy_Confirm_Title, text: text, actions: actions, parseMarkdown: true), in: .window(.root))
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
            component: AnyComponent(GiftCompositionComponent(context: context, theme: theme, subject: art.regularFile.map { .generic($0) } ?? .preview(art.attributes), requestUpdate: { [weak self] _ in self?.setNeedsLayout() })),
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
        case importLink
        case history(EnginePeer.Id)
        case importPreview(StarGift.UniqueGift)
        case item(UUID)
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
    private var notice: String?
    private var busy = false

    init(context: AccountContext, mode: Mode) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.mode = mode
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentationData))
        self.title = "Визуальные NFT"
        switch mode {
        case .importLink: self.title = "Добавить NFT в профиль"
        case .history: self.title = "Локальные подарки в чате"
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
        case .importLink:
            label("Копия появится в обычном профиле только на этом устройстве.")
            button("Вставить ссылку t.me/nft/…") { $0.enterLink() }
        case let .history(peerId):
            for event in ledger.events(for: peerId.toInt64()) {
                let title: String
                switch event.kind {
                case .purchase: title = "Вы купили себе подарок"
                case .gift: title = "Вы подарили подарок"
                case .transfer: title = "Вы передали подарок"
                case .sale: title = "Вы продали подарок"
                }
                label(title + (event.price.map { " · \($0.label)" } ?? ""), heading: true)
                label(DateFormatter.localizedString(from: event.date, dateStyle: .short, timeStyle: .short))
                art(event.art)
            }
        case let .item(id):
            guard let item = ledger.item(id) else { label("Подарка больше нет в локальном профиле."); return }
            art(item.art)
            if let listing = item.listing { label("На продаже: \(listing.label)") }
            if item.giftedBy != nil { label("Получен визуально в подарок") }
            guard item.owner == own.key else { return }
            if item.art.regularFile == nil {
                if AyuConfig.localPremium {
                    let wearing = ledger.wearing(by: own.key, premium: true)?.id == id
                    button(wearing ? "Снять с имени" : "Носить возле имени") { screen in
                        screen.mutate { try $0.wear(wearing ? nil : id, by: screen.own.key, premium: AyuConfig.localPremium) }
                    }
                } else { label("Для ношения возле имени включите Локальный Premium.") }
                button("Передать за 25 виртуальных Stars") { screen in screen.selectPeer("Кому передать") { $0.confirmTransfer(item, to: $1) } }
                button(item.listing == nil ? "Продать визуально" : "Изменить цену") { $0.open(.listingCurrency(item)) }
                if item.listing != nil {
                    button("Снять с продажи") { screen in screen.mutate("Снято с продажи.") { try $0.setListing(id, by: screen.own.key, price: nil) } }
                }
            }
        case let .importPreview(gift):
            let artwork = NFTArtwork(gift)
            art(artwork)
            button("Добавить NFT в профиль") { screen in
                screen.mutate("Копия добавлена в обычный профиль. Баланс не изменился.") {
                    try $0.acquire(artwork, sourceKey: gift.slug, buyer: screen.own.key, recipient: screen.own.key)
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
                            if let screen { screen.open(.item(id)) }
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
        case .constructor:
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
        default: break
        }
    }

    private func enterLink() {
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
                    screen.open(.importPreview(result))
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
            screen.mutate("На продаже: \(price.label). Через 5–60 секунд симуляции на баланс поступит \(currency.format(price.proceeds)) \(currency.label).") {
                try $0.setListing(item.id, by: item.owner, price: price)
            }
        }
    }

    private func confirmTransfer(_ item: Item, to: NFTPeer) {
        let fee = to.key == own.key || item.art.regularFile != nil ? nil : VisualNFTPrice(currency: .stars, units: 25)
        let cost = fee.map { "Стоимость: \($0.label)." } ?? "Бесплатно."
        confirm("Передать визуально?", text: "\(item.art.displayName) → \(to.name). \(cost) Только на этом устройстве.") { screen in
            screen.mutate("Готово. Предмет в локальной коллекции: \(to.name).") {
                try $0.transfer(item.id, from: screen.own.key, to: to.key, fee: fee)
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
