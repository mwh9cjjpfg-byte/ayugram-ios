import UIKit
import Display
import AccountContext
import TelegramPresentationData
import AyuVisualNFTUI

final class AyuVisualGiftProfileRow: PeerInfoScreenItem {
    let id: AnyHashable
    let gifts: [AyuVisualNFT.ProfileGift]
    let open: (UUID) -> Void

    init(id: Int, gifts: [AyuVisualNFT.ProfileGift], open: @escaping (UUID) -> Void) {
        self.id = AnyHashable(id)
        self.gifts = gifts
        self.open = open
    }

    func node() -> PeerInfoScreenItemNode { AyuVisualGiftProfileRowNode() }
}

private final class GiftProfileTile: UIButton {
    let giftId: UUID
    let titleView = UILabel()
    let artwork: UIView
    var open: (() -> Void)?

    init(giftId: UUID, artwork: UIView) {
        self.giftId = giftId
        self.artwork = artwork
        super.init(frame: .zero)
        layer.cornerRadius = 11
        clipsToBounds = true
        titleView.textAlignment = .center
        titleView.font = UIFont.preferredFont(forTextStyle: .caption2)
        titleView.numberOfLines = 2
        titleView.isUserInteractionEnabled = false
        addSubview(artwork)
        addSubview(titleView)
        addTarget(self, action: #selector(pressed), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func pressed() { open?() }
}

private final class AyuVisualGiftProfileRowNode: PeerInfoScreenItemNode {
    private var tiles: [GiftProfileTile] = []
    private weak var artworkTheme: PresentationTheme?

    override func update(context: AccountContext, width: CGFloat, safeInsets: UIEdgeInsets, presentationData: PresentationData, item: PeerInfoScreenItem, topItem: PeerInfoScreenItem?, bottomItem: PeerInfoScreenItem?, hasCorners: Bool, transition: ContainedViewLayoutTransition) -> CGFloat {
        guard let item = item as? AyuVisualGiftProfileRow else { return 0 }
        let theme = presentationData.theme
        self.backgroundColor = theme.list.itemBlocksBackgroundColor
        if tiles.map(\.giftId) != item.gifts.map(\.id) || artworkTheme !== theme {
            for tile in tiles { tile.removeFromSuperview() }
            artworkTheme = theme
            tiles = item.gifts.map { gift in
                let tile = GiftProfileTile(giftId: gift.id, artwork: AyuVisualNFT.profileGiftView(context, theme: theme, gift: gift))
                self.view.addSubview(tile)
                return tile
            }
        }
        let left = safeInsets.left + 12.0
        let tileWidth = max(1.0, floor((width - left - safeInsets.right - 12.0 - 16.0) / 3.0))
        let artHeight = min(tileWidth, 144.0)
        for (index, tile) in tiles.enumerated() {
            let gift = item.gifts[index]
            tile.open = { item.open(gift.id) }
            tile.accessibilityLabel = gift.title + ", визуальный подарок"
            tile.backgroundColor = theme.list.blocksBackgroundColor
            tile.titleView.textColor = theme.list.itemPrimaryTextColor
            tile.titleView.text = gift.title
            tile.frame = CGRect(x: left + CGFloat(index) * (tileWidth + 8.0), y: 4.0, width: tileWidth, height: artHeight + 36.0)
            tile.artwork.frame = CGRect(x: 0, y: 0, width: tileWidth, height: artHeight)
            tile.titleView.frame = CGRect(x: 3, y: artHeight, width: max(0, tileWidth - 6), height: 35.0)
        }
        return artHeight + 46.0
    }
}
