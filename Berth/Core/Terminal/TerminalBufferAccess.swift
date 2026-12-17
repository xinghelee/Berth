import SwiftTerm

/// SwiftTerm 1.99 起不再暴露可变的 `Terminal`(解析与渲染移出主线程,访问要持锁),
/// 读缓冲区只能走加锁拷贝的快照。这里集中封装 Berth 用到的几种读法。
///
/// 行号一律是 scroll-invariant 坐标(`absoluteRow`):随输出单调增长,回滚缓冲裁行后
/// 旧行号失效但不会被复用,适合长期记住某一行(命令标记、搜索命中)。
extension SwiftTerm.TerminalView {
    struct BufferMetrics {
        /// 仍保留的最早一行
        var firstRow: Int
        /// 最后一行之后(开区间)
        var endRow: Int
        /// 活动屏幕顶行
        var liveTopRow: Int
        /// 光标所在行
        var cursorRow: Int
        var rows: Int
        var cols: Int
    }

    /// 只取元数据,不拷贝任何行(`.rows(0..<0)` 的捕获区间是空的)
    func bufferMetrics() -> BufferMetrics? {
        guard let snapshot = terminalContentSnapshot(region: .rows(0..<0)) else { return nil }
        let screenRows = snapshot.dimensions.rows
        return BufferMetrics(
            firstRow: snapshot.capturedRange.lowerBound,
            endRow: snapshot.liveTopRow + screenRows,
            liveTopRow: snapshot.liveTopRow,
            cursorRow: snapshot.cursorRow,
            rows: screenRows,
            cols: snapshot.dimensions.cols)
    }

    /// 当前视口顶行(用户往上翻过时小于 liveTopRow)
    func viewportTopRow() -> Int? {
        terminalContentSnapshot(region: .viewport)?.capturedRange.lowerBound
    }

    /// 指定区间各行的文本(右侧裁空白);已被裁掉或尚未产生的行不在结果里
    func lineTexts(_ rows: Range<Int>) -> [(row: Int, text: String)] {
        guard let snapshot = terminalContentSnapshot(region: .rows(rows)) else { return [] }
        return snapshot.rows.map { ($0.absoluteRow, $0.text) }
    }

    /// 全部保留行的文本
    func allLineTexts() -> [(row: Int, text: String)] {
        guard let snapshot = terminalContentSnapshot(region: .all) else { return [] }
        return snapshot.rows.map { ($0.absoluteRow, $0.text) }
    }

    var bracketedPasteEnabled: Bool {
        terminalInputStateSnapshot()?.bracketedPasteMode ?? false
    }
}
