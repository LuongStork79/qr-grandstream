import AVFoundation
import SwiftUI
import UIKit
import Vision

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
    var wholeLabel = false
    var torchEnabled = false
    let onCodes: ([String]) -> Void
    let onError: (String) -> Void

    func makeUIView(context: Context) -> PreviewSurface {
        let view = PreviewSurface()
        view.backgroundColor = .black
        view.cameraLayer.videoGravity = .resizeAspectFill
        view.cameraLayer.session = context.coordinator.session
        context.coordinator.open(view)
        context.coordinator.setTorch(torchEnabled)
        return view
    }

    func updateUIView(_ uiView: PreviewSurface, context: Context) {
        context.coordinator.onCodes = onCodes
        context.coordinator.onError = onError
        context.coordinator.setTorch(torchEnabled)
    }
    static func dismantleUIView(_ uiView: PreviewSurface, coordinator: Coordinator) { coordinator.close() }
    func makeCoordinator() -> Coordinator { Coordinator(wholeLabel: wholeLabel, onCodes: onCodes, onError: onError) }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
        let session = AVCaptureSession()
        private let worker = DispatchQueue(label: "vn.clg.qr.camera")
        private let visionQueue = DispatchQueue(label: "vn.clg.qr.vision", qos: .userInitiated)
        private let wholeLabel: Bool
        private var lastVisionSample: TimeInterval = 0
        private weak var view: PreviewSurface?
        private var active = false
        private var lastTorchRequest: Bool?
        private var torchRequestedOnWorker = false
        private var rearDevice: AVCaptureDevice?
        var onCodes: ([String]) -> Void
        var onError: (String) -> Void

        init(wholeLabel: Bool, onCodes: @escaping ([String]) -> Void, onError: @escaping (String) -> Void) {
            self.wholeLabel = wholeLabel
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
                if wholeLabel && session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device),
                      session.canAddInput(input) else {
                    session.commitConfiguration()
                    onErrorLater("Không tìm thấy camera sau. Hãy thử trên iPhone thật.")
                    return
                }
                rearDevice = device
                session.addInput(input)
                if wholeLabel {
                    let output = AVCaptureVideoDataOutput()
                    output.alwaysDiscardsLateVideoFrames = true
                    guard session.canAddOutput(output) else {
                        session.commitConfiguration()
                        onErrorLater("Không mở được chế độ quét cả tem.")
                        return
                    }
                    session.addOutput(output)
                    if let connection = output.connection(with: .video), connection.isVideoOrientationSupported {
                        connection.videoOrientation = .portrait
                    }
                    output.setSampleBufferDelegate(self, queue: visionQueue)
                } else {
                    let output = AVCaptureMetadataOutput()
                    guard session.canAddOutput(output) else {
                        session.commitConfiguration()
                        onErrorLater("Camera không hỗ trợ chế độ đọc mã.")
                        return
                    }
                    session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: .main)
                    let supported: [AVMetadataObject.ObjectType] = [.qr, .code128, .code39, .code93, .dataMatrix, .ean13, .ean8, .itf14]
                    output.metadataObjectTypes = supported.filter { output.availableMetadataObjectTypes.contains($0) }
                }
                session.commitConfiguration()
                session.startRunning()
                applyTorch()
            }
        }

        func close() {
            active = false
            view = nil
            worker.async { [self] in
                torchRequestedOnWorker = false
                applyTorch()
                if session.isRunning { session.stopRunning() }
                rearDevice = nil
            }
        }

        func setTorch(_ enabled: Bool) {
            guard lastTorchRequest != enabled else { return }
            lastTorchRequest = enabled
            worker.async { [self] in
                torchRequestedOnWorker = enabled
                applyTorch()
            }
        }

        private func applyTorch() {
            guard let device = rearDevice, device.hasTorch, device.isTorchAvailable else { return }
            let mode: AVCaptureDevice.TorchMode = torchRequestedOnWorker ? .on : .off
            guard device.isTorchModeSupported(mode), device.torchMode != mode else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if torchRequestedOnWorker {
                    try device.setTorchModeOn(level: 0.5)
                } else {
                    device.torchMode = .off
                }
            } catch { }
        }

        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastVisionSample >= 0.16, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            lastVisionSample = now
            let request = VNDetectBarcodesRequest()
            let desired: [VNBarcodeSymbology] = [.qr, .code128, .code39, .code93, .dataMatrix, .ean13, .ean8, .itf14]
            if let supported = try? request.supportedSymbologies() {
                let chosen = desired.filter { supported.contains($0) }
                if !chosen.isEmpty { request.symbologies = chosen }
            }
            let width = CGFloat(CVPixelBufferGetWidth(buffer))
            let height = CGFloat(CVPixelBufferGetHeight(buffer))
            guard width > 0, height > 0 else { return }
            do {
                // The capture connection rotates the delivered buffers to portrait.
                try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up).perform([request])
            } catch { return }
            let observations = (request.results ?? []).compactMap { item -> (String, CGRect)? in
                guard let value = item.payloadStringValue, !value.isEmpty, value.utf8.count <= 160 else { return nil }
                return (value, item.boundingBox)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active, let view = self.view, !view.bounds.isEmpty else { return }
                let b = view.bounds
                let scale = max(b.width / width, b.height / height)
                let area = b.insetBy(dx: b.width * 0.07, dy: b.height * 0.07)
                let codes = observations.compactMap { value, rect -> LabelObservation? in
                    let point = CGPoint(x: b.midX + (rect.midX - 0.5) * width * scale,
                                        y: b.midY + (0.5 - rect.midY) * height * scale)
                    guard area.contains(point) else { return nil }
                    return LabelObservation(value: value, x: Double(point.x / b.width), y: Double(point.y / b.height))
                }
                self.onCodes(LabelFrame.readingOrder(codes))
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
