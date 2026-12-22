import AppKit

@MainActor
final class KeyboardPassthroughButton: NSButton {
    private static let labels: [String: (title: String, help: String)] = [
        "en": ("Keyboard Passthrough", "Forward shortcuts to the focused remote desktop. Press ⌃⌥Esc to release."),
        "zh-Hans": ("键盘直通", "将快捷键转发到当前远程桌面。按 ⌃⌥Esc 退出。"),
        "zh-Hant": ("鍵盤直通", "將快捷鍵轉送至目前的遠端桌面。按 ⌃⌥Esc 退出。"),
        "ja": ("キーボード転送", "リモート画面にショートカットを転送します。⌃⌥Esc で解除します。"),
        "ko": ("키보드 전달", "활성 원격 화면으로 단축키를 보냅니다. ⌃⌥Esc로 해제합니다."),
        "de": ("Tastatur durchreichen", "Kurzbefehle an den aktiven Remotedesktop senden. Mit ⌃⌥Esc freigeben."),
        "fr": ("Transfert du clavier", "Transférer les raccourcis au bureau distant actif. Appuyez sur ⌃⌥Esc pour libérer le clavier."),
        "es": ("Reenvío de teclado", "Enviar atajos al escritorio remoto activo. Pulsa ⌃⌥Esc para liberar el teclado."),
        "pt": ("Encaminhar teclado", "Enviar atalhos à área de trabalho remota ativa. Pressione ⌃⌥Esc para liberar o teclado."),
    ]

    static func footer(_ appSettings: NSStackView, _ remoteUnlock: NSButton) -> NSStackView {
        let button = KeyboardPassthroughButton(checkboxWithTitle: "", target: nil, action: nil)
        button.target = button
        button.action = #selector(toggle)
        button.state = KeyboardViewer.enabled ? .on : .off
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.updateLabel()
        NotificationCenter.default.addObserver(button, selector: #selector(updateLabel),
                                               name: AppLanguage.didChangeNotification, object: nil)
        let remoteSettings = HubTheme.makeStack([HubTheme.makeSpacer(), button, remoteUnlock],
                                                 orientation: .horizontal, alignment: .centerY, spacing: 12)
        return HubTheme.makeStack([remoteSettings, appSettings], orientation: .vertical, alignment: .width, spacing: 6)
    }

    @objc private func updateLabel() {
        let label = Self.labels[AppLanguage.shared.resolvedCode] ?? Self.labels["en"]!
        attributedTitle = NSAttributedString(string: label.title, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        toolTip = label.help
    }

    @objc private func toggle() {
        KeyboardViewer.enabled = state == .on
    }
}
