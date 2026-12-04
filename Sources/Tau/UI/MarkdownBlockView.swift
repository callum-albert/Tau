import SwiftUI
import AppKit
import WebKit

/// Native block-level Markdown + code + math/CJK-friendly renderer.
/// Handles headings, lists, blockquotes, horizontal rules, tables, fenced code blocks,
/// inline code pills, and common LaTeX math symbols without WebView overhead.
struct MarkdownBlockView: View {
    let text: String
    var fontSize: CGFloat = 14

    private var blocks: [MDBlock] {
        MDBlockCache.blocks(for: text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                switch block.kind {
                case .heading(let level, let content):
                    InlineMarkdownText(content: content, fontSize: headingSize(level), weight: .semibold)
                        .padding(.top, level <= 2 ? 6 : 2)

                case .paragraph(let content):
                    InlineMarkdownText(content: content, fontSize: fontSize)

                case .bulletList(let items):
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•")
                                    .font(.system(size: fontSize, weight: .bold))
                                    .foregroundStyle(.secondary)
                                InlineMarkdownText(content: item, fontSize: fontSize)
                            }
                            .padding(.leading, 4)
                        }
                    }

                case .orderedList(let items):
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(item.number).")
                                    .font(.system(size: fontSize, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .frame(minWidth: 18, alignment: .trailing)
                                InlineMarkdownText(content: item.text, fontSize: fontSize)
                            }
                            .padding(.leading, 2)
                        }
                    }

                case .blockquote(let content):
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(TauTheme.Colors.accent.opacity(0.6))
                            .frame(width: 3)
                        InlineMarkdownText(content: content, fontSize: fontSize, color: .secondary)
                    }
                    .padding(.vertical, 2)

                case .mathBlock(let formula):
                    KaTeXMathBlockView(formula: formula, fontSize: fontSize + 1)

                case .table(let headers, let rows):
                    MarkdownTableView(headers: headers, rows: rows, fontSize: max(12, fontSize - 1))

                case .divider:
                    Divider()
                        .padding(.vertical, 4)

                case .code(let language, let code):
                    CodeBlockCard(language: language, code: code, fontSize: max(11, fontSize - 1.5))
                }
            }
        }
        .textSelection(.enabled)
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return fontSize + 6
        case 2: return fontSize + 3.5
        case 3: return fontSize + 1.5
        default: return fontSize + 0.5
        }
    }
}

// MARK: - Inline Markdown + Code Pill + Math Normalization

private struct InlineMarkdownText: View {
    let content: String
    var fontSize: CGFloat = 14
    var weight: Font.Weight = .regular
    var color: Color = TauTheme.Colors.primaryText

    var body: some View {
        let rendered = InlineMathRenderer.render(content, fontSize: fontSize, weight: weight)
        Text(rendered)
            .font(.system(size: fontSize, weight: weight))
            .lineSpacing(5)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Table & Code Block

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]
    let fontSize: CGFloat

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                if !headers.isEmpty {
                    GridRow {
                        ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                            InlineMarkdownText(content: h, fontSize: fontSize, weight: .semibold)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(TauTheme.Colors.subtleSurface)
                        }
                    }
                    Divider()
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    GridRow {
                        ForEach(0..<max(headers.count, row.count), id: \.self) { cIdx in
                            let cell = cIdx < row.count ? row[cIdx] : ""
                            InlineMarkdownText(content: cell, fontSize: fontSize)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if rIdx < rows.count - 1 {
                        Divider()
                    }
                }
            }
            .background(TauTheme.Colors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(TauTheme.Colors.border, lineWidth: 1)
            )
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

private struct CodeBlockCard: View {
    let language: String
    let code: String
    var fontSize: CGFloat = 12.5
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false
    @State private var wrapLines = false

