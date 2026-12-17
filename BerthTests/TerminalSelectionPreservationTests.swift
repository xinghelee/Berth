import AppKit
import SwiftTerm
import XCTest
@testable import Berth

/// issue #54:终端持续输出时,选区不应被与之无关的刷新清掉(SwiftTerm 1.99 上游修复的回归测试)
@MainActor
final class TerminalSelectionPreservationTests: XCTestCase {
    private func makeView() -> SwiftTerm.TerminalView {
        let view = SwiftTerm.TerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        view.feed(byteArray: Array("Select this text while the progress bar is running.\r\n\r\n".utf8)[...])
        return view
    }

    /// 三击第一行,选中整行
    private func selectFirstRow(_ view: SwiftTerm.TerminalView) {
        let event = NSEvent.mouseEvent(
            with: .leftMouseDown, location: NSPoint(x: 10, y: view.frame.height - 2),
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 3, pressure: 1)!
        view.mouseDown(with: event)
    }

    private func progress(_ i: Int) -> ArraySlice<UInt8> {
        Array(String(format: "\rDownloading packages... %3d%%", i).utf8)[...]
    }

    func testUnrelatedRedrawKeepsSelection() {
        let view = makeView()
        selectFirstRow(view)
        XCTAssertTrue(view.selectionActive)
        let selected = view.getSelection()
        XCTAssertTrue(selected?.hasPrefix("Select this text") == true)

        for i in 0...20 { view.feed(byteArray: progress(i)) }
        view.feed(byteArray: Array("\r\nmore output\r\n".utf8)[...])

        XCTAssertTrue(view.selectionActive)
        XCTAssertEqual(view.getSelection(), selected)
    }

    func testChangedSelectedTextClearsSelection() {
        let view = makeView()
        selectFirstRow(view)
        XCTAssertTrue(view.selectionActive)
        // 光标回到第一行改写被选中的内容
        view.feed(byteArray: Array("\u{1b}[1;1HOverwritten".utf8)[...])
        XCTAssertFalse(view.selectionActive)
    }

    func testAlternateScreenClearsSelection() {
        let view = makeView()
        selectFirstRow(view)
        view.feed(byteArray: Array("\u{1b}[?1049h".utf8)[...])
        XCTAssertFalse(view.selectionActive)
    }

    /// 远端开了鼠标上报时,被选中的内容变了照样清选区
    func testMouseReportingModeClearsWhenSelectedContentChanges() {
        let view = makeView()
        view.feed(byteArray: Array("\u{1b}[?1000h".utf8)[...])
        XCTAssertTrue(view.allowMouseReporting, "远端开了鼠标上报,点击要照常转发")
        view.selectAll()
        XCTAssertTrue(view.selectionActive)
        view.feed(byteArray: progress(1))
        XCTAssertFalse(view.selectionActive)
    }
}
