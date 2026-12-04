import SwiftUI
import AppKit

/// Lightweight native Markdown renderer that splits fenced code blocks from prose
/// so code gets a clean header, monospace font, horizontal scroll, and copy button,
/// while prose uses native AttributedString(markdown:) with zero WebView overhead.
struct MarkdownBlockView: View {
    let text: String
    var fontSize: CGFloat = 14

    private var segments: [MarkdownSegment] {
        MarkdownSegment.parse(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(segments) { segment in
                switch segment.kind {
                case .prose(let content):
                    ProseMarkdownText(content: content, fontSize: fontSize)
                case .code(let language, let code):
                    CodeBlockCard(language: language, code: code, fontSize: max(11, fontSize - 1.5))
                }
            }
        }
        .textSelection(.enabled)
    }
}

private struct ProseMarkdownText: View {
    let content: String
    var fontSize: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(content.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    if let attr = try? AttributedString(
                        markdown: trimmed,
                        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                    ) {
                        Text(attr)
                            .font(.system(size: fontSize))
                            .lineSpacing(4)
                            .foregroundStyle(TauTheme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(trimmed)
                            .font(.system(size: fontSize))
                            .lineSpacing(4)
                            .foregroundStyle(TauTheme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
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

private struct MarkdownSegment: Identifiable {
    enum Kind {
        case prose(String)
        case code(language: String, code: String)
    }

    let id: Int
    let kind: Kind

    static func parse(_ input: String) -> [MarkdownSegment] {
        var result: [MarkdownSegment] = []
        let lines = input.components(separatedBy: "\n")
        var inCodeBlock = false
        var codeLang = ""
        var buffer: [String] = []
        var idx = 0

        func flushProse() {
            let joined = buffer.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.isEmpty {
                result.append(MarkdownSegment(id: idx, kind: .prose(joined)))
                idx += 1
            }
            buffer.removeAll()
        }

        func flushCode() {
            let joined = buffer.joined(separator: "\n")
            result.append(MarkdownSegment(id: idx, kind: .code(language: codeLang, code: joined)))
            idx += 1
            buffer.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCodeBlock {
                    flushCode()
                    inCodeBlock = false
                    codeLang = ""
                } else {
                    flushProse()
                    inCodeBlock = true
                    codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
            } else {
                buffer.append(line)
            }
        }

        if inCodeBlock {
            flushCode()
        } else {
            flushProse()
        }

        return result
    }
}
