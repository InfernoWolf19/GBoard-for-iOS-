import UIKit

protocol SnippetsPanelDelegate: AnyObject {
    func snippetsPanel(_ panel: SnippetsPanelView, didSelect text: String)
    func snippetsPanelDidTapBack(_ panel: SnippetsPanelView)
}

/// The user's pinned phrases and text shortcuts as tappable cards. Tapping inserts the expansion.
/// Content is edited in the app (Settings > Toolbar, clipboard & snippets); it is read-only here.
final class SnippetsPanelView: UIView, UITableViewDataSource, UITableViewDelegate {
    private struct Row { var caption: String?; var text: String }

    weak var delegate: SnippetsPanelDelegate?

    let table = UITableView(frame: .zero, style: .grouped)
    private let bottomBar = PanelBottomBar(title: "Snippets", backIdentifier: "ob-snippets-back")
    private let emptyLabel = UILabel()
    private var sections: [(title: String, rows: [Row])] = []
    private var theme = Theme.light

    override init(frame: CGRect) {
        super.init(frame: frame)
        table.dataSource = self
        table.delegate = self
        table.register(SnippetCell.self, forCellReuseIdentifier: "snippet")
        table.separatorStyle = .none
        table.backgroundColor = .clear
        table.sectionHeaderTopPadding = 0
        table.estimatedRowHeight = 50
        table.rowHeight = 50
        table.accessibilityIdentifier = "ob-snippets-list"
        table.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.text = "No snippets yet.\nAdd text shortcuts and pinned phrases in the OpenBoard app:\nToolbar, clipboard & snippets."
        table.backgroundView = emptyLabel

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        addSubview(table)
        addSubview(bottomBar)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: topAnchor),
            table.leadingAnchor.constraint(equalTo: leadingAnchor),
            table.trailingAnchor.constraint(equalTo: trailingAnchor),
            table.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        apply(theme: theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(theme: Theme) {
        self.theme = theme
        backgroundColor = theme.background.uiColor
        bottomBar.apply(theme: theme)
        emptyLabel.textColor = theme.text.uiColor.withAlphaComponent(0.55)
        table.reloadData()
    }

    /// Phrases first (they are the ones the user pinned on purpose), then shortcuts that have both parts filled in.
    func setContent(shortcuts: [TextShortcut], pinnedPhrases: [String]) {
        sections = []
        let phrases = pinnedPhrases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !phrases.isEmpty { sections.append(("Pinned phrases", phrases.map { Row(caption: nil, text: $0) })) }
        let valid = shortcuts.filter { !$0.trigger.isEmpty && !$0.expansion.isEmpty }
        if !valid.isEmpty { sections.append(("Text shortcuts", valid.map { Row(caption: $0.trigger, text: $0.expansion) })) }
        emptyLabel.isHidden = !sections.isEmpty
        table.reloadData()
    }

    @objc private func backTapped() { delegate?.snippetsPanelDidTapBack(self) }

    // MARK: - Table

    func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let v = UIView()
        let label = UILabel()
        label.text = sections[section].title.uppercased()
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = theme.text.uiColor.withAlphaComponent(0.5)
        label.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 18),
            label.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -4),
        ])
        return v
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 26 }
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { 2 }
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { UIView() }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "snippet", for: indexPath) as! SnippetCell
        let row = sections[indexPath.section].rows[indexPath.row]
        cell.configure(caption: row.caption, text: row.text, theme: theme)
        cell.accessibilityIdentifier = "ob-snippet-\(indexPath.section)-\(indexPath.row)"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        delegate?.snippetsPanel(self, didSelect: sections[indexPath.section].rows[indexPath.row].text)
    }
}

private final class SnippetCell: UITableViewCell {
    private let body = UIView()
    private let caption = UILabel()
    private let label = UILabel()
    private let stack = UIStackView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        body.layer.cornerRadius = 8
        body.layer.shadowColor = UIColor.black.cgColor
        body.layer.shadowOffset = CGSize(width: 0, height: 1)
        body.layer.shadowOpacity = 0.2
        body.layer.shadowRadius = 0
        caption.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        label.font = .systemFont(ofSize: 15)
        label.numberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        stack.axis = .vertical
        stack.spacing = 1
        stack.addArrangedSubview(caption)
        stack.addArrangedSubview(label)
        stack.translatesAutoresizingMaskIntoConstraints = false
        body.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(body)
        body.addSubview(stack)
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            body.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            body.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            body.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: body.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(caption text: String?, text body: String, theme: Theme) {
        caption.text = text
        caption.isHidden = text == nil
        caption.textColor = theme.accent.uiColor
        label.text = body.replacingOccurrences(of: "\n", with: " ")
        label.textColor = theme.text.uiColor
        self.body.backgroundColor = theme.key.uiColor
    }
}
