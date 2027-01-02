import SwiftUI

let privacyPolicy = URL(string: "https://github.com/duyet/vocula/blob/main/PRIVACY.md")!

struct Banner: View {
    let text: String
    let action: String
    let run: () -> Void
    var second: (title: String, run: () -> Void)?
    var symbol = "exclamationmark.triangle"

    var body: some View {
        Group {
            #if os(macOS)
            HStack { label; Spacer(); buttons.buttonStyle(Pill()) }
            #else
            VStack(alignment: .leading, spacing: 0) { label; HStack(spacing: 20) { buttons.linkStyle() } }
                .frame(maxWidth: .infinity, alignment: .leading)
            #endif
        }
        #if os(macOS)
        .padding(.leading, 14).padding([.vertical, .trailing], 8)
        .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 24).padding(.bottom, 8)
        #else
        .font(.callout)
        .padding([.horizontal, .top], 14)
        .padding(.bottom, 4)
        .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
        .padding(.top, 8)
        #endif
    }

    private var label: some View {
        Label(text, systemImage: symbol).textSelection(.enabled)
    }

    @ViewBuilder private var buttons: some View {
        Button(action, action: run)
        if let second { Button(second.title, action: second.run) }
    }
}

/// The drop-down of languages the current model can speak.
struct LanguageMenu: View {
    let languages: [String]
    let selected: String
    var offersAuto = false
    var suffix = ""
    let choose: (String) -> Void

    var body: some View {
        Menu {
            if offersAuto { item(Language.auto) }
            ForEach(languages.sorted { Language.name($0).localizedCompare(Language.name($1)) == .orderedAscending }, id: \.self) {
                item($0)
            }
        } label: {
            #if os(macOS)
            Text(Language.name(selected) + suffix)
            #else
            // iOS draws no arrow of its own, so the word alone would not read as a drop-down.
            HStack(spacing: 4) {
                Text(Language.name(selected) + suffix)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .foregroundStyle(Theme.accentText)
            #endif
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        #endif
        .fixedSize()
        .accessibilityLabel("Language: \(Language.name(selected))")
    }

    private func item(_ code: String) -> some View {
        Button {
            choose(code)
        } label: {
            if code == selected {
                Label(Language.name(code), systemImage: "checkmark")
            } else {
                Text(Language.name(code))
            }
        }
    }
}

/// Offers the one download that live words need in languages Apple cannot recognise here.
struct SpeechModelNotice: View {
    let model: AppModel

    var body: some View {
        if model.needsSpeechModel, let speech = model.speechModel {
            Group {
                switch speech.state {
                case "downloading":
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(String(format: "Downloading the speech model (%.1f GB)…", speech.gb))
                    }
                    .font(.callout).foregroundStyle(Theme.muted)
                default:
                    VStack(spacing: 6) {
                        Text(speech.error ?? "Live words for \(Language.name(model.language)) need the speech model.")
                            .font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        #if os(macOS)
                        Button(String(format: speech.state == "failed" ? "Try again (%.1f GB)" : "Download (%.1f GB)", speech.gb)) {
                            Task { await model.downloadSpeechModel() }
                        }
                        .buttonStyle(Pill())
                        #else
                        Text("Download it in Vocula on your Mac.").font(.callout).foregroundStyle(Theme.muted)
                        #endif
                    }
                }
            }
            .task { await model.watchSpeechModel() }
        }
    }
}
