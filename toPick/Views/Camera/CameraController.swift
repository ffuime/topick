import AVFoundation
import CoreImage
import UIKit
import Observation

/// 無音カメラ: シャッター音を鳴らさないよう、AVCapturePhotoOutput ではなく
/// ビデオフレームを1枚切り出して写真にする
@MainActor
@Observable
final class CameraController: NSObject {
    enum FlashMode { case off, on }

    var isAuthorized: Bool?
    var position: AVCaptureDevice.Position = .back
    var flash: FlashMode = .off
    /// 表示上のズーム倍率 (1.0 = 広角)
    var zoom: CGFloat = 1
    var minZoom: CGFloat = 1
    var maxZoom: CGFloat = 10
    var zoomPresets: [CGFloat] = [1, 2]
    var isRunning = false

    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "topick.camera.session")
    private let frameQueue = DispatchQueue(label: "topick.camera.frames")
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private var input: AVCaptureDeviceInput?
    /// デバイスの videoZoomFactor と表示倍率の比 (超広角を含む仮想デバイスでは 2.0 など)
    @ObservationIgnored private var zoomBase: CGFloat = 1
    private let grabber = FrameGrabber()
    @ObservationIgnored private var configured = false

    func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isAuthorized = true
        case .notDetermined:
            isAuthorized = await AVCaptureDevice.requestAccess(for: .video)
        default:
            isAuthorized = false
        }
        guard isAuthorized == true else { return }
        if !configured {
            configured = true
            configure(position: position)
        }
        let session = self.session
        sessionQueue.async {
            if !session.isRunning { session.startRunning() }
        }
        isRunning = true
    }

    func stop() {
        setTorch(false)
        let session = self.session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
        isRunning = false
    }

    private func configure(position: AVCaptureDevice.Position) {
        let device = Self.bestDevice(for: position)
        self.device = device
        self.position = position

        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080
        if let input { session.removeInput(input) }
        if let device, let newInput = try? AVCaptureDeviceInput(device: device), session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
        }
        if !session.outputs.contains(output) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(grabber, queue: frameQueue)
            if session.canAddOutput(output) { session.addOutput(output) }
        }
        if let connection = output.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = position == .front
            }
        }
        session.commitConfiguration()

        // ズーム設定
        if let device {
            let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
            if hasUltraWide, let first = device.virtualDeviceSwitchOverVideoZoomFactors.first {
                zoomBase = CGFloat(truncating: first)
            } else {
                zoomBase = 1
            }
            minZoom = device.minAvailableVideoZoomFactor / zoomBase
            maxZoom = min(device.maxAvailableVideoZoomFactor, zoomBase * 10) / zoomBase
            var presets: [CGFloat] = []
            if minZoom < 0.99 { presets.append(0.5) }
            presets.append(1)
            if maxZoom >= 2 { presets.append(2) }
            if position == .back, maxZoom >= 5, device.constituentDevices.contains(where: { $0.deviceType == .builtInTelephotoCamera }) {
                presets.append(5)
            }
            zoomPresets = presets
            setZoom(1)
        }
    }

    private static func bestDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = position == .back
            ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            : [.builtInWideAngleCamera]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: position)
        for type in types {
            if let d = discovery.devices.first(where: { $0.deviceType == type }) { return d }
        }
        return discovery.devices.first
    }

    func switchCamera() {
        let next: AVCaptureDevice.Position = position == .back ? .front : .back
        setTorch(false)
        configure(position: next)
    }

    func setZoom(_ value: CGFloat) {
        guard let device else { return }
        let clamped = min(max(value, minZoom), maxZoom)
        zoom = clamped
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped * zoomBase
            device.unlockForConfiguration()
        } catch {}
    }

    func rampZoom(to value: CGFloat) {
        guard let device else { return }
        let clamped = min(max(value, minZoom), maxZoom)
        zoom = clamped
        do {
            try device.lockForConfiguration()
            device.ramp(toVideoZoomFactor: clamped * zoomBase, withRate: 12)
            device.unlockForConfiguration()
        } catch {}
    }

    func focus(at point: CGPoint) {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch {}
    }

    private func setTorch(_ on: Bool) {
        guard let device, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            if on {
                try device.setTorchModeOn(level: 1.0)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        } catch {}
    }

    var torchAvailable: Bool { device?.hasTorch ?? false }

    /// フレームを1枚切り出して 3:4 にクロップした画像を返す
    func capture() async -> UIImage? {
        let useTorch = flash == .on && position == .back && torchAvailable
        if useTorch {
            setTorch(true)
            try? await Task.sleep(for: .milliseconds(450))
        }
        let image = await grabber.grab()
        if useTorch { setTorch(false) }
        guard let image else { return nil }
        return Self.cropTo3x4(image)
    }

    nonisolated static func cropTo3x4(_ cg: CGImage) -> UIImage {
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let target: CGRect
        if w / h > 3.0 / 4.0 {
            let nw = h * 3 / 4
            target = CGRect(x: (w - nw) / 2, y: 0, width: nw, height: h)
        } else {
            let nh = w * 4 / 3
            target = CGRect(x: 0, y: (h - nh) / 2, width: w, height: nh)
        }
        if let cropped = cg.cropping(to: target.integral) {
            return UIImage(cgImage: cropped)
        }
        return UIImage(cgImage: cg)
    }
}

/// ビデオフレームを受け取り、要求があった時だけ画像化する
final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [UUID: CheckedContinuation<CGImage?, Never>] = [:]
    private let context = CIContext()

    func grab() async -> CGImage? {
        let id = UUID()
        return await withCheckedContinuation { cont in
            lock.lock()
            pending[id] = cont
            lock.unlock()
            // フレームが来ない場合のタイムアウト
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.resolve(id: id)
            }
        }
    }

    private func resolve(id: UUID) {
        lock.lock()
        let cont = pending.removeValue(forKey: id)
        lock.unlock()
        cont?.resume(returning: nil)
    }

    private func resolveAll(with image: CGImage?) {
        lock.lock()
        let conts = Array(pending.values)
        pending.removeAll()
        lock.unlock()
        conts.forEach { $0.resume(returning: image) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        lock.lock()
        let waiting = !pending.isEmpty
        lock.unlock()
        guard waiting, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ci = CIImage(cvPixelBuffer: buffer)
        let cg = context.createCGImage(ci, from: ci.extent)
        resolveAll(with: cg)
    }
}
