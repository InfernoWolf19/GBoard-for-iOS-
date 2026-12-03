import UIKit

protocol ClipboardPanelDelegate: AnyObject {
    /// A saved clip was tapped: insert it.
    func clipboardPanel(_ panel: ClipboardPanelView, didSelect text: String)
    /// The system Paste button was tapped (no Allow Paste prompt): insert it and save it in the history.
    func clipboardPanel(_ panel: ClipboardPanelView, didPaste text: String, concealed: Bool)
    /// "Save" was tapped: save whatever is on the clipboard without inserting it.
    func clipboardPanelDidRequestSave(_ panel: ClipboardPanelView)
    func clipboardPanelDidTapBack(_ panel: ClipboardPanelView)
}

/// Clipboard history panel (replaces the keys, like the emoji panel).
final class ClipboardPanelView: UIView, UITableViewDataSource, UITableViewDelegate {
    weak var delegate: ClipboardPanelDelegate?
    var store: ClipboardStore?
    /// Without Full Access the keyboard cannot read the clipboard: the panel explains that instead of being empty.
    private(set) var hasFullAccess = true

    let table = UITableView(frame: .zero, style: .plain)
    private let filter = UISegmentedControl(items: ["All", "Pinned"])
    private let saveButton = UIButton(type: .system)
    private let pasteControl: UIPasteControl
    private let header = UIView()
    private let bottomBar = PanelBottomBar(title: "Clipboard", backIdentifier: "ob-clip-back", actionTitle: "Clear all")
    private let emptyLabel = UILabel()
    private let noAccessView = UIView()
    private let noAccessIcon = UIImageView()
    private let noAccessTitle = UILabel()
    private let noAccessBody = UILabel()
    private let statusLabel = UILabel()
    private var statusToken = 0
    private var rows: [ClipItem] = []
    private var theme = Theme.light
    private var hasNewText = false

    override init(frame: CGRect) {
        let config = UIPasteControl.Configuration()
        config.displayMode = .iconAndLabel
        config.cornerStyle = .capsule
        pasteControl = UIPasteControl(configuration: config)
        super.init(frame: frame)
        // The panel is the paste target: tapping the system control hands us the text with no prompt.
        pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
        pasteControl.target = self
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Build

    private func build() {
        filter.selectedSegmentIndex = 0
        filter.accessibilityIdentifier = "ob-clip-filter"
        filter.addTarget(self, action: #selector(filterChanged), for: .valueChanged)

        var saveConfig = UIButton.Configuration.tinted()
        saveConfig.title = "Save"
        saveConfig.image = UIImage(systemName: "square.and.arrow.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        saveConfig.imagePadding = 4
        saveConfig.cornerStyle = .capsule
        saveConfig.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
        saveButton.configuration = saveConfig
        saveButton.accessibilityIdentifier = "ob-clip-save"
        saveButton.accessibilityLabel = "Save clipboard to history"
        saveButton.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)

        pasteControl.accessibilityIdentifier = "ob-clip-paste"

        for v in [filter, saveButton, pasteControl] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(v)
        }
        header.translatesAutoresizingMaskIntoConstraints = false

        table.dataSource = self
        table.delegate = self
        table.register(ClipCell.self, forCellReuseIdentifier: "clip")
        table.separatorStyle = .none
        table.backgroundColor = .clear
        table.rowHeight = 54
        table.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 6, right: 0)
        table.translatesAutoresizingMaskIntoConstraints = false
        table.accessibilityIdentifier = "ob-clip-list"

        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.font = .systemFont(ofSize: 14)
        table.backgroundView = emptyLabel

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        bottomBar.actionButton.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)
        bottomBar.actionButton.accessibilityIdentifier = "ob-clip-clear"

        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.layer.cornerRadius = 15
        statusLabel.layer.masksToBounds = true
        statusLabel.alpha = 0
        statusLabel.isUserInteractionEnabled = false
        statusLabel.accessibilityIdentifier = "ob-clip-status"
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        buildNoAccess()

