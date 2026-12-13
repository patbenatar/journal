import SwiftUI

/// A renewal's message, set out from its Markdown (web: lib/markdown.tsx):
/// headings (#, ##, ###), bulleted and numbered lists, > quotes and
/// paragraphs, where a single line break stays a line break (the way Notes
/// text reads). **Bold**, *italic* and links work inside any of them.
struct MessageText: View {
    let text: String

    @Environment(\.dayPalette) private var palette

    enum Block: Equatable {
        case heading(level: Int, text: String)
        case bullets([String])
        case numbered([String])
        case quote([String])
        case paragraph([String])
    }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var open = false // whether the last block takes more lines
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.replacing(/\s+$/, with: "")
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                open = false
            } else if let m = line.wholeMatch(of: /\s*(#{1,3})\s+(.*)/) {
                blocks.append(.heading(level: m.1.count, text: String(m.2)))
                open = false
            } else if let m = line.wholeMatch(of: /\s*[-*+•]\s+(.*)/) {
                if open, case .bullets(var items) = blocks.last { items.append(String(m.1)); blocks[blocks.count - 1] = .bullets(items) }
                else { blocks.append(.bullets([String(m.1)])) }
                open = true
            } else if let m = line.wholeMatch(of: /\s*\d{1,3}[.)]\s+(.*)/) {
                if open, case .numbered(var items) = blocks.last { items.append(String(m.1)); blocks[blocks.count - 1] = .numbered(items) }
                else { blocks.append(.numbered([String(m.1)])) }
                open = true
            } else if let m = line.wholeMatch(of: /\s*>\s?(.*)/) {
                if open, case .quote(var lines) = blocks.last { lines.append(String(m.1)); blocks[blocks.count - 1] = .quote(lines) }
                else { blocks.append(.quote([String(m.1)])) }
                open = true
            } else {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if open, case .paragraph(var lines) = blocks.last { lines.append(trimmed); blocks[blocks.count - 1] = .paragraph(lines) }
                else { blocks.append(.paragraph([trimmed])) }
                open = true
            }
        }
        return blocks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { index, block in
                view(block)
                    .padding(.top, isHeading(block) && index > 0 ? 10 : 0)
            }
        }
        .font(.serif(18))
        .lineSpacing(5)
        .foregroundStyle(palette.ink)
        .tint(palette.accent)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isHeading(_ block: Block) -> Bool {
        if case .heading = block { return true }
        return false
    }

    @ViewBuilder
    private func view(_ block: Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Self.inline(text))
                .font(.serif(level == 1 ? 22 : 19, weight: .medium))
                .accessibilityAddTraits(.isHeader)
        case .bullets(let items):
            list(items.map { _ in "•" }, items)
        case .numbered(let items):
            list(items.indices.map { "\($0 + 1)." }, items)
        case .quote(let lines):
            Text(Self.inline(lines.joined(separator: "\n")))
                .italic()
                .foregroundStyle(palette.soft)
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Rectangle().fill(palette.line).frame(width: 2) }
        case .paragraph(let lines):
            Text(Self.inline(lines.joined(separator: "\n")))
        }
    }

    private func list(_ markers: [String], _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(markers[i]).foregroundStyle(palette.faint).frame(minWidth: 14, alignment: .trailing)
                    Text(Self.inline(item)).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// Bold, italic and links within a line; the text as it is if it won't parse.
    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
