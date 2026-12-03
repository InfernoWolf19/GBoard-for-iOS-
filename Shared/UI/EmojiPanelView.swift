import UIKit

protocol EmojiPanelDelegate: AnyObject {
    func emojiPanel(_ panel: EmojiPanelView, didSelect emoji: String)
    func emojiPanelDidTapDelete(_ panel: EmojiPanelView)
    func emojiPanelDidTapBack(_ panel: EmojiPanelView)
}

final class EmojiPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    weak var delegate: EmojiPanelDelegate?

    private var theme = Theme.light
    private var recents: [String] = []
    private var categoryIndex = 1 // 0 = recents, then EmojiData.categories
    private var items: [String] = []
    private let collection: UICollectionView
    private let toolbar = UIStackView()
    private var toolbarButtons: [UIButton] = []
    private let backButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 44, height: 44)
        layout.minimumInteritemSpacing = 2
        layout.minimumLineSpacing = 2
        layout.sectionInset = UIEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        collection.dataSource = self
        collection.delegate = self
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        collection.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collection)

        toolbar.axis = .horizontal
        toolbar.distribution = .fillEqually
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toolbar)

        backButton.setTitle("ABC", for: .normal)
        backButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        toolbar.addArrangedSubview(backButton)

        let icons = ["clock"] + EmojiData.categories.map(\.icon)
        for (i, icon) in icons.enumerated() {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)), for: .normal)
            b.tag = i
            b.addTarget(self, action: #selector(categoryTapped(_:)), for: .touchUpInside)
            toolbar.addArrangedSubview(b)
            toolbarButtons.append(b)
        }
        deleteButton.setImage(UIImage(systemName: "delete.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)), for: .normal)
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)
        toolbar.addArrangedSubview(deleteButton)

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            toolbar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            toolbar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            toolbar.heightAnchor.constraint(equalToConstant: 38),
            collection.topAnchor.constraint(equalTo: topAnchor),
            collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: toolbar.topAnchor),
        ])
        reloadItems()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(theme: Theme) {
        self.theme = theme
        backgroundColor = theme.background.uiColor
        backButton.setTitleColor(theme.accent.uiColor, for: .normal)
        deleteButton.tintColor = theme.text.uiColor
        toolbarButtons.forEach { $0.tintColor = theme.text.uiColor }
        updateToolbarHighlight()
        collection.reloadData()
    }

    /// Call when the panel is shown so recents are current.
    func prepareForDisplay(recents: [String]) {
        self.recents = recents
        categoryIndex = recents.isEmpty ? 1 : 0
        reloadItems()
    }

    private func reloadItems() {
        items = categoryIndex == 0 ? recents : EmojiData.categories[categoryIndex - 1].emojis
        collection.reloadData()
        collection.setContentOffset(.zero, animated: false)
        updateToolbarHighlight()
    }

    private func updateToolbarHighlight() {
        for b in toolbarButtons {
            b.backgroundColor = (b.tag == categoryIndex) ? theme.key.uiColor : .clear
            b.layer.cornerRadius = 6
        }
    }

    @objc private func categoryTapped(_ sender: UIButton) { categoryIndex = sender.tag; reloadItems() }
    @objc private func backTapped() { delegate?.emojiPanelDidTapBack(self) }
    @objc private func deleteTapped() { delegate?.emojiPanelDidTapDelete(self) }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath) as! EmojiCell
        cell.label.text = items[indexPath.item]
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        delegate?.emojiPanel(self, didSelect: items[indexPath.item])
    }
}

private final class EmojiCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 30)
        label.textAlignment = .center
        label.frame = contentView.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
