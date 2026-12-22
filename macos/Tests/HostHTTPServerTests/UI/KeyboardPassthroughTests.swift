import AppKit
import Carbon
import XCTest
@testable import TailRemote

final class KeyboardPassthroughTests: XCTestCase {
    @MainActor
    func testFooterToggleAndLanguage() throws {
        _ = NSApplication.shared
        let original = KeyboardViewer.enabled
        let language = AppLanguage.shared
        let previous = language.overrideCode
        defer {
            KeyboardViewer.enabled = original
            language.overrideCode = previous
        }
        language.overrideCode = "en"
        let unlock = NSButton()
        let footer = KeyboardPassthroughButton.footer(NSStackView(), unlock)
        let row = try XCTUnwrap(footer.arrangedSubviews.first as? NSStackView)
        let button = try XCTUnwrap(row.arrangedSubviews.compactMap { $0 as? KeyboardPassthroughButton }.first)
        XCTAssertTrue(row.arrangedSubviews.last === unlock)
        XCTAssertEqual(button.title, "Keyboard Passthrough")
        button.performClick(nil)
        XCTAssertEqual(KeyboardViewer.enabled, !original)
        language.overrideCode = "ko"
        XCTAssertEqual(button.title, "키보드 전달")
        XCTAssertTrue(button.toolTip?.contains("⌃⌥Esc") == true)
        button.performClick(nil)
        XCTAssertEqual(KeyboardViewer.enabled, original)
    }

    func testOnlyControlOptionEscapeReleasesCapture() {
        for mask in 0..<16 {
            let flags = NSEvent.ModifierFlags(rawValue: UInt(mask << 17))
            XCTAssertEqual(KeyboardViewer.isExit(UInt16(kVK_Escape), flags), mask == 6)
            XCTAssertFalse(KeyboardViewer.isExit(UInt16(kVK_Space), flags))
        }
    }
}
