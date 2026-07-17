import SwiftUI

struct SettingsView: View {
    @AppStorage("readerFontSize") private var readerFontSize = 17.0
    @AppStorage("readerLineSpacing") private var readerLineSpacing = 5.0

    var body: some View {
        Form {
            HStack {
                Text(L10n.text("font_size"))
                Slider(value: $readerFontSize, in: 12...28, step: 1)
                Text("\(Int(readerFontSize)) pt")
                    .monospacedDigit().frame(width: 42, alignment: .trailing)
            }
            HStack {
                Text(L10n.text("line_spacing"))
                Slider(value: $readerLineSpacing, in: 0...16, step: 1)
                Text("\(Int(readerLineSpacing)) pt")
                    .monospacedDigit().frame(width: 42, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 8 + readerLineSpacing) {
                Text(L10n.text("font_preview"))
                Text(L10n.text("spacing_preview"))
            }
            .font(.system(size: readerFontSize))
            .lineSpacing(readerLineSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(width: 440)
    }
}
