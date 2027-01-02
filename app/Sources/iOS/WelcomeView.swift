import SwiftUI

/// First run: what the app does on its own, and the one thing it cannot do without a Mac.
struct WelcomeView: View {
    let model: AppModel
    private let device = UIDevice.current.model

    var body: some View {
        VStack(spacing: 0) {
            // Scrolls, so nothing is cut off on a small screen or in a large text size.
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    bars
                    Text("Type it, hear it, share it").font(Theme.serif(34))
                    point("text.bubble", "Speaks right away", "Write anything and your \(device) says it aloud. No account and nothing to set up.")
                    point("slider.horizontal.3", "Sounds the way you like", "Make it Chipmunk, Deep, Cave or Radio, then export the clip.")
                    point("lock", "Stays with you", "Your words and recordings stay on this \(device), unless you pair your own Mac.")
                }
                .padding(24)
                .padding(.top, 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            VStack(spacing: 12) {
                Button { model.finishWelcome() } label: {
                    Text("Start").fontWeight(.semibold).foregroundStyle(.white).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Text("You will hear the \(device)'s built-in voice. Speaking in your own voice needs a Mac, which you can add later in Settings.")
                    .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Link("Privacy policy", destination: privacyPolicy).font(.footnote).foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: 520)
        }
    }

    private var bars: some View {
        HStack(spacing: 6) {
            ForEach(Array([14, 30, 52, 38, 72, 46, 24, 58, 80, 42, 62, 28, 48, 20, 10].enumerated()), id: \.offset) { bar in
                Capsule().fill(Theme.accent).frame(width: 6, height: CGFloat(bar.element))
            }
        }
        .frame(height: 80)
        .accessibilityHidden(true)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

let privacyPolicy = URL(string: "https://github.com/duyet/vocula/blob/main/PRIVACY.md")!
