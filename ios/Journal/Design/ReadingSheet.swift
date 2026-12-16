import SwiftUI

/// A message to read (Markdown) in a sheet over the page (web:
/// components/ReadingSheet.tsx): the title along the top with a close
/// button, the message below. A renewal's carries its circle before the
/// title (`lead`); a question's has none.
///
/// Its ids start with `idPrefix`: `-sheet`, `-sheet-close` and `-message`.
struct ReadingSheet<Lead: View>: View {
    let title: String
    var subtitle: String?
    let text: String
    let idPrefix: String
    var titleFont: Font = .system(size: 19)
    let close: () -> Void
    @ViewBuilder let lead: () -> Lead

    @Environment(\.dayPalette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                lead()

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(titleFont)
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 13.5, weight: .light)).foregroundStyle(palette.soft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.soft)
                    .frame(width: 30, height: 30)
                    .background(palette.base, in: .circle)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(idPrefix)-sheet-close")
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .padding(.bottom, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }

            ScrollView {
                MessageText(text: text)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
                    .accessibilityIdentifier("\(idPrefix)-message")
            }
        }
        .frame(maxWidth: Column.width)
        .frame(maxWidth: .infinity)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(palette.surface)
        // A container, so its buttons keep their own ids.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(idPrefix)-sheet")
    }
}

extension ReadingSheet where Lead == EmptyView {
    init(title: String, subtitle: String? = nil, text: String, idPrefix: String, titleFont: Font = .system(size: 19), close: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, text: text, idPrefix: idPrefix, titleFont: titleFont, close: close) { EmptyView() }
    }
}
