import AVFoundation
import OpenDivingKit
import SwiftUI
import VisionKit

/// The camera reading QR codes and nothing else, handing over the first code it reads. It is clear
/// until the camera's first frame.
struct QRCodeScanner: UIViewControllerRepresentable {
  let found: (String) -> Void
  /// Called once the camera draws, or at the latest a moment after it is shown.
  let draws: () -> Void

  /// Nil when the scanner can run, after asking for the camera where nobody has yet.
  static func unavailable() async -> ConnectLinkModel.ScannerUnavailable? {
    guard DataScannerViewController.isSupported else { return .unsupported }
    if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
      _ = await AVCaptureDevice.requestAccess(for: .video)
    }
    return DataScannerViewController.isAvailable ? nil : .cameraRefused
  }

  func makeUIViewController(context: Context) -> ScannerHolder {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
      recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
      isHighlightingEnabled: true)
    scanner.delegate = context.coordinator
    return ScannerHolder(scanner: scanner, draws: draws)
  }

  func updateUIViewController(_ holder: ScannerHolder, context: Context) {
    context.coordinator.found = found
    holder.draws = draws
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(found: found)
  }

  final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    var found: (String) -> Void
    private var handedOver = false

    init(found: @escaping (String) -> Void) {
      self.found = found
    }

    func dataScanner(
      _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
      allItems: [RecognizedItem]
    ) {
      guard !handedOver else { return }
      for item in addedItems {
        if case .barcode(let code) = item, let payload = code.payloadStringValue {
          handedOver = true
          dataScanner.stopScanning()
          found(payload)
          return
        }
      }
    }
  }

  /// Starts the scanner once it is on screen, which it needs to be, stops it as it leaves, and
  /// says when the camera draws. Each time it appears starts over: SwiftUI can bring back one on
  /// its way out, whose camera shows its last frame, then black, until it runs again.
  final class ScannerHolder: UIViewController {
    let scanner: DataScannerViewController
    var draws: () -> Void
    private var running: (any NSObjectProtocol)?
    private var waiting: Task<Void, Never>?
    private var hasDrawn = false

    init(scanner: DataScannerViewController, draws: @escaping () -> Void) {
      self.scanner = scanner
      self.draws = draws
      super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
      super.viewDidLoad()
      addChild(scanner)
      scanner.view.frame = view.bounds
      scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      view.addSubview(scanner.view)
      scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      running = NotificationCenter.default.addObserver(
        forName: AVCaptureSession.didStartRunningNotification, object: nil, queue: .main
      ) { [weak self] _ in
        // A session's previews draw by the time it runs.
        MainActor.assumeIsolated { self?.sayDrawn() }
      }
      try? scanner.startScanning()
      // Said at the latest after this, should no word come that it runs.
      waiting = Task { [weak self] in
        try? await Task.sleep(for: .seconds(1.5))
        if !Task.isCancelled { self?.sayDrawn() }
      }
    }

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)
      scanner.stopScanning()
      if let running { NotificationCenter.default.removeObserver(running) }
      running = nil
      waiting?.cancel()
      waiting = nil
      hasDrawn = false
    }

    private func sayDrawn() {
      guard running != nil, !hasDrawn else { return }
      hasDrawn = true
      draws()
    }
  }
}