    private var highlightedCode: AttributedString {
        SyntaxHighlighter.highlight(code, language: language, isDark: colorScheme == .dark)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(language.isEmpty ? "code" : language.lowercased())
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    wrapLines.toggle()
                } label: {
                    Image(systemName: wrapLines ? "arrow.left.and.right.text.vertical" : "arrow.right.to.line")
                        .font(.system(size: 12))
                        .foregroundStyle(wrapLines ? TauTheme.Colors.accent : .secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(wrapLines ? "取消自动换行" : "自动换行")

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12))
                        .foregroundStyle(copied ? TauTheme.Colors.success : .secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(copied ? "已复制" : "复制代码")
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if wrapLines {
                Text(highlightedCode)
                    .font(.system(size: fontSize, design: .monospaced))
                    .lineSpacing(4)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(highlightedCode)
                        .font(.system(size: fontSize, design: .monospaced))
                        .lineSpacing(4)
                        .padding(.horizontal, 14)
                        .padding(.top, 4)
                        .padding(.bottom, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
        .background(colorScheme == .dark ? Color(nsColor: NSColor(calibratedWhite: 0.11, alpha: 1)) : TauTheme.Colors.subtleSurface.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(TauTheme.Colors.border.opacity(0.75), lineWidth: 1)
        )
    }
}

@MainActor
private enum SyntaxHighlighter {
    private static let cache: NSCache<NSString, NSAttributedString> = {
        let c = NSCache<NSString, NSAttributedString>()
        c.countLimit = 200
        return c
    }()

    private static let keywordPattern = #"\b(?:def|class|import|from|as|for|in|if|elif|else|return|while|break|continue|pass|assert|with|try|except|finally|raise|yield|lambda|async|await|and|or|not|is|func|let|var|struct|enum|protocol|extension|switch|case|default|guard|defer|public|private|internal|fileprivate|open|static|final|override|mutating|throws|rethrows|new|void|int|long|double|float|bool|boolean|char|string|const|function|export|interface|type|implements|extends|package|fn|pub|impl|trait|match|mod|use|crate|mut|SELECT|FROM|WHERE|INSERT|UPDATE|DELETE|JOIN|ON|GROUP|BY|ORDER|LIMIT)\b"#
    private static let literalPattern = #"\b(?:True|False|None|true|false|null|nil|undefined|self|this|super)\b|\b\d+(?:\.\d+)?\b"#
    private static let funcPattern = #"\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()"#
    private static let stringPattern = #"\"\"\"[\s\S]*?\"\"\"|'''[\s\S]*?'''|\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`"#
    private static let commentPattern = #"//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/"#

    static func highlight(_ code: String, language: String, isDark: Bool) -> AttributedString {
        let key = "\(isDark ? 1 : 0)|\(language)|\(code)" as NSString
        if let cached = cache.object(forKey: key) {
            return AttributedString(cached)
        }

        let baseColor = isDark
            ? NSColor(red: 0.86, green: 0.88, blue: 0.92, alpha: 1)
            : NSColor(red: 0.14, green: 0.16, blue: 0.20, alpha: 1)
        let keywordColor = isDark
            ? NSColor(red: 0.82, green: 0.56, blue: 0.90, alpha: 1)
            : NSColor(red: 0.65, green: 0.15, blue: 0.64, alpha: 1)
        let funcColor = isDark
            ? NSColor(red: 0.44, green: 0.69, blue: 0.96, alpha: 1)
            : NSColor(red: 0.18, green: 0.44, blue: 0.85, alpha: 1)
        let stringColor = isDark
            ? NSColor(red: 0.60, green: 0.78, blue: 0.52, alpha: 1)
            : NSColor(red: 0.22, green: 0.56, blue: 0.24, alpha: 1)
        let literalColor = isDark
            ? NSColor(red: 0.54, green: 0.73, blue: 0.95, alpha: 1)
            : NSColor(red: 0.72, green: 0.42, blue: 0.04, alpha: 1)
        let commentColor = isDark
            ? NSColor(red: 0.50, green: 0.54, blue: 0.60, alpha: 1)
            : NSColor(red: 0.52, green: 0.55, blue: 0.60, alpha: 1)

        let attr = NSMutableAttributedString(
            string: code,
            attributes: [.foregroundColor: baseColor]
        )
        let fullRange = NSRange(location: 0, length: (code as NSString).length)

        // Apply in priority order (later overwrites earlier so comments/strings win over keywords inside them)
        apply(funcPattern, group: 1, color: funcColor, to: attr, in: code, range: fullRange)
        apply(keywordPattern, group: 0, color: keywordColor, to: attr, in: code, range: fullRange)
        apply(literalPattern, group: 0, color: literalColor, to: attr, in: code, range: fullRange)
        apply(stringPattern, group: 0, color: stringColor, to: attr, in: code, range: fullRange)
        apply(commentPattern, group: 0, color: commentColor, to: attr, in: code, range: fullRange)

        cache.setObject(attr, forKey: key)
        return AttributedString(attr)
    }

    private static func apply(
        _ pattern: String,
        group: Int,
        color: NSColor,
        to attr: NSMutableAttributedString,
        in source: String,
        range: NSRange
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        for match in regex.matches(in: source, range: range) {
            let r = match.range(at: group)
            if r.location != NSNotFound && r.length > 0 {
                attr.addAttribute(.foregroundColor, value: color, range: r)
            }
        }
    }
}

// MARK: - Block Parser

private struct OrderedItem {
    let number: String
    let text: String
}

private struct MDBlock: Identifiable {
    enum Kind {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bulletList([String])
        case orderedList([OrderedItem])
        case blockquote(String)
        case mathBlock(String)
        case table(headers: [String], rows: [[String]])
        case divider
        case code(language: String, code: String)
    }

    let id: Int
    let kind: Kind

    static func parse(_ input: String) -> [MDBlock] {
        let lines = input.components(separatedBy: "\n")
        var blocks: [MDBlock] = []
        var idx = 0
        var i = 0

        func append(_ kind: Kind) {
            blocks.append(MDBlock(id: idx, kind: kind))
            idx += 1
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Fenced code block
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                append(.code(language: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // Display math block $$...$$ or \[...\]
            if trimmed.hasPrefix("$$") {
                if trimmed.count > 4 && trimmed.hasSuffix("$$") {
                    let inner = String(trimmed.dropFirst(2).dropLast(2))
                    append(.mathBlock(inner))
                    i += 1
                    continue
                }
                var mathLines: [String] = [String(trimmed.dropFirst(2))]
                i += 1
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasSuffix("$$") {
                        mathLines.append(String(t.dropLast(2)))
                        i += 1
                        break
                    }
                    mathLines.append(lines[i])
                    i += 1
                }
                append(.mathBlock(mathLines.joined(separator: "\n")))
                continue
            }

            if trimmed.hasPrefix("\\[") {
                if trimmed.count > 4 && trimmed.hasSuffix("\\]") {
                    let inner = String(trimmed.dropFirst(2).dropLast(2))
                    append(.mathBlock(inner))
                    i += 1
                    continue
                }
                var mathLines: [String] = [String(trimmed.dropFirst(2))]
                i += 1
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasSuffix("\\]") {
                        mathLines.append(String(t.dropLast(2)))
                        i += 1
                        break
                    }
                    mathLines.append(lines[i])
                    i += 1
                }
                append(.mathBlock(mathLines.joined(separator: "\n")))
                continue
            }

            // Horizontal rule
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                append(.divider)
                i += 1
                continue
            }

            // Heading (# to ####)
            if let (level, title) = parseHeading(trimmed) {
                append(.heading(level: level, text: title))
                i += 1
                continue
            }

            // Blockquote
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix(">") else { break }
                    let stripped = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
                    quoteLines.append(stripped)
                    i += 1
                }
                append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            // Table
            if trimmed.hasPrefix("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                let headers = parseTableRow(trimmed)
                i += 2 // skip header + separator
                var rows: [[String]] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix("|") else { break }
                    rows.append(parseTableRow(t))
                    i += 1
                }
                append(.table(headers: headers, rows: rows))
                continue
            }

            // Bullet list (- or * )
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                var items: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("- ") || t.hasPrefix("* ") {
                        items.append(String(t.dropFirst(2)))
                        i += 1
                    } else {
                        break
                    }
                }
                append(.bulletList(items))
                continue
            }

