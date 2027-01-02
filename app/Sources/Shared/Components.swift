import SwiftUI

struct Banner: View {
    let text: String
    let action: String
    let run: () -> Void
    var second: (title: String, run: () -> Void)?

    var body: some View {
        Group {
            #if os(macOS)
            HStack { label; Spacer(); buttons }
            #else
            VStack(alignment: .leading, spacing: 8) { label; HStack(spacing: 16) { buttons } }
                .frame(maxWidth: .infinity, alignment: .leading)
            #endif
        }
        #if os(macOS)
        .padding(10)
        .background(Theme.accent.opacity(0.14))
        #else
        .font(.callout)
        .padding(14)
        .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
        .padding(.top, 8)
        #endif
    }

    private var label: some View {
        Label(text, systemImage: "exclamationmark.triangle").textSelection(.enabled)
    }

    @ViewBuilder private var buttons: some View {
        Button(action, action: run)
        if let second { Button(second.title, action: second.run) }
    }
}

struct NewVoiceSheet: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New voice").font(Theme.display(20))
            TextField("Name, for example: My voice", text: $model.newName)
                .textFieldStyle(.roundedBorder)
            Toggle("This is my voice, or the speaker agreed to have it cloned", isOn: $model.consent)
            if let error = model.error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.creating = false }.keyboardShortcut(.cancelAction)
                Button("Create") { Task { await model.createVoice() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.consent || model.newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 430)
        #else
        .presentationDetents([.medium])
        #endif
        #if os(macOS)
        .tint(Theme.accent)
        #else
        .tint(Theme.accentText)
        #endif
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
