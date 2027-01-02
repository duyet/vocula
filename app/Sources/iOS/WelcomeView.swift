import SwiftUI

/// First run: one screen, and the one thing the app cannot do without a Mac.
struct WelcomeView: View {
    let model: AppModel
    private let device = UIDevice.current.model

    var body: some View {
        GeometryReader { space in
            // Scrolls, so nothing is cut off on a small screen or in a large text size.
            ScrollView {
                VStack(spacing: 0) {
                    ForkMark(size: min(220, space.size.height * 0.27), rings: true)
                        .frame(minHeight: max(220, space.size.height * 0.5))
                        .frame(maxWidth: .infinity)
                    VStack(spacing: 14) {
                        Text("Type it. Hear it.").font(.largeTitle.weight(.semibold)).tracking(-1)
                        Text("Your \(device) says it aloud, in the voice you like. No account, and nothing to set up.")
                            .font(.title3).foregroundStyle(Theme.muted)
                        Button { model.finishWelcome() } label: { Text("Start").frame(maxWidth: .infinity) }
                            .buttonStyle(Pill(prominent: true))
                            .padding(.top, 14)
                        Text("This is the built-in voice. Speaking in your own voice needs a Mac, which you can add later in Settings.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                        Link("Privacy policy", destination: privacyPolicy).font(.footnote).foregroundStyle(Theme.accentText)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 16)
                }
                .frame(minHeight: space.size.height, alignment: .bottom)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

let privacyPolicy = URL(string: "https://github.com/duyet/vocula/blob/main/PRIVACY.md")!
