import SwiftUI
import AVFoundation

struct PairView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var camera = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var failed = false
    @State private var scannerID = 0

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(AppTheme.shared.accent.opacity(0.16))
                    .frame(width: 140, height: 140)
                    .blur(radius: 20)
                Image(systemName: "link.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(AppTheme.shared.accentGradient)
                    .symbolEffect(.pulse, options: .repeating)
                    .frame(width: 116, height: 116)
                    .liquidGlass(in: Circle())
            }
            .padding(.top, 10)
            Text("Pair with your Android phone")
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text("Open TwinLine on the Android phone, tap Create pairing code, then scan the code here.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            scanner

            if failed {
                Text("That is not a TwinLine pairing code. Try again.")
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .transition(.scale.combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .background { AppBackground() }
        .animation(.spring(duration: 0.4, bounce: 0.25), value: failed)
        .sensoryFeedback(trigger: failed) { _, new in new ? .error : nil }
        .task {
            if camera == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                camera = granted ? .authorized : .denied
            }
        }
    }

    @ViewBuilder
    private var scanner: some View {
        switch camera {
        case .authorized:
            QRScannerView { code in handle(code) }
                .id(scannerID)
                .frame(width: 300, height: 300)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.shared.corner, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.shared.corner, style: .continuous)
                        .strokeBorder(AppTheme.shared.accent.opacity(0.5), lineWidth: 2)
                )
                .shadow(color: AppTheme.shared.accent.opacity(0.25), radius: 20, y: 8)
        case .notDetermined:
            ProgressView()
                .frame(width: 300, height: 300)
        default:
            VStack(spacing: 12) {
                Text("Camera access is off. Allow it in iOS Settings to scan the code.")
                    .multilineTextAlignment(.center)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: 320)
        }
    }

    private func handle(_ code: String) {
        if model.pair(qr: code) {
            failed = false
            AppTheme.shared.success()
        } else {
            AppTheme.shared.warning()
            failed = true
            scannerID += 1 // restart the scanner
        }
    }
}

struct QRScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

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
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async {
            if !session.isRunning { session.startRunning() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async {
            if session.isRunning { session.stopRunning() }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !finished,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let text = object.stringValue
        else { return }
        finished = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onCode?(text)
    }
}
