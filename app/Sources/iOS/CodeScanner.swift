import AVFoundation
import SwiftUI

/// The camera, looking for a QR code. Nothing is recorded or kept.
struct CodeScanner: UIViewRepresentable {
    let found: (String) -> Void

    static var hasCamera: Bool { AVCaptureDevice.default(for: .video) != nil }

    func makeCoordinator() -> Coordinator { Coordinator(found) }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.picture.session = context.coordinator.session
        view.picture.videoGravity = .resizeAspectFill
        if let camera = AVCaptureDevice.default(for: .video) {
            view.turn = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: view.picture)
            context.coordinator.start(camera) { [weak view] in view?.setNeedsLayout() }
        }
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}

    static func dismantleUIView(_ view: Preview, coordinator: Coordinator) { coordinator.stop() }

    final class Preview: UIView {
        var turn: AVCaptureDevice.RotationCoordinator?
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var picture: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        /// Upright, also on an iPad held sideways.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let angle = turn?.videoRotationAngleForHorizonLevelPreview,
                  let connection = picture.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "vocula.camera")  // Starting a camera blocks.
        private let found: (String) -> Void
        private var last: String?

        init(_ found: @escaping (String) -> Void) { self.found = found }

        func start(_ camera: AVCaptureDevice, ready: @escaping () -> Void) {
            queue.async { [self] in
                let output = AVCaptureMetadataOutput()
                guard let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input),
                      session.canAddOutput(output) else { return }
                session.addInput(input)
                session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                output.metadataObjectTypes = [.qr]  // Only known once the output has its camera.
                session.startRunning()
                DispatchQueue.main.async(execute: ready)
            }
        }

        func stop() { queue.async { [session] in session.stopRunning() } }

        /// Called for every frame with a code in it, and once when it has left. Each code counts once.
        func metadataOutput(
            _ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection
        ) {
            let code = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue
            if let code, code != last { found(code) }
            last = code
        }
    }
}
