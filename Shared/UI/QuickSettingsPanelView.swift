import UIKit

protocol QuickSettingsPanelDelegate: AnyObject {
    func quickSettings(_ panel: QuickSettingsPanelView, didChange settings: KeyboardSettings)
    func quickSettingsDidTapBack(_ panel: QuickSettingsPanelView)
}

/// Settings you can change from inside the keyboard. They are saved in the keyboard's own container, so they work
/// even when the install has no App Group (common with free-Apple-ID sideloading) and the app's settings can't
/// reach the keyboard.
final class QuickSettingsPanelView: UIView {
    weak var delegate: QuickSettingsPanelDelegate?
    private(set) var settings = KeyboardSettings()
    private var theme = Theme.light

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    let bottomBar = PanelBottomBar(title: "Keyboard settings", backIdentifier: "ob-settings-back")
    private let notice = UILabel()
    private var themeButtons: [(UIButton, String)] = []
    private var switches: [(UISwitch, WritableKeyPath<KeyboardSettings, Bool>)] = []
    private var segments: [(UISegmentedControl, (KeyboardSettings) -> Int, (inout KeyboardSettings, Int) -> Void)] = []
    private var labels: [UILabel] = []
    private var separators: [UIView] = []

    static let themeOptions: [String] = ["auto"] + Theme.presets.map(\.id)
    static let keyHeights: [Double] = [0.9, 1.0, 1.15]

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = true
        stack.axis = .vertical
        stack.spacing = 0
        for v in [scroll, bottomBar] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor),
        ])
        bottomBar.backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)

        notice.numberOfLines = 0
        notice.font = .systemFont(ofSize: 13)
        notice.text = "Key sounds and haptics need Full Access: Settings › General › Keyboard › Keyboards › OpenBoard › Allow Full Access."
        notice.accessibilityIdentifier = "ob-set-fullaccess-notice"
        let noticeWrap = UIView()
        notice.translatesAutoresizingMaskIntoConstraints = false
        noticeWrap.addSubview(notice)
        NSLayoutConstraint.activate([
            notice.topAnchor.constraint(equalTo: noticeWrap.topAnchor, constant: 8),
            notice.bottomAnchor.constraint(equalTo: noticeWrap.bottomAnchor, constant: -8),
            notice.leadingAnchor.constraint(equalTo: noticeWrap.leadingAnchor, constant: 16),
            notice.trailingAnchor.constraint(equalTo: noticeWrap.trailingAnchor, constant: -16),
        ])
        stack.addArrangedSubview(noticeWrap)

        addThemeRow()
        addSwitch("Key sounds", \.soundClicks, id: "sound")
        addSwitch("Haptic feedback", \.haptics, id: "haptics")
        addSegments("Haptic strength", ["Light", "Medium", "Heavy"], id: "hapticstrength",
                    get: { HapticStrength.allCases.firstIndex(of: $0.hapticStrength) ?? 0 },
                    set: { $0.hapticStrength = HapticStrength.allCases[$1] })
        addSwitch("Number row", \.showNumberRow, id: "numberrow")
        addSegments("Key height", ["S", "M", "L"], id: "keyheight",
                    get: { s in Self.keyHeights.enumerated().min { abs($0.element - s.keyHeightScale) < abs($1.element - s.keyHeightScale) }!.offset },
                    set: { $0.keyHeightScale = Self.keyHeights[$1] })
        addSegments("One-handed", ["Off", "Left", "Right"], id: "onehanded",
                    get: { OneHandedMode.allCases.firstIndex(of: $0.oneHanded) ?? 0 },
                    set: { $0.oneHanded = OneHandedMode.allCases[$1] })
        addSegments("Autocorrect", ["Off", "Gentle", "Strong"], id: "autocorrect",
                    get: { AutocorrectLevel.allCases.firstIndex(of: $0.autocorrect) ?? 1 },
                    set: { $0.autocorrect = AutocorrectLevel.allCases[$1] })
        addSwitch("Suggestions", \.showSuggestions, id: "suggestions")
        addSwitch("Glide typing", \.glideTyping, id: "glide")
        addSwitch("Auto-capitalisation", \.autoCapitalize, id: "autocaps")
        addSwitch("Double-space for period", \.doubleSpacePeriod, id: "doublespace")
        addSwitch("Key previews", \.keyPopups, id: "popups")
        addSwitch("Long-press for accents", \.longPressAccents, id: "accents")
        addSwitch("Space-bar cursor control", \.spaceTrackpad, id: "trackpad")
        addSwitch("Learn from my typing", \.learnFromTyping, id: "learn")
        apply(theme: .light)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Rows

    private func row(title: String, control: UIView) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 16)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        labels.append(label)
        let row = UIView()
        let separator = UIView()
        separators.append(separator)
        for v in [label, control, separator] { v.translatesAutoresizingMaskIntoConstraints = false; row.addSubview(v) }
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -12),
            control.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            separator.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            separator.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
        ])
        return row
    }

    private func addSwitch(_ title: String, _ keyPath: WritableKeyPath<KeyboardSettings, Bool>, id: String) {
        let sw = UISwitch()
        sw.accessibilityIdentifier = "ob-set-\(id)"
        sw.accessibilityLabel = title
        sw.addTarget(self, action: #selector(switchChanged(_:)), for: .valueChanged)
        switches.append((sw, keyPath))
        stack.addArrangedSubview(row(title: title, control: sw))
    }

    private func addSegments(_ title: String, _ items: [String], id: String,
                             get: @escaping (KeyboardSettings) -> Int, set: @escaping (inout KeyboardSettings, Int) -> Void) {
        let seg = UISegmentedControl(items: items)
        seg.accessibilityIdentifier = "ob-set-\(id)"
        seg.accessibilityLabel = title
        seg.addTarget(self, action: #selector(segmentChanged(_:)), for: .valueChanged)
        seg.widthAnchor.constraint(equalToConstant: CGFloat(items.count) * 64).isActive = true
        segments.append((seg, get, set))
        stack.addArrangedSubview(row(title: title, control: seg))
    }

    private func addThemeRow() {
        let swatches = UIStackView()
        swatches.axis = .horizontal
        swatches.spacing = 10
        let scroller = UIScrollView()
        scroller.showsHorizontalScrollIndicator = false
        swatches.translatesAutoresizingMaskIntoConstraints = false
        scroller.addSubview(swatches)
        for id in Self.themeOptions {
            let b = UIButton(type: .custom)
            b.accessibilityIdentifier = "ob-set-theme-\(id)"
            b.accessibilityLabel = id == "auto" ? "Automatic theme" : (Theme.presets.first { $0.id == id }?.name ?? id) + " theme"
            b.layer.cornerRadius = 17
            b.clipsToBounds = true
            b.addTarget(self, action: #selector(themeTapped(_:)), for: .touchUpInside)
            NSLayoutConstraint.activate([b.widthAnchor.constraint(equalToConstant: 34), b.heightAnchor.constraint(equalToConstant: 34)])
            themeButtons.append((b, id))
            swatches.addArrangedSubview(b)
        }
        NSLayoutConstraint.activate([
            swatches.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor, constant: 7),
            swatches.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor, constant: -7),
            swatches.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor, constant: 2),
            swatches.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor, constant: -2),
            scroller.heightAnchor.constraint(equalToConstant: 48),
            scroller.widthAnchor.constraint(equalToConstant: 220),
        ])
        stack.addArrangedSubview(row(title: "Theme", control: scroller))
    }

    // MARK: - State

    func configure(settings: KeyboardSettings, theme: Theme, hasFullAccess: Bool) {
        self.settings = settings
        notice.superview?.isHidden = hasFullAccess
        for (sw, kp) in switches { sw.isOn = settings[keyPath: kp] }
        for (seg, get, _) in segments { seg.selectedSegmentIndex = get(settings) }
        apply(theme: theme)
    }

    func apply(theme: Theme) {
        self.theme = theme
        backgroundColor = theme.background.uiColor
        bottomBar.apply(theme: theme)
        let text = theme.text.uiColor
        notice.textColor = text.withAlphaComponent(0.7)
        labels.forEach { $0.textColor = text }
        separators.forEach { $0.backgroundColor = text.withAlphaComponent(0.1) }
        for (sw, _) in switches { sw.onTintColor = theme.accent.uiColor }
        for (seg, _, _) in segments {
            seg.selectedSegmentTintColor = theme.key.uiColor
            seg.backgroundColor = theme.specialKey.uiColor.withAlphaComponent(0.6)
            seg.setTitleTextAttributes([.foregroundColor: text, .font: UIFont.systemFont(ofSize: 13, weight: .medium)], for: .normal)
            seg.setTitleTextAttributes([.foregroundColor: text, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)], for: .selected)
        }
        for (b, id) in themeButtons {
            let selected = id == settings.themeID
            if id == "auto" {
                b.backgroundColor = theme.key.uiColor
                b.setImage(UIImage(systemName: "circle.lefthalf.filled",
                                   withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)), for: .normal)
                b.tintColor = text
            } else if let preset = Theme.presets.first(where: { $0.id == id }) {
                b.backgroundColor = preset.background.uiColor
                b.setImage(Self.dot(color: preset.key.uiColor, accent: preset.accent.uiColor), for: .normal)
            }
            b.layer.borderWidth = selected ? 3 : 1
            b.layer.borderColor = (selected ? theme.accent.uiColor : text.withAlphaComponent(0.2)).cgColor
            b.accessibilityTraits = selected ? [.button, .selected] : .button
        }
    }

    /// A small key-coloured dot with an accent rim, so each swatch shows the theme's keys and accent.
    private static func dot(color: UIColor, accent: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 18, height: 18)).image { ctx in
            accent.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 18, height: 18))
            color.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 3, y: 3, width: 12, height: 12))
        }.withRenderingMode(.alwaysOriginal)
    }

    // MARK: - Actions

    @objc private func switchChanged(_ sender: UISwitch) {
        guard let kp = switches.first(where: { $0.0 === sender })?.1 else { return }
        settings[keyPath: kp] = sender.isOn
        emit()
    }

    @objc private func segmentChanged(_ sender: UISegmentedControl) {
        guard let entry = segments.first(where: { $0.0 === sender }), sender.selectedSegmentIndex >= 0 else { return }
        entry.2(&settings, sender.selectedSegmentIndex)
        emit()
    }

    @objc private func themeTapped(_ sender: UIButton) {
        guard let id = themeButtons.first(where: { $0.0 === sender })?.1 else { return }
        settings.themeID = id
        apply(theme: theme)
        emit()
    }

    @objc private func backTapped() { delegate?.quickSettingsDidTapBack(self) }

    private func emit() { delegate?.quickSettings(self, didChange: settings) }
}