            // Ordered list (1. ...)
            if let first = parseOrderedItem(trimmed) {
                var items: [OrderedItem] = [first]
                i += 1
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if let next = parseOrderedItem(t) {
                        items.append(next)
                        i += 1
                    } else {
                        break
                    }
                }
                append(.orderedList(items))
                continue
            }

            // Paragraph (collect consecutive plain lines)
            var paraLines: [String] = []
            while i < lines.count {
                let t = lines[i].trimmingCharacters(in: .whitespaces)
                if t.isEmpty
                    || t.hasPrefix("```")
                    || t.hasPrefix("$$")
                    || t.hasPrefix("\\[")
                    || t == "---" || t == "***" || t == "___"
                    || parseHeading(t) != nil
                    || t.hasPrefix(">")
                    || t.hasPrefix("- ") || t.hasPrefix("* ")
                    || parseOrderedItem(t) != nil {
                    break
                }
                if t.hasPrefix("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                    break
                }
                paraLines.append(lines[i])
                i += 1
            }
            let joined = paraLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                append(.paragraph(joined))
            }
        }

        return blocks
    }

    private static func parseHeading(_ trimmed: String) -> (Int, String)? {
        var count = 0
        for ch in trimmed {
            if ch == "#" { count += 1 } else { break }
        }
        guard count >= 1 && count <= 6 else { return nil }
        let rest = trimmed.dropFirst(count)
        guard rest.first == " " else { return nil }
        return (count, String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
    }

    private static func parseOrderedItem(_ trimmed: String) -> OrderedItem? {
        guard let dotIdx = trimmed.firstIndex(of: ".") else { return nil }
        let numPart = trimmed[..<dotIdx]
        guard !numPart.isEmpty, numPart.allSatisfy(\.isNumber) else { return nil }
        let afterDot = trimmed.index(after: dotIdx)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return nil }
        let text = String(trimmed[trimmed.index(after: afterDot)...])
        return OrderedItem(number: String(numPart), text: text)
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("|") && t.contains("-") && t.allSatisfy { "|:- ".contains($0) }
    }

    private static func parseTableRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

