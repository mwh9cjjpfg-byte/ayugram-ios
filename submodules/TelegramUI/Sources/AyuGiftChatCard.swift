import UIKit
import AccountContext
import TelegramPresentationData
import AyuVisualNFTUI

final class AyuGiftChatCard: UIButton {
    let id: UUID
    let theme: PresentationTheme
    private let artwork: UIView
    private let titleView = UILabel()
    private let detailView = UILabel()
    var open: (() -> Void)?

    init(gift: AyuVisualNFT.ChatGift, context: AccountContext, theme: PresentationTheme) {
        self.id = gift.id
        self.theme = theme
        self.artwork = AyuVisualNFT.chatGiftView(context, theme: theme, gift: gift)
        super.init(frame: .zero)
        backgroundColor = theme.list.itemBlocksBackgroundColor
        layer.cornerRadius = 14
        clipsToBounds = true
        titleView.font = UIFont.preferredFont(forTextStyle: .subheadline)
        titleView.textColor = theme.list.itemPrimaryTextColor
        titleView.text = gift.title
        detailView.font = UIFont.preferredFont(forTextStyle: .caption2)
        detailView.textColor = theme.list.itemSecondaryTextColor
        detailView.text = "Локально · " + gift.detail
        detailView.numberOfLines = 2
        addSubview(artwork)
        addSubview(titleView)
        addSubview(detailView)
        accessibilityLabel = gift.title + ". " + gift.detail + ". Локальная симуляция."
        accessibilityHint = "Открыть локальные записи о подарках в этом чате"
        addTarget(self, action: #selector(pressed), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        artwork.frame = CGRect(x: 5, y: 5, width: 56, height: bounds.height - 10)
        titleView.frame = CGRect(x: 70, y: 7, width: max(0, bounds.width - 80), height: 23)
        detailView.frame = CGRect(x: 70, y: 30, width: max(0, bounds.width - 80), height: 31)
    }

    @objc private func pressed() { open?() }
}
