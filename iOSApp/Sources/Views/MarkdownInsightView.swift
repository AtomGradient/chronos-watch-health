// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

#if os(iOS)
import SwiftUI

/* MARK: - Native Block + Inline Markdown Renderer (Streaming-Safe) */

struct MarkdownInsightView: View {
    let markdown: String

    fileprivate enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case paragraph(id: Int, text: String)
        case listItem(id: Int, marker: String, indent: CGFloat, text: String)
        case quote(id: Int, text: String)
        case codeBlock(id: Int, code: String)
        case table(id: Int, headers: [String], rows: [[String]])
        case rule(id: Int)

        var id: Int {
            switch self {
            case .heading(let i, _, _),
                 .paragraph(let i, _),
                 .listItem(let i, _, _, _),
                 .quote(let i, _),
                 .codeBlock(let i, _),
                 .table(let i, _, _),
                 .rule(let i):
                return i
            }
        }
    }

    var body: some View {
        let blocks = Self.parseBlocks(markdown)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(blocks) { block in
                renderBlock(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func renderBlock(_ block: Block) -> some View {
        switch block {
        case .heading(_, let level, let text):
            if level <= 2 {
                Text(Self.inlineAttributed(text))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(PulseTheme.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            } else {
                Text(Self.inlineAttributed(text))
                    .font(.headline)
                    .foregroundStyle(PulseTheme.accentSage)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }

        case .paragraph(_, let text):
            Text(Self.inlineAttributed(text))
                .font(.body)
                .lineSpacing(6)
                .foregroundStyle(PulseTheme.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

        case .listItem(_, let marker, let indent, let text):
            HStack(alignment: marker == "•" ? .top : .firstTextBaseline, spacing: 8) {
                if marker == "•" {
                    Circle()
                        .fill(PulseTheme.accentSage)
                        .frame(width: 6, height: 6)
                        .padding(.top, 8)
                } else {
                    Text(marker)
                        .font(.body.monospacedDigit().weight(.medium))
                        .foregroundStyle(PulseTheme.accentSage)
                }
                Text(Self.inlineAttributed(text))
                    .font(.body)
                    .lineSpacing(5)
                    .foregroundStyle(PulseTheme.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, indent)
            .padding(.vertical, 1)

        case .quote(_, let text):
            Text(Self.inlineAttributed(text))
                .font(.body)
                .lineSpacing(5)
                .foregroundStyle(PulseTheme.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    PulseTheme.quoteNoteBackground,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(PulseTheme.careAmber)
                        .frame(width: 3)
                        .padding(.vertical, 6)
                }

        case .codeBlock(_, let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.footnote.monospaced())
                    .foregroundStyle(PulseTheme.inkPrimary)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                PulseTheme.bgCanvas,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )

        case .table(_, let headers, let rows):
            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
                    if !headers.isEmpty {
                        GridRow {
                            ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                                Text(Self.inlineAttributed(h))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(PulseTheme.inkSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: 168, alignment: .leading)
                            }
                        }
                        Rectangle()
                            .fill(PulseTheme.hairline)
                            .frame(height: 1)
                    }
                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(Self.inlineAttributed(cell))
                                    .font(.footnote)
                                    .foregroundStyle(PulseTheme.inkPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: 168, alignment: .leading)
                            }
                        }
                        if rIdx + 1 < rows.count {
                            Rectangle()
                                .fill(PulseTheme.hairline)
                                .frame(height: 1)
                        }
                    }
                }
                .padding(12)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(
                PulseTheme.bgCanvas,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )

        case .rule:
            Rectangle()
                .fill(PulseTheme.hairline)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private static func inlineAttributed(_ raw: String) -> AttributedString {
        let opts = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if var parsed = try? AttributedString(markdown: raw, options: opts) {
            let runsSnapshot = Array(parsed.runs)
            for run in runsSnapshot {
                if let intent = run.inlinePresentationIntent,
                   intent.contains(.stronglyEmphasized) {
                    parsed[run.range].foregroundColor = PulseTheme.accentSage
                }
            }
            return parsed
        }
        return AttributedString(raw)
    }

    private static func parseBlocks(_ source: String) -> [Block] {
        let lines = source.components(separatedBy: "\n")
        var blocks: [Block] = []
        var nextID = 0
        var idx = 0
        var paraAcc: [String] = []

        func flushParagraph() {
            guard !paraAcc.isEmpty else { return }
            let joined = paraAcc.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            paraAcc.removeAll(keepingCapacity: true)
            if !joined.isEmpty {
                blocks.append(.paragraph(id: nextID, text: joined))
                nextID += 1
            }
        }

        while idx < lines.count {
            let rawLine = lines[idx].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                idx += 1
                continue
            }

            /* 1. Fenced code block */
            if trimmed.hasPrefix("```") {
                flushParagraph()
                idx += 1
                var codeLines: [String] = []
                while idx < lines.count {
                    let cl = lines[idx].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                    if cl.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        idx += 1
                        break
                    }
                    codeLines.append(cl)
                    idx += 1
                }
                blocks.append(.codeBlock(id: nextID, code: codeLines.joined(separator: "\n")))
                nextID += 1
                continue
            }

            /* 2. Horizontal rule */
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.rule(id: nextID))
                nextID += 1
                idx += 1
                continue
            }

            /* 3. Heading (# .. ####) */
            if let (lvl, title) = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(id: nextID, level: lvl, text: title))
                nextID += 1
                idx += 1
                continue
            }

            /* 4. GFM Table */
            if trimmed.hasPrefix("|") && trimmed.count > 2 {
                flushParagraph()
                var tableLines: [String] = []
                while idx < lines.count {
                    let tl = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                    if tl.hasPrefix("|") {
                        tableLines.append(tl)
                        idx += 1
                    } else {
                        break
                    }
                }
                let parsedRows = tableLines.map(parseTableCells).filter { !$0.isEmpty }
                let contentRows = parsedRows.filter { !isTableSeparatorRow($0) }
                if let first = contentRows.first {
                    let bodyRows = Array(contentRows.dropFirst())
                    blocks.append(.table(id: nextID, headers: first, rows: bodyRows))
                    nextID += 1
                }
                continue
            }

            /* 5. Blockquote */
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var qLines: [String] = []
                while idx < lines.count {
                    let ql = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                    if ql.hasPrefix(">") {
                        let body = String(ql.dropFirst()).trimmingCharacters(in: .whitespaces)
                        qLines.append(body)
                        idx += 1
                    } else {
                        break
                    }
                }
                blocks.append(.quote(id: nextID, text: qLines.joined(separator: "\n")))
                nextID += 1
                continue
            }

            /* 6. Unordered or ordered list item */
            if let (marker, indent, itemText) = parseListItem(rawLine) {
                flushParagraph()
                blocks.append(.listItem(id: nextID, marker: marker, indent: indent, text: itemText))
                nextID += 1
                idx += 1
                continue
            }

            paraAcc.append(rawLine)
            idx += 1
        }

        flushParagraph()
        return blocks
    }

    private static func parseHeading(_ trimmed: String) -> (Int, String)? {
        var hashes = 0
        for ch in trimmed {
            if ch == "#" { hashes += 1 } else { break }
        }
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : (hashes, title)
    }

    private static func parseListItem(_ rawLine: String) -> (String, CGFloat, String)? {
        var leadingSpaces = 0
        for ch in rawLine {
            if ch == " " { leadingSpaces += 1 }
            else if ch == "\t" { leadingSpaces += 2 }
            else { break }
        }
        let indent = CGFloat(min(leadingSpaces, 8)) * 3.0
        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

        for prefix in ["- ", "* ", "• "] {
            if trimmed.hasPrefix(prefix) {
                let body = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty { return ("•", indent, body) }
            }
        }

        var digits = ""
        var cursor = trimmed.startIndex
        while cursor < trimmed.endIndex, trimmed[cursor].isNumber, digits.count < 4 {
            digits.append(trimmed[cursor])
            cursor = trimmed.index(after: cursor)
        }
        if !digits.isEmpty, cursor < trimmed.endIndex {
            let sep = trimmed[cursor]
            let afterSep = trimmed.index(after: cursor)
            if (sep == "." || sep == ")"), afterSep < trimmed.endIndex, trimmed[afterSep] == " " {
                let body = String(trimmed[trimmed.index(after: afterSep)...]).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty {
                    return ("\(digits).", indent, body)
                }
            }
        }
        return nil
    }

    private static func parseTableCells(_ rowLine: String) -> [String] {
        var inner = rowLine
        if inner.hasPrefix("|") { inner = String(inner.dropFirst()) }
        if inner.hasSuffix("|") { inner = String(inner.dropLast()) }
        return inner.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isTableSeparatorRow(_ cells: [String]) -> Bool {
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            !cell.isEmpty && cell.allSatisfy { $0 == "-" || $0 == ":" || $0 == " " }
        }
    }
}
#endif