// MARK: - Block Parse & KaTeX Height Caches

@MainActor
private enum MDBlockCache {
    private static let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 256
        return c
    }()

    private final class Box: NSObject {
        let blocks: [MDBlock]
        init(_ blocks: [MDBlock]) { self.blocks = blocks }
    }

    static func blocks(for text: String) -> [MDBlock] {
        let key = text as NSString
        if let hit = cache.object(forKey: key) {
            return hit.blocks
        }
        let parsed = MDBlock.parse(text)
        cache.setObject(Box(parsed), forKey: key)
        return parsed
    }
}

@MainActor
private enum KaTeXHeightCache {
    static var heights: [String: CGFloat] = [:]
}

@MainActor
private enum KaTeXImageCache {
    static var images: [String: NSImage] = [:]
}

private final class NonScrollingWKWebView: WKWebView {
    override var acceptsFirstResponder: Bool { false }

    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

// MARK: - KaTeX Block Math View + Inline LaTeX Formatter

private struct KaTeXMathBlockView: View {
    let formula: String
    let fontSize: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @State private var measuredHeight: CGFloat
    @State private var isReady = false
    @State private var snapshotImage: NSImage?

    init(formula: String, fontSize: CGFloat) {
        self.formula = formula
        self.fontSize = fontSize
        let key = "\(formula)|\(fontSize)"
        _measuredHeight = State(initialValue: KaTeXHeightCache.heights[key] ?? 44)
    }

    private static var katexDirectory: URL? {
        if let res = Bundle.main.resourceURL?.appendingPathComponent("katex", isDirectory: true),
           FileManager.default.fileExists(atPath: res.appendingPathComponent("katex.min.js").path) {
            return res
        }
        return nil
    }

    private var cacheKey: String {
        "\(formula)|\(fontSize)|\(colorScheme == .dark ? 1 : 0)"
    }

