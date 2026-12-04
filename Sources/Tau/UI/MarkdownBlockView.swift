import SwiftUI
import AppKit

/// Native block-level Markdown + code + math/CJK-friendly renderer.
/// Handles headings, lists, blockquotes, horizontal rules, tables, fenced code blocks,
/// inline code pills, and common LaTeX math symbols without WebView overhead.
struct MarkdownBlockView: View {
    let text: String
    var fontSize: CGFloat = 14

    private var blocks: [MDBlock] {
        MDBlock.parse(text)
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
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(MathFormatter.format(formula))
                            .font(.system(size: fontSize + 0.5, design: .serif))
                            .foregroundStyle(TauTheme.Colors.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .background(TauTheme.Colors.subtleSurface.opacity(0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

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
        let normalized = MathFormatter.normalizeInlineMath(content)
        if let attr = try? AttributedString(
            markdown: normalized,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(styledInlineAttributedString(attr))
                .font(.system(size: fontSize, weight: weight))
                .lineSpacing(5)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(normalized)
                .font(.system(size: fontSize, weight: weight))
                .lineSpacing(5)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func styledInlineAttributedString(_ input: AttributedString) -> AttributedString {
        var out = input
        for run in out.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                out[run.range].font = .system(size: max(11.5, fontSize - 1), design: .monospaced)
                out[run.range].backgroundColor = Color.primary.opacity(0.06)
            }
        }
        return out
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
    }
}

private struct CodeBlockCard: View {
    let language: String
    let code: String
    var fontSize: CGFloat = 12.5
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11))
                        Text(copied ? "已复制" : "复制")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(copied ? TauTheme.Colors.success : .secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(TauTheme.Colors.subtleSurface)

            Divider()

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(size: fontSize, design: .monospaced))
                    .foregroundStyle(TauTheme.Colors.primaryText)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(TauTheme.Colors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(TauTheme.Colors.border, lineWidth: 1)
        )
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

            // Display math block $$...$$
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

// MARK: - Lightweight LaTeX / Math Symbol Formatter

private enum MathFormatter {
    private static let replacements: [(String, String)] = [
        ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
        ("\\epsilon", "ε"), ("\\theta", "θ"), ("\\lambda", "λ"), ("\\mu", "μ"),
        ("\\pi", "π"), ("\\sigma", "σ"), ("\\tau", "τ"), ("\\phi", "φ"),
        ("\\omega", "ω"), ("\\Delta", "Δ"), ("\\Sigma", "Σ"), ("\\Omega", "Ω"),
        ("\\sum", "∑"), ("\\prod", "∏"), ("\\int", "∫"), ("\\infty", "∞"),
        ("\\partial", "∂"), ("\\nabla", "∇"), ("\\sqrt", "√"),
        ("\\approx", "≈"), ("\\neq", "≠"), ("\\leq", "≤"), ("\\geq", "≥"),
        ("\\pm", "±"), ("\\times", "×"), ("\\cdot", "·"), ("\\div", "÷"),
        ("\\rightarrow", "→"), ("\\leftarrow", "←"), ("\\Rightarrow", "⇒"),
        ("\\in", "∈"), ("\\notin", "∉"), ("\\subset", "⊂"), ("\\forall", "∀"), ("\\exists", "∃")
    ]

    static func format(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for (latex, uni) in replacements {
            s = s.replacingOccurrences(of: latex, with: uni)
        }
        return s
    }

    static func normalizeInlineMath(_ text: String) -> String {
        // Convert $...$ inline math expressions into readable Unicode math without breaking prices like $0.0001
        guard text.contains("$") || text.contains("\\") else { return text }
        var out = text
        for (latex, uni) in replacements where out.contains(latex) {
            out = out.replacingOccurrences(of: latex, with: uni)
        }
        return out
    }
}
