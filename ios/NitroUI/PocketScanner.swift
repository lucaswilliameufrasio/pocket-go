#if DEBUG
import AVFoundation
import UIKit

@MainActor
final class PocketScanner: UIViewController, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
  private let onCode: (URL) -> Void
  private let session = AVCaptureSession()
  private var previewLayer: AVCaptureVideoPreviewLayer?
  private var configured = false
  private var isRunning = false
  private var handled = false
  private var authorizationChecked = false

  private var device: AVCaptureDevice?
  private var held = false
  private var locked = false
  private var exposure: Float = 0
  private let exposureLimit: Float = 3
  private let focusTarget = FocusTarget()

  private let previewContainer = UIView()
  private let overlayView = UIView()
  private let frameView = UIView()
  private let instructionLabel = UILabel()
  private let cancelButton = UIButton(type: .system)
  private let errorView = UIView()
  private let errorIcon = UIImageView()
  private let errorTitle = UILabel()
  private let errorMessage = UILabel()
  private let retryButton = UIButton(type: .system)

  init(onCode: @escaping (URL) -> Void) {
    self.onCode = onCode
    super.init(nibName: nil, bundle: nil)
    modalPresentationStyle = .fullScreen
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black

    previewContainer.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(previewContainer)

    overlayView.translatesAutoresizingMaskIntoConstraints = false
    overlayView.backgroundColor = .clear
    overlayView.isUserInteractionEnabled = false
    view.addSubview(overlayView)

    frameView.translatesAutoresizingMaskIntoConstraints = false
    frameView.layer.borderWidth = 3
    frameView.layer.borderColor = UIColor.systemBlue.cgColor
    frameView.layer.cornerRadius = 24
    frameView.backgroundColor = .clear
    overlayView.addSubview(frameView)

    instructionLabel.translatesAutoresizingMaskIntoConstraints = false
    instructionLabel.textColor = .white
    instructionLabel.font = .systemFont(ofSize: 16, weight: .medium)
    instructionLabel.textAlignment = .center
    instructionLabel.numberOfLines = 0
    overlayView.addSubview(instructionLabel)

    focusTarget.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(focusTarget)
    showInstruction()
    addCameraGestures()

    var cancelConfig = UIButton.Configuration.filled()
    cancelConfig.title = "Cancelar"
    cancelConfig.baseBackgroundColor = UIColor.black.withAlphaComponent(0.55)
    cancelConfig.baseForegroundColor = .white
    cancelConfig.cornerStyle = .capsule
    cancelConfig.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
    cancelButton.translatesAutoresizingMaskIntoConstraints = false
    cancelButton.configuration = cancelConfig
    cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
    view.addSubview(cancelButton)

    errorView.translatesAutoresizingMaskIntoConstraints = false
    errorView.backgroundColor = .systemBackground
    errorView.isHidden = true
    view.addSubview(errorView)

    let errorStack = UIStackView()
    errorStack.translatesAutoresizingMaskIntoConstraints = false
    errorStack.axis = .vertical
    errorStack.alignment = .center
    errorStack.spacing = 14
    errorView.addSubview(errorStack)

    errorIcon.image = UIImage(systemName: "exclamationmark.triangle.fill",
                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 42, weight: .medium))
    errorIcon.tintColor = .systemBlue
    errorIcon.contentMode = .scaleAspectFit

    errorTitle.font = .systemFont(ofSize: 22, weight: .bold)
    errorTitle.textColor = .label
    errorTitle.textAlignment = .center
    errorTitle.numberOfLines = 0

    errorMessage.font = .systemFont(ofSize: 15)
    errorMessage.textColor = .secondaryLabel
    errorMessage.textAlignment = .center
    errorMessage.numberOfLines = 0

    var retryConfig = UIButton.Configuration.filled()
    retryConfig.title = "Tentar novamente"
    retryConfig.baseBackgroundColor = .systemBlue
    retryConfig.baseForegroundColor = .white
    retryConfig.cornerStyle = .large
    retryButton.configuration = retryConfig
    retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)

    errorStack.addArrangedSubview(errorIcon)
    errorStack.addArrangedSubview(errorTitle)
    errorStack.addArrangedSubview(errorMessage)
    errorStack.addArrangedSubview(retryButton)

    NSLayoutConstraint.activate([
      previewContainer.topAnchor.constraint(equalTo: view.topAnchor),
      previewContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      previewContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      previewContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      overlayView.topAnchor.constraint(equalTo: view.topAnchor),
      overlayView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      overlayView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      overlayView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      focusTarget.topAnchor.constraint(equalTo: view.topAnchor),
      focusTarget.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      focusTarget.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      focusTarget.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      frameView.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
      frameView.centerYAnchor.constraint(equalTo: overlayView.centerYAnchor, constant: -20),
      frameView.widthAnchor.constraint(equalToConstant: 260),
      frameView.heightAnchor.constraint(equalToConstant: 260),

      instructionLabel.topAnchor.constraint(equalTo: frameView.bottomAnchor, constant: 28),
      instructionLabel.leadingAnchor.constraint(equalTo: overlayView.leadingAnchor, constant: 32),
      instructionLabel.trailingAnchor.constraint(equalTo: overlayView.trailingAnchor, constant: -32),

      cancelButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
      cancelButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),

      errorView.topAnchor.constraint(equalTo: view.topAnchor),
      errorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      errorView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      errorView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      errorStack.centerYAnchor.constraint(equalTo: errorView.centerYAnchor),
      errorStack.leadingAnchor.constraint(equalTo: errorView.leadingAnchor, constant: 32),
      errorStack.trailingAnchor.constraint(equalTo: errorView.trailingAnchor, constant: -32)
    ])

    view.bringSubviewToFront(cancelButton)
    checkAuthorization()
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    previewLayer?.frame = previewContainer.bounds
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if authorizationChecked, errorView.isHidden {
      startSession()
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    stopSession()
  }

  private func checkAuthorization() {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      authorizationChecked = true
      configureSessionIfNeeded()
      startSession()
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        Task { @MainActor in
          guard let self else { return }
          self.authorizationChecked = true
          if granted {
            self.configureSessionIfNeeded()
            self.startSession()
          } else {
            self.showError(
              title: "Câmera não autorizada",
              message: "Permita o acesso à câmera nos Ajustes para escanear o QR do terminal.",
              canRetry: false
            )
          }
        }
      }
    case .denied, .restricted:
      authorizationChecked = true
      showError(
        title: "Câmera não autorizada",
        message: "Permita o acesso à câmera nos Ajustes para escanear o QR do terminal.",
        canRetry: false
      )
    @unknown default:
      authorizationChecked = true
      showError(
        title: "Câmera indisponível",
        message: "Não foi possível acessar a câmera deste aparelho.",
        canRetry: false
      )
    }
  }

  private func configureSessionIfNeeded() {
    guard !configured else { return }
    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
      ?? AVCaptureDevice.default(for: .video),
      let input = try? AVCaptureDeviceInput(device: device),
      session.canAddInput(input) else {
      showError(
        title: "Câmera indisponível",
        message: "Não foi possível iniciar a leitura de QR neste aparelho.",
        canRetry: false
      )
      return
    }

    session.beginConfiguration()
    session.sessionPreset = .high
    session.addInput(input)

    let output = AVCaptureMetadataOutput()
    guard session.canAddOutput(output) else {
      session.commitConfiguration()
      showError(
        title: "Leitura indisponível",
        message: "Este aparelho não suporta a leitura de QR.",
        canRetry: false
      )
      return
    }
    session.addOutput(output)
    output.setMetadataObjectsDelegate(self, queue: .main)
    if output.availableMetadataObjectTypes.contains(.qr) {
      output.metadataObjectTypes = [.qr]
    }
    session.commitConfiguration()

    let layer = AVCaptureVideoPreviewLayer(session: session)
    layer.videoGravity = .resizeAspectFill
    layer.frame = previewContainer.bounds
    previewContainer.layer.insertSublayer(layer, at: 0)
    previewLayer = layer
    configured = true
    self.device = device
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneChanged),
      name: AVCaptureDevice.subjectAreaDidChangeNotification, object: device)
    meter(at: CGPoint(x: 0.5, y: 0.5), hold: false)
  }

  // MARK: - Focus and exposure

  /// Same gestures as the iPhone camera: tap to focus and meter an area, drag to change the
  /// brightness, long press to hold the area even when the scene changes.
  private func addCameraGestures() {
    previewContainer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    previewContainer.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPressed)))
    previewContainer.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged)))
  }

  private func showInstruction() {
    if locked {
      instructionLabel.text = "Foco e brilho travados nesta área\nToque em outro ponto para soltar"
    } else if held {
      instructionLabel.text = "Arraste para cima ou para baixo para ajustar o brilho"
    } else {
      instructionLabel.text = "Aponte para o QR do terminal\nToque nele para focar"
    }
  }

  /// Without `hold`, measures the light at the point but keeps following focus, so a bright screen
  /// in a dark room is not washed out.
  private func meter(at point: CGPoint, hold: Bool) {
    guard let device, (try? device.lockForConfiguration()) != nil else { return }
    defer { device.unlockForConfiguration() }
    if device.isFocusPointOfInterestSupported {
      device.focusPointOfInterest = point
    }
    let focus: AVCaptureDevice.FocusMode = hold ? .autoFocus : .continuousAutoFocus
    if device.isFocusModeSupported(focus) {
      device.focusMode = focus
    }
    if device.isExposurePointOfInterestSupported {
      device.exposurePointOfInterest = point
    }
    if device.isExposureModeSupported(.continuousAutoExposure) {
      device.exposureMode = .continuousAutoExposure
    }
    device.isSubjectAreaChangeMonitoringEnabled = hold && !locked
  }

  private func setExposure(_ value: Float) {
    exposure = min(max(value, -exposureLimit), exposureLimit)
    focusTarget.level = CGFloat(exposure / exposureLimit)
    guard let device, (try? device.lockForConfiguration()) != nil else { return }
    device.setExposureTargetBias(
      min(max(exposure, device.minExposureTargetBias), device.maxExposureTargetBias))
    device.unlockForConfiguration()
  }

  private func hold(at point: CGPoint, lock: Bool) {
    guard let previewLayer, device != nil else { return }
    held = true
    locked = lock
    setExposure(0)
    focusTarget.show(at: point, locked: lock)
    showInstruction()
    meter(at: previewLayer.captureDevicePointConverted(fromLayerPoint: point), hold: true)
  }

  @objc private func tapped(_ gesture: UITapGestureRecognizer) {
    hold(at: gesture.location(in: previewContainer), lock: false)
  }

  @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began else { return }
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    hold(at: gesture.location(in: previewContainer), lock: true)
  }

  @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
    guard held, previewContainer.bounds.height > 0 else { return }
    let distance = Float(gesture.translation(in: previewContainer).y / previewContainer.bounds.height)
    gesture.setTranslation(.zero, in: previewContainer)
    setExposure(exposure - distance * 2 * exposureLimit)
  }

  @objc private nonisolated func sceneChanged() {
    Task { @MainActor [weak self] in
      guard let self, self.held, !self.locked else { return }
      self.held = false
      self.focusTarget.hide()
      self.setExposure(0)
      self.showInstruction()
      self.meter(at: CGPoint(x: 0.5, y: 0.5), hold: false)
    }
  }

  private func startSession() {
    guard configured, !isRunning, errorView.isHidden else { return }
    if !session.isRunning {
      session.startRunning()
    }
    isRunning = session.isRunning
  }

  private func stopSession() {
    guard isRunning || session.isRunning else { return }
    session.stopRunning()
    isRunning = false
  }

  func metadataOutput(_ output: AVCaptureMetadataOutput,
                      didOutput metadataObjects: [AVMetadataObject],
                      from connection: AVCaptureConnection) {
    guard !handled else { return }

    let codes = metadataObjects.compactMap { $0 as? AVMetadataMachineReadableCodeObject }
    guard let first = codes.first(where: { $0.stringValue != nil }) else { return }

    if first.type == .qr,
       let value = first.stringValue,
       let url = URL(string: value),
       PocketLink(url) != nil {
      handled = true
      stopSession()
      UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      onCode(url)
    } else {
      handled = true
      stopSession()
      showError(
        title: "QR incompatível",
        message: "Use o QR do Pocket Go em uma rede local.",
        canRetry: true
      )
    }
  }

  private func showError(title: String, message: String, canRetry: Bool) {
    stopSession()
    errorTitle.text = title
    errorMessage.text = message
    retryButton.isHidden = !canRetry
    errorView.isHidden = false
    var cancelConfig = cancelButton.configuration
    cancelConfig?.title = canRetry ? "Cancelar" : "Fechar"
    cancelButton.configuration = cancelConfig
  }

  @objc private func retryTapped() {
    guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
      checkAuthorization()
      return
    }
    handled = false
    errorView.isHidden = true
    configureSessionIfNeeded()
    startSession()
  }

  @objc private func cancelTapped() {
    stopSession()
    dismiss(animated: true)
  }
}
#endif