    var body: some View {
        let cached = snapshotImage ?? KaTeXImageCache.images[cacheKey]
        Group {
            if let img = cached {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: measuredHeight)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if let katexDir = Self.katexDirectory {
                ZStack {
                    if !isReady {
                        Text(MathFormatter.format(formula))
                            .font(.system(size: fontSize, design: .serif))
                            .foregroundStyle(TauTheme.Colors.primaryText.opacity(0.85))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }

                    KaTeXWebView(
                        formula: formula,
                        fontSize: fontSize,
                        isDark: colorScheme == .dark,
                        katexDirectory: katexDir,
                        measuredHeight: $measuredHeight,
                        isReady: $isReady,
                        onSnapshot: { img in
                            KaTeXImageCache.images[cacheKey] = img
                            snapshotImage = img
                        }
                    )
                    .opacity(isReady ? 1 : 0)
                }
                .frame(height: max(32, measuredHeight))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(MathFormatter.format(formula))
                        .font(.system(size: fontSize, design: .serif))
                        .foregroundStyle(TauTheme.Colors.primaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct KaTeXWebView: NSViewRepresentable {
    let formula: String
    let fontSize: CGFloat
    let isDark: Bool
    let katexDirectory: URL
    @Binding var measuredHeight: CGFloat
    @Binding var isReady: Bool
    var onSnapshot: ((NSImage) -> Void)? = nil

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: KaTeXWebView
        var lastSignature: String = ""
        var didSnapshot = false

        init(parent: KaTeXWebView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "katexHeight",
                  let height = message.body as? Double,
                  height > 10 else { return }
            let rounded = ceil(CGFloat(height))
            let cacheKey = "\(parent.formula)|\(parent.fontSize)"
            KaTeXHeightCache.heights[cacheKey] = rounded
            DispatchQueue.main.async {
                if abs(self.parent.measuredHeight - rounded) > 1 {
                    self.parent.measuredHeight = rounded
                }
                if !self.parent.isReady {
                    self.parent.isReady = true
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if !self.parent.isReady {
                    self.parent.isReady = true
                }
                guard !self.didSnapshot, webView.bounds.width > 10, webView.bounds.height > 10 else { return }
                self.didSnapshot = true
                let config = WKSnapshotConfiguration()
                config.afterScreenUpdates = true
                webView.takeSnapshot(with: config) { image, _ in
                    if let image {
                        DispatchQueue.main.async {
                            self.parent.onSnapshot?(image)
                        }
                    }
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "katexHeight")
        let webView = NonScrollingWKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        let sig = "\(formula)|\(fontSize)|\(isDark)"
        guard context.coordinator.lastSignature != sig else { return }
        context.coordinator.lastSignature = sig

        let escapedJSON = (try? String(data: JSONEncoder().encode(formula), encoding: .utf8)) ?? "\"\""
        let textColor = isDark ? "#F0F1F5" : "#1D2129"
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <link rel="stylesheet" href="katex.min.css">
        <script src="katex.min.js"></script>
        <style>
          html, body {
            margin: 0;
            padding: 0;
            background: transparent;
            color: \(textColor);
            font-size: \(fontSize)px;
            overflow-x: auto;
            overflow-y: hidden;
          }
          #math {
            display: flex;
            justify-content: center;
            align-items: center;
            padding: 6px 8px;
            min-height: 24px;
          }
          .katex-display {
            margin: 0 !important;
          }
        </style>
        </head>
        <body>
        <div id="math"></div>
        <script>
          (function() {
            const el = document.getElementById('math');
            const tex = \(escapedJSON);
            try {
              katex.render(tex, el, { displayMode: true, throwOnError: false, strict: false });
            } catch (e) {
              el.textContent = tex;
            }
            const report = () => {
              const h = Math.max(el.scrollHeight, document.body.scrollHeight);
              window.webkit.messageHandlers.katexHeight.postMessage(h);
            };
            report();
            if (typeof ResizeObserver !== 'undefined') {
              new ResizeObserver(report).observe(el);
            }
            setTimeout(report, 60);
          })();
        </script>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: katexDirectory)
    }
}

private enum MathFormatter {
    private static let replacements: [(String, String)] = [
        ("\\zeta", "ζ"), ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
        ("\\epsilon", "ε"), ("\\varepsilon", "ε"), ("\\theta", "θ"), ("\\vartheta", "ϑ"),
        ("\\lambda", "λ"), ("\\mu", "μ"), ("\\nu", "ν"), ("\\xi", "ξ"), ("\\pi", "π"),
        ("\\rho", "ρ"), ("\\sigma", "σ"), ("\\tau", "τ"), ("\\phi", "φ"), ("\\varphi", "φ"),
        ("\\chi", "χ"), ("\\psi", "ψ"), ("\\omega", "ω"), ("\\eta", "η"), ("\\kappa", "κ"),
        ("\\Gamma", "Γ"), ("\\Delta", "Δ"), ("\\Theta", "Θ"), ("\\Lambda", "Λ"),
        ("\\Xi", "Ξ"), ("\\Pi", "Π"), ("\\Sigma", "Σ"), ("\\Phi", "Φ"),
        ("\\Psi", "Ψ"), ("\\Omega", "Ω"),
        ("\\sum", "∑"), ("\\prod", "∏"), ("\\int", "∫"), ("\\oint", "∮"), ("\\infty", "∞"),
        ("\\partial", "∂"), ("\\nabla", "∇"), ("\\sqrt", "√"),
        ("\\approx", "≈"), ("\\neq", "≠"), ("\\ne", "≠"), ("\\leq", "≤"), ("\\le", "≤"),
        ("\\geq", "≥"), ("\\ge", "≥"), ("\\equiv", "≡"), ("\\sim", "∼"), ("\\propto", "∝"),
        ("\\pm", "±"), ("\\mp", "∓"), ("\\times", "×"), ("\\cdot", "·"), ("\\div", "÷"),
        ("\\rightarrow", "→"), ("\\to", "→"), ("\\leftarrow", "←"), ("\\leftrightarrow", "↔"),
        ("\\Rightarrow", "⇒"), ("\\implies", "⇒"), ("\\Leftarrow", "⇐"), ("\\Leftrightarrow", "⇔"), ("\\iff", "⇔"),
        ("\\mapsto", "↦"),
        ("\\in", "∈"), ("\\notin", "∉"), ("\\subset", "⊂"), ("\\subseteq", "⊆"),
        ("\\cup", "∪"), ("\\cap", "∩"), ("\\emptyset", "∅"), ("\\forall", "∀"), ("\\exists", "∃"),
        ("\\cdots", "⋯"), ("\\ldots", "…"), ("\\dots", "…"), ("\\vdots", "⋮"), ("\\ddots", "⋱"),
        ("\\ell", "ℓ"), ("\\hbar", "ℏ"), ("\\Re", "ℜ"), ("\\Im", "ℑ"), ("\\aleph", "ℵ"),
        ("\\angle", "∠"), ("\\perp", "⊥"), ("\\parallel", "∥"), ("\\cong", "≅"), ("\\simeq", "≃"),
        ("\\setminus", "∖"), ("\\otimes", "⊗"), ("\\oplus", "⊕"), ("\\circ", "∘"), ("\\star", "⋆"),
        ("\\langle", "⟨"), ("\\rangle", "⟩"), ("\\lceil", "⌈"), ("\\rceil", "⌉"), ("\\lfloor", "⌊"), ("\\rfloor", "⌋"),
        ("\\quad", " "), ("\\qquad", "  "), ("\\,", " "), ("\\;", " "), ("\\!", ""), ("\\ ", " ")
    ]

    private static let blackboard: [String: String] = [
        "R": "ℝ", "N": "ℕ", "Z": "ℤ", "Q": "ℚ", "C": "ℂ", "P": "ℙ", "E": "𝔼"
    ]

    private static let superscripts: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
        "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾",
        "n": "ⁿ", "i": "ⁱ"
    ]

    private static let subscripts: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
        "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎",
        "a": "ₐ", "e": "ₑ", "o": "ₒ", "x": "ₓ", "i": "ᵢ",
        "j": "ⱼ", "k": "ₖ", "n": "ₙ", "m": "ₘ", "p": "ₚ", "s": "ₛ", "t": "ₜ"
    ]

    static func formatKeepingScripts(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for (letter, symbol) in blackboard {
            s = s.replacingOccurrences(of: "\\mathbb{\(letter)}", with: symbol)
        }
        for cmd in ["\\text{", "\\mathrm{", "\\mathbf{", "\\mathit{", "\\operatorname{"] {
            s = unwrapCommand(cmd, in: s)
        }
        for cmd in ["\\frac", "\\dfrac", "\\tfrac"] {
            s = convertFractions(cmd, in: s)
        }
        for (latex, uni) in replacements.sorted(by: { $0.0.count > $1.0.count }) {
            if s.contains(latex) {
                s = s.replacingOccurrences(of: latex, with: uni)
            }
        }
        return s
    }

    static func extractBraceGroupPublic(in s: String, from start: String.Index) -> (String, String.Index)? {
        extractBraceGroup(in: s, from: start)
    }

    static func format(_ raw: String) -> String {
        var s = formatKeepingScripts(raw)

        // Convert ^{...} and _{...} to Unicode superscript/subscript when possible
        s = convertScripts(in: s)

        // Strip remaining braces around single/simple groups
        s = s.replacingOccurrences(of: "{", with: "")
        s = s.replacingOccurrences(of: "}", with: "")
        return s
    }

    static func normalizeInlineMath(_ text: String) -> String {
        guard text.contains("$") || text.contains("\\") else { return text }

        // Handle \( ... \) inline math
        var out = replaceDelimitedMath(in: text, open: "\\(", close: "\\)")

        // Handle $...$ inline math without breaking currency values like $4.11 or $0.0001
        out = replaceDollarMath(in: out)
        return out
    }

    private static func replaceDelimitedMath(in text: String, open: String, close: String) -> String {
        var result = ""
        var searchStart = text.startIndex
        while let openRange = text.range(of: open, range: searchStart..<text.endIndex) {
            result += text[searchStart..<openRange.lowerBound]
            if let closeRange = text.range(of: close, range: openRange.upperBound..<text.endIndex) {
                let inner = String(text[openRange.upperBound..<closeRange.lowerBound])
                result += format(inner)
                searchStart = closeRange.upperBound
            } else {
                result += text[openRange.lowerBound..<text.endIndex]
                return result
            }
        }
        result += text[searchStart..<text.endIndex]
        return result
    }

    private static func replaceDollarMath(in text: String) -> String {
        var result = ""
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "$" {
                let nextIdx = text.index(after: i)
                // Skip $$ or escaped or currency like "$4.11" (starts with digit and has no LaTeX/math chars before space)
                if nextIdx < text.endIndex && text[nextIdx] == "$" {
                    result.append("$")
                    i = nextIdx
                    continue
                }
                if let closeIdx = text[nextIdx...].firstIndex(of: "$") {
                    let candidate = String(text[nextIdx..<closeIdx])
                    let looksLikeCurrency = candidate.first?.isNumber == true
                        && !candidate.contains("\\")
                        && !candidate.contains("^")
                        && !candidate.contains("_")
                        && !candidate.contains("=")
                        && candidate.contains(" ")
                    if !candidate.isEmpty && !candidate.contains("\n") && !looksLikeCurrency {
                        result += format(candidate)
                        i = text.index(after: closeIdx)
                        continue
                    }
                }
            }
            result.append(text[i])
            i = text.index(after: i)
        }
        return result
    }

    private static func unwrapCommand(_ prefix: String, in input: String) -> String {
        var s = input
        while let range = s.range(of: prefix) {
            var depth = 1
            var cursor = range.upperBound
            while cursor < s.endIndex && depth > 0 {
                let ch = s[cursor]
                if ch == "{" { depth += 1 }
                else if ch == "}" { depth -= 1 }
                if depth > 0 { cursor = s.index(after: cursor) }
            }
            if depth == 0 {
                let inner = String(s[range.upperBound..<cursor])
                s.replaceSubrange(range.lowerBound...cursor, with: inner)
            } else {
                break
            }
        }
        return s
    }

    private static func convertFractions(_ cmd: String, in input: String) -> String {
        var s = input
        while let cmdRange = s.range(of: cmd) {
            var idx = cmdRange.upperBound
            while idx < s.endIndex && s[idx] == " " { idx = s.index(after: idx) }
            guard let (num, afterNum) = extractBraceGroup(in: s, from: idx) else { break }
            var idx2 = afterNum
            while idx2 < s.endIndex && s[idx2] == " " { idx2 = s.index(after: idx2) }
            guard let (den, afterDen) = extractBraceGroup(in: s, from: idx2) else { break }
            let numStr = num.count <= 2 ? num : "(\(num))"
            let denStr = den.count <= 2 ? den : "(\(den))"
            s.replaceSubrange(cmdRange.lowerBound..<afterDen, with: "\(numStr)/\(denStr)")
        }
        return s
    }

    private static func extractBraceGroup(in s: String, from start: String.Index) -> (String, String.Index)? {
        guard start < s.endIndex, s[start] == "{" else { return nil }
        var depth = 1
        var cursor = s.index(after: start)
        while cursor < s.endIndex && depth > 0 {
            if s[cursor] == "{" { depth += 1 }
            else if s[cursor] == "}" { depth -= 1 }
            if depth > 0 { cursor = s.index(after: cursor) }
        }
        guard depth == 0 else { return nil }
        let content = String(s[s.index(after: start)..<cursor])
        return (content, s.index(after: cursor))
    }

    private static func convertScripts(in input: String) -> String {
        var out = ""
        var i = input.startIndex
        while i < input.endIndex {
            let ch = input[i]
            if ch == "^" || ch == "_" {
                let isSuper = (ch == "^")
                let map = isSuper ? superscripts : subscripts
                let next = input.index(after: i)
                if next < input.endIndex {
                    if input[next] == "{", let (group, afterGroup) = extractBraceGroup(in: input, from: next) {
                        if !group.isEmpty && group.allSatisfy({ map[$0] != nil }) {
                            out.append(contentsOf: group.compactMap { map[$0] })
                            i = afterGroup
                            continue
                        }
                    } else if let mapped = map[input[next]] {
                        out.append(mapped)
                        i = input.index(after: next)
                        continue
                    }
                }
            }
            out.append(ch)
            i = input.index(after: i)
        }
        return out
    }
}

@MainActor
private enum InlineMathRenderer {
    static func render(_ raw: String, fontSize: CGFloat, weight: Font.Weight) -> AttributedString {
        // 1. Extract $...$ and \(...\) math spans into placeholders so Markdown doesn't mangle `_` or `*` inside math
        var mathSnippets: [String] = []
        let tokenized = extractInlineMath(from: raw, into: &mathSnippets)

        // 2. Parse Markdown on prose
        var attr: AttributedString
        if let parsed = try? AttributedString(
            markdown: tokenized,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            attr = parsed
        } else {
            attr = AttributedString(tokenized)
        }

        // Style inline code pills (and convert obvious math inside backticks if it contains LaTeX commands like \ell)
        for run in attr.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attr[run.range].font = .system(size: max(11.5, fontSize - 1), design: .monospaced)
                attr[run.range].backgroundColor = Color.primary.opacity(0.06)
            }
        }

        // 3. Splice rendered math AttributedStrings back into placeholders
        for (idx, tex) in mathSnippets.enumerated() {
            let token = "⟪TAU_MATH_\(idx)⟫"
            while let range = attr.range(of: token) {
                let mathAttr = formatMathAttributed(tex, fontSize: fontSize, weight: weight)
                attr.replaceSubrange(range, with: mathAttr)
            }
        }

        return attr
    }

