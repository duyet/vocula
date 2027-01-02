import SwiftUI

/// The first screen of the sandboxed app: start the engine, then allow its data folder.
struct SetupView: View {
    let model: AppModel
    let setup: Setup

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Connect to the engine").font(Theme.display(32))
                    Text("This version comes from TestFlight, so macOS does not let it start the speech engine or open your voices by itself.")
                        .foregroundStyle(Theme.muted)
                }
                step(1, "Start the engine", done: setup.running) {
                    if !setup.running {
                        Text("Run this in Terminal and keep that window open. It prints nothing while it works.")
                        command(Engine.startCommand)
                        Text("Not installed yet? Run this first. It needs [uv](https://docs.astral.sh/uv/).")
                            .padding(.top, 6)
                        command(Engine.installCommand)
                    }
                }
                step(2, "Allow the data folder", done: setup.folder) {
                    if !setup.folder {
                        Text("Your voices and the engine's password are in ~/Library/Application Support/Vocula. Vocula only reads this folder, and asks once.")
                        Button("Choose the folder…") { model.chooseDataFolder() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!setup.running)  // The engine creates the folder when it first runs.
                        if let problem = setup.problem { Text(problem).foregroundStyle(.red) }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 40).padding(.vertical, 60)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .task {
            // Moves on by itself once the engine answers. Loading gets its own task, because
            // success removes this view, which cancels this one.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await Task { await model.load() }.value
            }
        }
    }

    private func step(
        _ number: Int, _ title: String, done: Bool, @ViewBuilder content: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2).foregroundStyle(Theme.accent)
                .accessibilityLabel(done ? "Done" : "Step \(number)")
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.title3.weight(.semibold))
                content()
            }
        }
    }

    private func command(_ text: String) -> some View {
        HStack(alignment: .top) {
            Text(text).font(.callout.monospaced()).textSelection(.enabled)
            Spacer()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
        .padding(10)
        .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 8))
    }
}
