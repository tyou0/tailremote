import AppKit
import Carbon
import WebKit

/// Route shortcuts only while the peer window has keyboard focus.
@MainActor
final class KeyboardViewer: NSObject, NSWindowDelegate, WKNavigationDelegate, WKDownloadDelegate {
    private static var viewers: [ObjectIdentifier: KeyboardViewer] = [:]

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "keyboardPassthrough") }
        set {
            UserDefaults.standard.set(newValue, forKey: "keyboardPassthrough")
            for viewer in viewers.values {
                if newValue { viewer.capture() } else { viewer.releaseKeys() }
            }
        }
    }

    static func open(_ url: URL) -> Bool {
        let existing = viewers.values.first {
            url.path.hasPrefix("/display/") ? ($0.web.url ?? $0.url) == url : $0.url == url
        }
        let viewer = existing ?? KeyboardViewer(url)
        viewers[ObjectIdentifier(viewer)] = viewer
        if !viewer.ready && !viewer.web.isLoading {
            viewer.web.load(URLRequest(url: url))
        }
        NSApp.activate(ignoringOtherApps: true)
        viewer.window.makeKeyAndOrderFront(nil)
        if !AXIsProcessTrusted() { _ = PlatformPermissions.request("control") }
        return existing != nil
    }

    private let url: URL
    private let web: WKWebView
    private let window: NSWindow
    private var ready = false
    private var tap: CFMachPort?
    private var hotKeys: UnsafeMutableRawPointer?

    private init(_ url: URL) {
        self.url = url
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: .zero, configuration: config)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1152, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        window.contentView = web
        web.navigationDelegate = self
    }

    nonisolated static func isExit(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> Bool {
        code == kVK_Escape && flags.intersection([.command, .control, .option, .shift]) == [.control, .option]
    }

    private func route(_ event: CGEvent) -> Bool {
        guard ready, NSApp.isActive, window.isKeyWindow, let key = NSEvent(cgEvent: event),
              let view = window.firstResponder as? NSView, view === web || view.isDescendant(of: web)
        else { return false }
        if key.type == .keyDown && Self.isExit(key.keyCode, key.modifierFlags) {
            releaseKeys()
            window.miniaturize(nil)
        } else if key.type == .keyDown {
            web.keyDown(with: key)
        } else {
            web.keyUp(with: key)
        }
        return true
    }

    private func capture() {
        guard Self.enabled, ready, window.isKeyWindow, tap == nil else { return }
        window.makeFirstResponder(web)
        let name = url.host ?? "TailRemote"
        window.title = "\(name) — Keyboard capture unavailable • Check Accessibility"
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard AXIsProcessTrusted(), let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask), callback: { _, type, event, context in
                // The event source is registered exclusively on the main run loop.
                MainActor.assumeIsolated {
                    let viewer = Unmanaged<KeyboardViewer>.fromOpaque(context!).takeUnretainedValue()
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        if let tap = viewer.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    } else if viewer.route(event) { return nil }
                    return Unmanaged.passUnretained(event)
                }
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        hotKeys = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
        window.title = "\(name) — Keyboard captured • ⌃⌥Esc to minimize"
    }

    private func releaseKeys() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        if let hotKeys { PopSymbolicHotKeyMode(hotKeys) }
        hotKeys = nil
        window.title = url.host ?? "TailRemote"
    }

    func windowDidBecomeKey(_ notification: Notification) { capture() }
    func windowDidResignKey(_ notification: Notification) { releaseKeys() }
    func windowWillClose(_ notification: Notification) {
        releaseKeys()
        Self.viewers[ObjectIdentifier(self)] = nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let next = action.request.url, next.scheme == url.scheme,
              next.host == url.host, next.port == url.port else {
            decisionHandler(.cancel)
            return
        }
        if action.shouldPerformDownload {
            decisionHandler(.download)
        } else if action.targetFrame == nil {
            decisionHandler(.cancel)
            if next.path.hasPrefix("/display/") { _ = Self.open(next) }
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    private var replacements: [WKDownload: (temp: URL, destination: URL)] = [:]

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (suggestedFilename as NSString).lastPathComponent
        panel.beginSheetModal(for: window) { [self] result in
            guard result == .OK, let destination = panel.url else { return completionHandler(nil) }
            // WebKit requires a new file even after the user confirms Replace.
            guard FileManager.default.fileExists(atPath: destination.path) else {
                return completionHandler(destination)
            }
            let temp = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            replacements[download] = (temp, destination)
            completionHandler(temp)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = replacements.removeValue(forKey: download) else { return }
        do {
            _ = try FileManager.default.replaceItemAt(file.destination, withItemAt: file.temp)
        } catch {
            NSAlert(error: error).beginSheetModal(for: window)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let file = replacements.removeValue(forKey: download) {
            try? FileManager.default.removeItem(at: file.temp)
        }
        if (error as NSError).code != NSURLErrorCancelled {
            NSAlert(error: error).beginSheetModal(for: window)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        ready = false
        releaseKeys()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        capture()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        releaseKeys()
    }
}
