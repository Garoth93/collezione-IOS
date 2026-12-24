import SwiftUI
import UIKit
import AVFoundation
import Vision
import PhotosUI
import CollezioneCore

/// Live product-code scanner. Keeps running: the caller pauses it while a
/// result is on screen.
struct ScannerCamera: UIViewControllerRepresentable {
    var torch: Bool
    var paused: Bool
    let onFound: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let c = ScannerController()
        c.onFound = onFound
        return c
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {
        controller.onFound = onFound
        controller.paused = paused
        controller.setTorch(torch)
    }

    static func dismantleUIViewController(_ controller: ScannerController, coordinator: ()) { controller.stop() }
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onFound: ((String) -> Void)?
    var paused = false
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var device: AVCaptureDevice?
    private let queue = DispatchQueue(label: "collezione.scanner")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
        self.device = device
        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { session.commitConfiguration(); return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [AVMetadataObject.ObjectType.ean13, .ean8, .upce].filter { output.availableMetadataObjectTypes.contains($0) }
        session.commitConfiguration()
        if (try? device.lockForConfiguration()) != nil {
            if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            device.unlockForConfiguration()
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let s = session
        queue.async { if !s.isRunning { s.startRunning() } }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stop()
    }

    func stop() {
        let s = session
        queue.async { if s.isRunning { s.stopRunning() } }
    }

    func setTorch(_ on: Bool) {
        guard let device, device.hasTorch, device.isTorchActive != on, (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        // Delegate queue is .main.
        MainActor.assumeIsolated {
            guard !paused else { return }
            for case let code as AVMetadataMachineReadableCodeObject in metadataObjects {
                guard let v = code.stringValue, !v.isEmpty else { continue }
                paused = true
                onFound?(Barcode.normalize(code.type == .upce ? Barcode.expandUPCE(v) : v))
                return
            }
        }
    }
}

enum PhotoBarcodeReader {
    static func read(_ image: UIImage) async -> String? {
        guard let cg = image.cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> String? in
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.ean13, .ean8, .upce]
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
            guard let b = request.results?.first(where: { $0.payloadStringValue != nil }), let s = b.payloadStringValue else { return nil }
            return Barcode.normalize(b.symbology == .upce ? Barcode.expandUPCE(s) : s)
        }.value
    }
}

enum CameraAccess {
    static func request() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}

/// Camera with frame, torch, "from photo" and "write the code".
struct ScannerSurface<Bottom: View>: View {
    @Environment(\.m3) private var m3
    let paused: Bool
    let onFound: (String) -> Void
    @ViewBuilder let bottom: () -> Bottom
    @State private var allowed: Bool?
    @State private var torch = false
    @State private var photo: PhotosPickerItem?
    @State private var failed = false
    @State private var typing = false
    @State private var typed = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if allowed == true {
                ScannerCamera(torch: torch, paused: paused, onFound: onFound).ignoresSafeArea()
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(paused ? Color.white.opacity(0.4) : m3.primary, lineWidth: 4)
                    .frame(width: 290, height: 170)
                    .offset(y: -120)
                    .allowsHitTesting(false)
            } else if allowed == false {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill").font(.largeTitle)
                    Text("Consenti la fotocamera in Impostazioni › Collezione, oppure scrivi il codice.").multilineTextAlignment(.center)
                    Button("Apri Impostazioni") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(.borderedProminent)
                }
                .foregroundStyle(.white).padding(40).offset(y: -120)
            }
            VStack(spacing: 14) {
                Spacer()
                HStack(spacing: 12) {
                    PhotosPicker(selection: $photo, matching: .images) { round("photo.on.rectangle") }.accessibilityLabel("Leggi da una foto")
                    Button { typed = ""; typing = true } label: { round("keyboard") }.accessibilityLabel("Scrivi il codice")
                    if allowed == true { Button { torch.toggle(); Haptics.selection() } label: { round(torch ? "flashlight.on.fill" : "flashlight.off.fill") }.accessibilityLabel(torch ? "Spegni la torcia" : "Accendi la torcia") }
                }
                bottom()
            }
            .padding(16)
        }
        .task { allowed = await CameraAccess.request() }
        .onChange(of: photo) { _, p in
            guard let p else { return }
            Task {
                if let d = try? await p.loadTransferable(type: Data.self), let i = UIImage(data: d), let c = await PhotoBarcodeReader.read(i) { onFound(c) } else { failed = true }
                photo = nil
            }
        }
        .alert("Nessun codice a barre nella foto", isPresented: $failed) { Button("OK", role: .cancel) {} }
        .alert("Codice a barre", isPresented: $typing) {
            TextField("978…", text: $typed).keyboardType(.numbersAndPunctuation)
            Button("Cerca") { let c = Barcode.normalize(typed); if !c.isEmpty { onFound(c) } }
            Button("Annulla", role: .cancel) {}
        }
    }

    private func round(_ icon: String) -> some View {
        Image(systemName: icon).font(.title3).foregroundStyle(.white).frame(width: 54, height: 54).glassEffect(.regular.interactive(), in: Circle())
    }
}

/// Reads one code and closes.
struct CodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCode: (String) -> Void
    @State private var done = false

    var body: some View {
        ScannerSurface(paused: done, onFound: { c in
            guard !done else { return }
            done = true
            Haptics.success()
            onCode(c)
            dismiss()
        }) { Button("Annulla") { dismiss() }.font(.headline).foregroundStyle(.white).padding() }
    }
}