    private static func extractInlineMath(from text: String, into snippets: inout [String]) -> String {
        guard text.contains("$") || text.contains("\\(") else { return text }
        var out = ""
        var i = text.startIndex
        var inBacktick = false

        while i < text.endIndex {
            let ch = text[i]
            if ch == "`" {
                inBacktick.toggle()
                out.append(ch)
                i = text.index(after: i)
                continue
            }
            if !inBacktick {
                // \( ... \)
                if text[i...].hasPrefix("\\("),
                   let closeRange = text.range(of: "\\)", range: text.index(i, offsetBy: 2)..<text.endIndex) {
                    let inner = String(text[text.index(i, offsetBy: 2)..<closeRange.lowerBound])
                    let idx = snippets.count
                    snippets.append(inner)
                    out += "⟪TAU_MATH_\(idx)⟫"
                    i = closeRange.upperBound
                    continue
                }
                // $ ... $
                if ch == "$" {
                    let next = text.index(after: i)
                    if next < text.endIndex && text[next] == "$" {
                        out.append("$")
                        i = next
                        continue
                    }
                    if let closeIdx = text[next...].firstIndex(of: "$") {
                        let candidate = String(text[next..<closeIdx])
                        let looksLikeCurrency = candidate.first?.isNumber == true
                            && !candidate.contains("\\")
                            && !candidate.contains("^")
                            && !candidate.contains("_")
                            && !candidate.contains("=")
                            && candidate.contains(" ")
                        if !candidate.isEmpty && !candidate.contains("\n") && !looksLikeCurrency {
                            let idx = snippets.count
                            snippets.append(candidate)
                            out += "⟪TAU_MATH_\(idx)⟫"
                            i = text.index(after: closeIdx)
                            continue
                        }
                    }
                }
            }
            out.append(ch)
            i = text.index(after: i)
        }
        return out
    }

