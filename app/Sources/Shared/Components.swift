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
        .padding(10)
        .background(Theme.accent.opacity(0.14))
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
            Text("New voice").font(Theme.serif(20))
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
        .tint(Theme.accent)
    }
}
