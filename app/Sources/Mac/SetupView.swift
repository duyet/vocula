import SwiftUI

/// The first screen of the sandboxed app, which can neither start the engine nor open its folder.
struct SetupView: View {
    let model: AppModel
    let setup: Setup

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if setup.running { folder } else { engine }
        }
        .padding(24)
        .frame(width: 540, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.line))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 8)
        .fixedSize(horizontal: false, vertical: true)
        .animation(Theme.move, value: setup.running)
        .task {
            // Moves on by itself once the engine answers. Loading gets its own task, because
            // success removes this view, which cancels this one.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await Task { await model.load() }.value
            }
        }
    }

    @ViewBuilder private var engine: some View {
        Text("Start the speech engine").font(.title2.weight(.semibold))
        Text("The TestFlight version cannot start it by itself. Run this in Terminal and keep that window open.")
            .foregroundStyle(Theme.muted)
        TerminalCommand(text: Engine.startCommand)
        Text("Not installed yet? Run this first. It needs [uv](https://docs.astral.sh/uv/).").foregroundStyle(Theme.muted)
        TerminalCommand(text: Engine.installCommand)
        if !setup.folder { Text("Then choose the Vocula data folder. Asked once.").foregroundStyle(Theme.muted) }
    }

    @ViewBuilder private var folder: some View {
        Text("Choose the Vocula data folder").font(.title2.weight(.semibold))
        Text("Your voices are in ~/Library/Application Support/Vocula. Vocula only reads this folder, and asks once.")
            .foregroundStyle(Theme.muted)
        if let problem = setup.problem { Text(problem).foregroundStyle(Theme.record) }
        Button("Choose the folder…", systemImage: "folder") { model.chooseDataFolder() }
            .buttonStyle(Pill(prominent: true))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
