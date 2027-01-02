import SwiftUI
import UIKit

/// Opens the system's share sheet with the clip, in the format chosen in Settings.
struct ShareButton: View {
    let model: AppModel
    let turn: Turn
    @State private var place = CGRect.zero

    var body: some View {
        Button { model.share(turn, from: place) } label: {
            if model.wide {
                Label("Share", systemImage: "square.and.arrow.up")
            } else {
                Image(systemName: "square.and.arrow.up").frame(width: 28)
            }
        }
        .buttonStyle(Pill())
        .accessibilityLabel("Share")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
    }
}

struct ShareActions: View {
    let model: AppModel
    let turn: Turn

    var body: some View {
        Button("Share", systemImage: "square.and.arrow.up") { model.share(turn) }
    }
}

extension AppModel {
    /// `place` is where the sheet points to on an iPad.
    func share(_ turn: Turn, from place: CGRect? = nil) {
        Task {
            guard let file = await render(turn.id, as: shareFormat),
                  let window = UIApplication.shared.connectedScenes
                      .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
                  var top = window.rootViewController
            else { return }
            while let next = top.presentedViewController { top = next }
            let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = window
            sheet.popoverPresentationController?.sourceRect =
                place ?? CGRect(x: window.bounds.midX, y: window.bounds.midY, width: 0, height: 0)
            sheet.completionWithItemsHandler = { activity, done, _, _ in
                // Not after turning back from one app, as the sheet is then still open.
                if done || activity == nil { try? FileManager.default.removeItem(at: file) }
            }
            top.present(sheet, animated: true)
        }
    }
}