        for v in [header, table, bottomBar, noAccessView, statusLabel] as [UIView] { addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 46),
            filter.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            filter.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            filter.widthAnchor.constraint(equalToConstant: 118),
            filter.heightAnchor.constraint(equalToConstant: 32),
            pasteControl.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            pasteControl.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            pasteControl.widthAnchor.constraint(equalToConstant: 92),
            pasteControl.heightAnchor.constraint(equalToConstant: 34),
            saveButton.trailingAnchor.constraint(equalTo: pasteControl.leadingAnchor, constant: -8),
            saveButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            saveButton.heightAnchor.constraint(equalToConstant: 34),
            table.topAnchor.constraint(equalTo: header.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: leadingAnchor),
            table.trailingAnchor.constraint(equalTo: trailingAnchor),
            table.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            noAccessView.topAnchor.constraint(equalTo: topAnchor),
            noAccessView.leadingAnchor.constraint(equalTo: leadingAnchor),
            noAccessView.trailingAnchor.constraint(equalTo: trailingAnchor),
            noAccessView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            statusLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -8),
            statusLabel.heightAnchor.constraint(equalToConstant: 30),
            statusLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -24),
        ])
        apply(theme: theme)
        reload()
    }

    private func buildNoAccess() {
        noAccessIcon.image = UIImage(systemName: "lock.doc", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .light))
        noAccessIcon.contentMode = .center
        noAccessTitle.text = "Clipboard needs Full Access"
        noAccessTitle.font = .systemFont(ofSize: 16, weight: .semibold)
        noAccessTitle.textAlignment = .center
        noAccessBody.text = "iOS only lets a keyboard read the clipboard when Full Access is on.\nSettings > General > Keyboard > Keyboards > OpenBoard > Allow Full Access.\nClips stay on this device and are never sent anywhere."
        noAccessBody.font = .systemFont(ofSize: 13)
        noAccessBody.numberOfLines = 0
        noAccessBody.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [noAccessIcon, noAccessTitle, noAccessBody])
        stack.axis = .vertical
        stack.spacing = 6
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        noAccessView.addSubview(stack)
        noAccessView.accessibilityIdentifier = "ob-clip-noaccess"
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: noAccessView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: noAccessView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: noAccessView.trailingAnchor, constant: -24),
        ])
    }

    // MARK: - State

    func apply(theme: Theme) {
        self.theme = theme
        backgroundColor = theme.background.uiColor
        bottomBar.apply(theme: theme)
        filter.selectedSegmentTintColor = theme.key.uiColor
        filter.setTitleTextAttributes([.foregroundColor: theme.text.uiColor, .font: UIFont.systemFont(ofSize: 13, weight: .medium)], for: .normal)
        filter.setTitleTextAttributes([.foregroundColor: theme.text.uiColor, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)], for: .selected)
        filter.backgroundColor = theme.specialKey.uiColor.withAlphaComponent(0.6)
        emptyLabel.textColor = theme.text.uiColor.withAlphaComponent(0.55)
        noAccessIcon.tintColor = theme.accent.uiColor
        noAccessTitle.textColor = theme.text.uiColor
        noAccessBody.textColor = theme.text.uiColor.withAlphaComponent(0.65)
        statusLabel.backgroundColor = theme.text.uiColor.withAlphaComponent(0.88)
        statusLabel.textColor = theme.background.uiColor
        // UIPasteControl.Configuration is a class: edit it in place.
        pasteControl.configuration.baseBackgroundColor = theme.accent.uiColor
        pasteControl.configuration.baseForegroundColor = theme.background.uiColor
        updateSaveButton()
        table.reloadData()
    }

    /// Call each time the panel is shown.
    func prepareForDisplay(hasFullAccess: Bool, hasNewClipboardText: Bool) {
        self.hasFullAccess = hasFullAccess
        hasNewText = hasNewClipboardText
        filter.selectedSegmentIndex = 0
        noAccessView.isHidden = hasFullAccess
        header.isHidden = !hasFullAccess
        table.isHidden = !hasFullAccess
        bottomBar.actionButton.isHidden = !hasFullAccess
        updateSaveButton()
        reload()
    }

    private func updateSaveButton() {
        var c = saveButton.configuration ?? .tinted()
        c.baseForegroundColor = theme.accent.uiColor
        c.baseBackgroundColor = theme.accent.uiColor
        saveButton.configuration = c
        saveButton.alpha = hasNewText ? 1 : 0.8
    }

    func reload() {
        let pinnedOnly = filter.selectedSegmentIndex == 1
        rows = store?.displayItems(pinnedOnly: pinnedOnly) ?? []
        emptyLabel.text = pinnedOnly
            ? "No pinned clips.\nTap the pin on a clip to keep it."
            : "Nothing saved yet.\nCopy some text, then tap Paste or Save.\nPin clips you want to keep."
        emptyLabel.isHidden = !rows.isEmpty
        bottomBar.actionButton.isEnabled = (store?.items.contains { !$0.pinned } ?? false)
        table.reloadData()
    }

    /// A short message above the bottom bar ("Saved", "Not saved: looks like a password").
    func showStatus(_ text: String, duration: TimeInterval = 2.0) {
        statusToken += 1
        let token = statusToken
        statusLabel.text = "  \(text)  "
        statusLabel.layer.removeAllAnimations()
        statusLabel.alpha = 1
        UIView.animate(withDuration: 0.25, delay: duration, options: []) { [weak self] in
            if self?.statusToken == token { self?.statusLabel.alpha = 0 }
        }
    }

    // MARK: - Actions

    @objc private func filterChanged() { reload() }
    @objc private func backTapped() { delegate?.clipboardPanelDidTapBack(self) }
    @objc private func saveTapped() { delegate?.clipboardPanelDidRequestSave(self) }

    @objc private func clearTapped() {
        store?.clearUnpinned()
        reload()
        showStatus("Cleared (pinned clips kept)")
    }

    /// Called by the system Paste button. The user tapped it, so iOS shows no "Allow Paste" prompt.
    override func paste(itemProviders: [NSItemProvider]) {
        guard let provider = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
        let concealed = !ClipboardFilter.secretTypes.isDisjoint(with: provider.registeredTypeIdentifiers)
        _ = provider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
            guard let text = object as? String else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.delegate?.clipboardPanel(self, didPaste: text, concealed: concealed)
            }
        }
    }

    // MARK: - Table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "clip", for: indexPath) as! ClipCell
        let item = rows[indexPath.row]
        cell.configure(item: item, index: indexPath.row, theme: theme)
        cell.onPin = { [weak self] in
            guard let self else { return }
            if self.store?.togglePin(id: item.id) == nil { self.showStatus("Pin limit reached") }
            self.reload()
        }
        cell.onDelete = { [weak self] in self?.store?.delete(id: item.id); self?.reload() }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard indexPath.row < rows.count else { return }
        delegate?.clipboardPanel(self, didSelect: rows[indexPath.row].text)
    }
}

