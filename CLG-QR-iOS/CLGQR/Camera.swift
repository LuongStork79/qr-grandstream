import AVFoundation
import SwiftUI
import UIKit

final class PreviewSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var cameraLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var aimingRect: CGRect { CGRect(x: bounds.width * 0.12, y: bounds.midY - 31, width: bounds.width * 0.76, height: 62) }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let connection = cameraLayer.connection, connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
    }
}

struct ScannerCamera: UIViewRepresentable {
    let onCodes: ([String]) -> Void
    let onError: (String) -> Void

    func makeUIView(context: Context) -> PreviewSurface {
        let view = PreviewSurface()
        view.backgroundColor = .black
        view.cameraLayer.videoGravity = .resizeAspectFill
        view.cameraLayer.session = context.coordinator.session
        context.coordinator.open(view)
        return view
    }

    func updateUIView(_ uiView: PreviewSurface, context: Context) {
        context.coordinator.onCodes = onCodes
        context.coordinator.onError = onError
    }
    static func dismantleUIView(_ uiView: PreviewSurface, coordinator: Coordinator) { coordinator.close() }
    func makeCoordinator() -> Coordinator { Coordinator(onCodes: onCodes, onError: onError) }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        private let worker = DispatchQueue(label: "vn.clg.qr.camera")
        private weak var view: PreviewSurface?
        private var active = false
        var onCodes: ([String]) -> Void
        var onError: (String) -> Void

        init(onCodes: @escaping ([String]) -> Void, onError: @escaping (String) -> Void) {
            self.onCodes = onCodes
            self.onError = onError
        }

        func open(_ view: PreviewSurface) {
            self.view = view
            active = true
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: start()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
                    DispatchQueue.main.async {
                        guard let self, self.active else { return }
                        if allowed { self.start() } else { self.onError("Hãy cho phép truy cập Camera trong Cài đặt.") }
                    }
                }
            default: onErrorLater("Hãy cho phép truy cập Camera trong Cài đặt.")
            }
        }

        private func onErrorLater(_ message: String) {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active else { return }
                self.onError(message)
            }
        }

        private func start() {
            worker.async { [self] in
                session.beginConfiguration()
                let output = AVCaptureMetadataOutput()
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device),
                      session.canAddInput(input) else {
                    session.commitConfiguration()
                    onErrorLater("Không tìm thấy camera sau. Hãy thử trên iPhone thật.")
                    return
                }
                session.addInput(input)
                guard session.canAddOutput(output) else {
                    session.commitConfiguration()
                    onErrorLater("Camera không hỗ trợ chế độ đọc mã.")
                    return
                }
                session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                let supported: [AVMetadataObject.ObjectType] = [.qr, .code128, .code39, .code93, .dataMatrix, .ean13, .ean8, .itf14]
                output.metadataObjectTypes = supported
                    .filter { output.availableMetadataObjectTypes.contains($0) }
                session.commitConfiguration()
                session.startRunning()
            }
        }

        func close() {
            active = false
            view = nil
            worker.async { [self] in
                if session.isRunning { session.stopRunning() }
            }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard active, let view else { return }
            let region = view.aimingRect
            let codes = objects.compactMap { item -> String? in
                guard let mapped = view.cameraLayer.transformedMetadataObject(for: item) as? AVMetadataMachineReadableCodeObject,
                      region.contains(CGPoint(x: mapped.bounds.midX, y: mapped.bounds.midY)) else { return nil }
                return mapped.stringValue
            }
            if !codes.isEmpty { onCodes(codes) }
        }
    }
}
