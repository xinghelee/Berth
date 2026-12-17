import SwiftTerm
import SwiftUI

/// scrollback 搜索:扫描滚动缓冲全部行,匹配行可上下跳转(滚动定位)。
/// SwiftTerm 未公开高亮 API,MVP 用滚动定位到命中行;完整高亮留作后续细化。
@MainActor
@Observable
final class TerminalSearchModel {
    var query = ""
    private(set) var matches: [Int] = []   // scroll-invariant row 号
    private(set) var currentIndex = 0
    private(set) var totalScanned = 0
    private var scannedFirstRow = 0

    weak var terminalView: TerminalView?

    var statusText: String {
        if query.isEmpty { return "" }
        if matches.isEmpty { return String(localized: "无匹配") }
        return "\(currentIndex + 1) / \(matches.count)"
    }

    func update(query: String) {
        self.query = query
        recompute()
    }

    func recompute() {
        matches = []
        currentIndex = 0
        guard let terminalView, !query.isEmpty else { return }
        let needle = query.lowercased()
        let lines = terminalView.allLineTexts()
        let found = lines.filter { $0.text.lowercased().contains(needle) }.map(\.row)
        scannedFirstRow = lines.first?.row ?? 0
        totalScanned = lines.count
        matches = found
        if !matches.isEmpty {
            currentIndex = matches.count - 1 // 默认定位到最近(最下)一条
            scrollToCurrent()
        }
    }

    func next() {
        guard !matches.isEmpty else { return }
        currentIndex = (currentIndex + 1) % matches.count
        scrollToCurrent()
    }

    func previous() {
        guard !matches.isEmpty else { return }
        currentIndex = (currentIndex - 1 + matches.count) % matches.count
        scrollToCurrent()
    }

    private func scrollToCurrent() {
        guard let terminalView, matches.indices.contains(currentIndex), totalScanned > 1 else { return }
        let row = matches[currentIndex]
        let position = Double(row - scannedFirstRow) / Double(max(totalScanned - 1, 1))
        terminalView.scroll(toPosition: min(max(position, 0), 1))
    }
}

/// ⌘F 搜索条(覆盖在终端顶部)
struct TerminalSearchBar: View {
    @Bindable var model: TerminalSearchModel
    let onClose: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("在回滚缓冲中搜索", text: $model.query)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit { model.next() }
                .onChange(of: model.query) { _, newValue in
                    model.update(query: newValue)
                }
                .frame(width: 220)
            Text(model.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minWidth: 56, alignment: .leading)
            Button {
                model.previous()
            } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(model.matches.isEmpty)
            Button {
                model.next()
            } label: {
                Image(systemName: "chevron.down")
            }
            .disabled(model.matches.isEmpty)
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
            }
            .keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        )
        .padding(.top, 8)
        .onAppear { isFocused = true }
    }
}
