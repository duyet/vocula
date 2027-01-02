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
    /// "Auto" or "Any language", above the others.
    var first: String?
    /// "EN" for "English".
    var short = false
    let choose: (String) -> Void

    var body: some View {
        Menu {
            if let first { item(first) }
            ForEach(languages.sorted { Language.name($0).localizedCompare(Language.name($1)) == .orderedAscending }, id: \.self) {
                item($0)
            }
        } label: {
            Tool(symbol: "globe", title: short ? selected.uppercased() : Language.name(selected), opens: true)
        }
        .toolMenu()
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

/// How the next clips should sound, for the voice models that take a direction.
struct StyleMenu: View {
    @Bindable var model: AppModel
    /// Only the symbol, in blue once there is a style.
    let short: Bool
    private let styles = ["Calm", "Cheerful", "Serious", "Whispering", "A bit slower"]

    var body: some View {
        Menu {
            Button("No style") { choose("") }
            ForEach(styles, id: \.self) { style in Button(style) { choose(style) } }
            Divider()
            Button("In your own words…") { model.writingStyle = true }
        } label: {
            Tool(symbol: "theatermasks", title: short ? nil : model.style.isEmpty || model.writingStyle ? "Style" : model.style,
                opens: true, color: model.style.isEmpty ? Theme.ink : Theme.accentText)
        }
        .toolMenu()
        .accessibilityLabel("Style: \(model.style.isEmpty ? "none" : model.style)")
    }

    private func choose(_ style: String) {
        model.style = style
        model.writingStyle = false
    }
}

/// Buttons side by side where they fit, or one under the other.
struct Actions<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }
}

extension AppModel {
    /// On an iPhone a button is as wide as the page.
    var buttonWidth: CGFloat? {
        #if os(iOS)
        return wide ? nil : .infinity
        #else
        return nil
        #endif
    }
}

extension View {
    /// What belongs together, on a surface with an outline.
    func card() -> some View {
        background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }

    /// A menu that looks as its label does, on a Mac too.
    func toolMenu() -> some View {
        #if os(macOS)
        return menuStyle(.button).buttonStyle(Press()).menuIndicator(.hidden).fixedSize()
        #else
        return fixedSize()
        #endif
    }
}

#if os(macOS)
/// How far the download that a clip waits for is. Typing goes on meanwhile.
struct DownloadNotice: View {
    let model: AppModel

    var body: some View {
        if let download = model.download {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Getting the voice model", systemImage: "arrow.down.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .symbolEffect(.pulse)
                        .fontWeight(.medium)
                    Spacer()
                    Text(String(format: "%.1f of %.1f GB", download.done, download.size)).monospacedDigit()
                        .contentTransition(.numericText())
                }
                ProgressView(value: download.done, total: max(download.size, 0.1)).progressViewStyle(.linear)
                Text(["Only this once", download.left].filter { !$0.isEmpty }.joined(separator: ", ") + ". Your clip follows by itself.")
                    .foregroundStyle(Theme.muted)
            }
            .font(.callout)
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
            .animation(Theme.move, value: download.done)
            .transition(.opacity.combined(with: .offset(y: 12)))
        }
    }
}
#endif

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

/// "iPhone", "iPad" or "Mac", for sentences about the one in hand.
@MainActor let device: String = {
    #if os(macOS)
    return "Mac"
    #else
    return UIDevice.current.model
    #endif
}()

/// The two sides of a voice: what it says, and what it was made from.
struct PagePicker: View {
    let model: AppModel

    var body: some View {
        Picker("Page", selection: Binding(get: { model.tab }, set: { if $0 == .speak { model.tab = .speak } else { model.addAudio() } })) {
            Text("Speak").tag(Tab.speak)
            Text("Recordings").tag(Tab.teach)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 220)
    }
}