    /// Renders inline LaTeX with real typographic superscripts/subscripts via `baselineOffset` + smaller font.
    private static func formatMathAttributed(_ raw: String, fontSize: CGFloat, weight: Font.Weight) -> AttributedString {
        // First apply symbol/fraction/text replacements without flattening ^ and _
        let pre = MathFormatter.formatKeepingScripts(raw)
        var out = AttributedString()
        let baseFont: Font = .system(size: fontSize, weight: weight, design: .serif)
        let scriptFont: Font = .system(size: max(9.5, fontSize * 0.72), weight: weight, design: .serif)

        var i = pre.startIndex
        var buffer = ""

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            var seg = AttributedString(buffer)
            seg.font = baseFont
            out.append(seg)
            buffer.removeAll()
        }

        while i < pre.endIndex {
            let ch = pre[i]
            if ch == "^" || ch == "_" {
                let isSuper = (ch == "^")
                let next = pre.index(after: i)
                if next < pre.endIndex {
                    flushBuffer()
                    let scriptContent: String
                    let after: String.Index
                    if pre[next] == "{", let (group, endIdx) = MathFormatter.extractBraceGroupPublic(in: pre, from: next) {
                        scriptContent = group.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
                        after = endIdx
                    } else {
                        scriptContent = String(pre[next])
                        after = pre.index(after: next)
                    }
                    var seg = AttributedString(scriptContent)
                    seg.font = scriptFont
                    seg.baselineOffset = isSuper ? (fontSize * 0.30) : (-fontSize * 0.22)
                    out.append(seg)
                    i = after
                    continue
                }
            }
            if ch != "{" && ch != "}" {
                buffer.append(ch)
            }
            i = pre.index(after: i)
        }
        flushBuffer()
        return out
    }
}
