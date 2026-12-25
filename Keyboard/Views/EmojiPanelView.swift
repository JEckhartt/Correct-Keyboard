import UIKit

protocol EmojiPanelDelegate: AnyObject {
    func emojiPanel(_ panel: EmojiPanelView, didPick emoji: String)
    func emojiPanelDidTapBackspace(_ panel: EmojiPanelView)
    func emojiPanelDidClose(_ panel: EmojiPanelView)
    func emojiPanelDidTapSettings(_ panel: EmojiPanelView)
}

/// Horizontally scrolling emoji grid with a category bar along the bottom.
final class EmojiPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    weak var delegate: EmojiPanelDelegate?

    private static let recentsKey = "recentEmojis"
    private static let maxRecents = 32

    private var sections: [EmojiCategory] = []
    private let collection: UICollectionView
    private let bar = UIStackView()
    private var categoryButtons: [UIButton] = []
    private let abcButton = UIButton(type: .system)
    private let backspaceButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)
    private var theme: Theme = .light

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 42, height: 40)
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 12)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.dataSource = self
        collection.delegate = self
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        addSubview(collection)

        bar.axis = .horizontal
        bar.distribution = .fillEqually
        // ABC and backspace are used most: they sit at the ends, wider than the rest.
        [bar, abcButton, backspaceButton].forEach(addSubview)

        abcButton.setTitle("ABC", for: .normal)
        abcButton.titleLabel?.font = Theme.roundedFont(size: 15, weight: .semibold)
        abcButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        backspaceButton.setImage(UIImage(systemName: "delete.left"), for: .normal)
        backspaceButton.accessibilityLabel = "Verwijder"
        backspaceButton.addTarget(self, action: #selector(backspace), for: .touchUpInside)
        settingsButton.setImage(UIImage(systemName: "gearshape"), for: .normal)
        settingsButton.accessibilityLabel = "Instellingen"
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        reloadSections()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func apply(theme: Theme) {
        self.theme = theme
        backgroundColor = .clear
        abcButton.tintColor = theme.label
        backspaceButton.tintColor = theme.label
        settingsButton.tintColor = theme.label
        tintCategories()
    }

    private func tintCategories() {
        categoryButtons.forEach { $0.tintColor = $0.isSelected ? theme.accent : theme.secondaryLabel }
    }

    private func select(category index: Int) {
        for button in categoryButtons { button.isSelected = button.tag == index }
        tintCategories()
    }

    private func reloadSections() {
        let recents = UserDefaults.standard.stringArray(forKey: EmojiPanelView.recentsKey) ?? []
        sections = (recents.isEmpty ? [] : [EmojiCategory(name: "Recent", symbol: "clock", emojis: recents)]) + EmojiData.categories
        bar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        bar.addArrangedSubview(settingsButton)
        categoryButtons = sections.enumerated().map { index, category in
            // .custom: a selected .system button draws its own filled box.
            let button = UIButton(type: .custom)
            button.setImage(UIImage(systemName: category.symbol), for: .normal)
            button.tag = index
            button.accessibilityLabel = category.name
            button.accessibilityIdentifier = "category-\(index)"
            button.addTarget(self, action: #selector(jump(_:)), for: .touchUpInside)
            bar.addArrangedSubview(button)
            return button
        }
        select(category: 0)
        collection.reloadData()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let barHeight: CGFloat = 40
        let endWidth: CGFloat = 52
        collection.frame = CGRect(x: 0, y: 4, width: bounds.width, height: bounds.height - barHeight - 4)
        let barY = bounds.height - barHeight
        abcButton.frame = CGRect(x: 0, y: barY, width: endWidth, height: barHeight)
        backspaceButton.frame = CGRect(x: bounds.width - endWidth, y: barY, width: endWidth, height: barHeight)
        bar.frame = CGRect(x: endWidth, y: barY, width: bounds.width - 2 * endWidth, height: barHeight)
        if let layout = collection.collectionViewLayout as? UICollectionViewFlowLayout {
            let rows = max(1, floor(collection.bounds.height / 40))
            layout.itemSize = CGSize(width: 42, height: collection.bounds.height / rows)
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emojis.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath) as! EmojiCell
        cell.label.text = sections[indexPath.section].emojis[indexPath.item]
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let emoji = sections[indexPath.section].emojis[indexPath.item]
        delegate?.emojiPanel(self, didPick: emoji)
        remember(emoji)
    }

    private func remember(_ emoji: String) {
        var recents = UserDefaults.standard.stringArray(forKey: EmojiPanelView.recentsKey) ?? []
        recents.removeAll { $0 == emoji }
        recents.insert(emoji, at: 0)
        UserDefaults.standard.set(Array(recents.prefix(EmojiPanelView.maxRecents)), forKey: EmojiPanelView.recentsKey)
        // Recents are refreshed the next time the panel opens, so the grid doesn't jump under the finger.
    }

    func prepareForDisplay() {
        reloadSections()
        collection.setContentOffset(.zero, animated: false)
    }

    @objc private func jump(_ sender: UIButton) {
        guard sender.tag < sections.count, !sections[sender.tag].emojis.isEmpty else { return }
        collection.scrollToItem(at: IndexPath(item: 0, section: sender.tag), at: .left, animated: false)
        select(category: sender.tag)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // Only follow the finger: after a tap on a category that one stays selected, also when
        // it is too short to scroll all the way to the left.
        guard scrollView.isDragging || scrollView.isDecelerating,
              let path = collection.indexPathForItem(at: CGPoint(x: collection.contentOffset.x + 30, y: 20)) else { return }
        select(category: path.section)
    }

    @objc private func close() { delegate?.emojiPanelDidClose(self) }
    @objc private func openSettings() { delegate?.emojiPanelDidTapSettings(self) }
    @objc private func backspace() { delegate?.emojiPanelDidTapBackspace(self) }
}

private final class EmojiCell: UICollectionViewCell {
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 30)
        label.textAlignment = .center
        contentView.addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds
    }

    override var isHighlighted: Bool {
        didSet { contentView.backgroundColor = isHighlighted ? UIColor.gray.withAlphaComponent(0.25) : .clear }
    }
}
