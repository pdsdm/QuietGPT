import SwiftUI

extension KeyLanguage {
    var layoutName: String {
        switch self {
        case .english: "QWERTY"
        case .spanish: String(localized: "QWERTY with ñ")
        case .catalan: String(localized: "QWERTY with ç")
        }
    }
}

struct TypingSection: View {
    @Binding var options: KeyboardOptions
    let onLanguage: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onLanguage) {
                IconRow(symbol: "globe", title: String(localized: "Language and keys"), detail: options.language.resolved().layoutName, on: true) {
                    Text(options.language.title)
                        .font(QuietGPTFont.body)
                        .foregroundStyle(palette.text2)
                }
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            Hairline()
            toggle(String(localized: "Auto capitals"), symbol: "textformat", isOn: $options.autoCapitalize)
            Hairline()
            toggle(String(localized: "Double space adds a period"), symbol: "space", isOn: $options.periodShortcut)
            Hairline()
            toggle(String(localized: "Ask in the panel"), symbol: "text.bubble", isOn: $options.showsAsk)
            if options.showsAsk {
                Hairline()
                toggle(String(localized: "Ask above the keys"), symbol: "keyboard", isOn: askAbove)
            }
        }
        .animation(Motion.quick, value: options.showsAsk)
    }

    private var askAbove: Binding<Bool> {
        Binding {
            options.topRow.contains(KeyboardOptions.topRowAsk)
        } set: { isOn in
            options.topRow.removeAll { $0 == KeyboardOptions.topRowAsk }
            if isOn {
                options.topRow.append(KeyboardOptions.topRowAsk)
            }
        }
    }

    private func toggle(_ title: String, symbol: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 14) {
                IconDisc(symbol: symbol, on: isOn.wrappedValue)
                RowText(title: title)
            }
        }
        .toggleStyle(MetalToggleStyle())
        .padding(.vertical, 6)
        .frame(minHeight: 68)
    }
}

struct LanguageSheet: View {
    let selection: KeyboardLanguage
    let onPick: (KeyboardLanguage) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Language and keys")
                    .font(QuietGPTFont.title)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 14)
                ForEach(KeyboardLanguage.allCases) { language in
                    row(language)
                    if language != KeyboardLanguage.allCases.last {
                        Hairline()
                    }
                }
            }
            .padding(EdgeInsets(top: 28, leading: 20, bottom: 24, trailing: 20))
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func row(_ language: KeyboardLanguage) -> some View {
        let selected = language == selection
        return Button {
            Haptics.tick()
            onPick(language)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                miniature(language.resolved())
                RowText(title: language.title, detail: language == .automatic ? String(localized: "Same as your iPhone") : language.resolved().layoutName)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(palette.text)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 84)
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func miniature(_ language: KeyLanguage) -> some View {
        let style = KeyStyle.current(scheme)
        return VStack(spacing: 3) {
            ForEach(Array(language.letterRows.enumerated()), id: \.offset) { _, letters in
                HStack(spacing: 2) {
                    ForEach(letters, id: \.self) { letter in
                        if letter == language.extraKey {
                            Text(letter)
                                .font(BrandFont.font(size: 10, weight: .semibold))
                                .foregroundStyle(palette.background)
                                .frame(width: 14, height: 12)
                                .background(palette.text, in: .rect(cornerRadius: 2))
                        } else {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(style.key).opacity(0.75))
                                .frame(width: 7.4, height: 12)
                        }
                    }
                }
            }
        }
        .frame(width: 104)
        .padding(.vertical, 7)
        .background(Color(style.background), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }
}
