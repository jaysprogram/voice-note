import SwiftUI

/// Lightweight renderer for the Markdown our summaries use: headings, bullets,
/// numbered lists, task checkboxes (clickable) and inline bold/italic/code.
struct MarkdownView: View {
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(blocks) { block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for block: Block) -> some View {
        switch block.kind {
        case .heading(let level):
            Text(inline(block.text))
                .font(level == 1 ? Theme.serif(24, weight: .medium) : level == 2 ? Theme.serif(19, weight: .semibold) : .system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, block.lineIndex == firstLine ? 0 : 12)

        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("•").foregroundStyle(Theme.textSecondary)
                body(block.text)
            }
            .padding(.leading, 4)

        case .numbered(let number):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number).")
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                body(block.text)
            }
            .padding(.leading, 4)

        case .task(let done):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Button { toggleTask(at: block.lineIndex) } label: {
                    Image(systemName: done ? "checkmark.square.fill" : "square")
                        .foregroundStyle(done ? Theme.accent : Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(block.text.replacingOccurrences(of: "**", with: ""))
                .accessibilityValue(done ? "Done" : "Not done")
                .accessibilityHint("Toggles the task")
                body(block.text)
                    .strikethrough(done, color: Theme.textTertiary)
                    .opacity(done ? 0.55 : 1)
            }
            .padding(.leading, 2)

        case .paragraph:
            body(block.text)
        }
    }

    private func body(_ string: String) -> some View {
        Text(inline(string))
            .font(.system(size: 15))
            .lineSpacing(4)
            .foregroundStyle(Theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func inline(_ string: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: string, options: options)) ?? AttributedString(string)
    }

    private func toggleTask(at lineIndex: Int) {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(lineIndex) else { return }
        let line = lines[lineIndex]
        if line.contains("[ ]") {
            lines[lineIndex] = line.replacingOccurrences(of: "[ ]", with: "[x]", options: [], range: line.range(of: "[ ]"))
        } else if let range = line.range(of: "[x]", options: .caseInsensitive) {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "[ ]")
        }
        text = lines.joined(separator: "\n")
    }

    // MARK: - Parsing

    private struct Block: Identifiable {
        enum Kind {
            case heading(Int), bullet, numbered(Int), task(Bool), paragraph
        }

        let kind: Kind
        let text: String
        let lineIndex: Int
        var id: Int { lineIndex }
    }

    private var firstLine: Int? { blocks.first?.lineIndex }

    private var blocks: [Block] {
        text.components(separatedBy: "\n").enumerated().compactMap { index, raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }

            if let match = line.firstMatch(of: #/^(#{1,3})\s+(.*)$/#) {
                return Block(kind: .heading(match.1.count), text: String(match.2), lineIndex: index)
            }
            if let match = line.firstMatch(of: #/^[-*]\s+\[( |x|X)\]\s+(.*)$/#) {
                return Block(kind: .task(match.1 != " "), text: String(match.2), lineIndex: index)
            }
            if let match = line.firstMatch(of: #/^[-*•]\s+(.*)$/#) {
                return Block(kind: .bullet, text: String(match.1), lineIndex: index)
            }
            if let match = line.firstMatch(of: #/^(\d+)[.)]\s+(.*)$/#) {
                return Block(kind: .numbered(Int(match.1) ?? 1), text: String(match.2), lineIndex: index)
            }
            return Block(kind: .paragraph, text: line, lineIndex: index)
        }
    }
}
