import SwiftUI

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
        .frame(width: 430)
        .tint(Theme.accent)
    }
}