private final class ClipCell: UITableViewCell {
    var onPin: (() -> Void)?
    var onDelete: (() -> Void)?
    private let body = UIView()
    private let label = UILabel()
    private let pin = UIButton(type: .system)
    private let del = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        body.layer.cornerRadius = 8
        body.layer.shadowColor = UIColor.black.cgColor
        body.layer.shadowOffset = CGSize(width: 0, height: 1)
        body.layer.shadowOpacity = 0.2
        body.layer.shadowRadius = 0
        label.numberOfLines = 2
        label.font = .systemFont(ofSize: 15)
        label.lineBreakMode = .byTruncatingTail
        pin.addTarget(self, action: #selector(pinTapped), for: .touchUpInside)
        del.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)), for: .normal)
        del.addTarget(self, action: #selector(delTapped), for: .touchUpInside)
        contentView.addSubview(body)
        for v in [label, pin, del] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; body.addSubview(v) }
        body.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            body.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            body.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            body.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            label.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            label.trailingAnchor.constraint(equalTo: pin.leadingAnchor, constant: -4),
            del.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            del.topAnchor.constraint(equalTo: body.topAnchor),
            del.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            del.widthAnchor.constraint(equalToConstant: 44),
            pin.trailingAnchor.constraint(equalTo: del.leadingAnchor),
            pin.topAnchor.constraint(equalTo: body.topAnchor),
            pin.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            pin.widthAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(item: ClipItem, index: Int, theme: Theme) {
        label.text = item.text.replacingOccurrences(of: "\n", with: " ")
        label.textColor = theme.text.uiColor
        body.backgroundColor = theme.key.uiColor
        let name = item.pinned ? "pin.fill" : "pin"
        pin.setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)), for: .normal)
        pin.tintColor = item.pinned ? theme.accent.uiColor : theme.text.uiColor.withAlphaComponent(0.4)
        del.tintColor = theme.text.uiColor.withAlphaComponent(0.4)
        pin.accessibilityLabel = item.pinned ? "Unpin" : "Pin"
        del.accessibilityLabel = "Delete"
        pin.accessibilityIdentifier = "ob-clip-pin-\(index)"
        del.accessibilityIdentifier = "ob-clip-delete-\(index)"
        accessibilityIdentifier = "ob-clip-row-\(index)"
    }

    @objc private func pinTapped() { onPin?() }
    @objc private func delTapped() { onDelete?() }
}
