#if DEBUG
import Darwin
import Foundation
import UIKit

@MainActor
final class PocketHome: UIViewController, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
  private static let recentsKey = "PocketGo.recentLinks"
  private static let recentNamesKey = "PocketGo.recentNames"
  private static let maxRecents = 10

  private let openHandler: (URL, String?) -> Void
  private let headerView = UIView()
  private let scrollView = UIScrollView()
  private let contentStack = UIStackView()
  private let menuButton = UIButton(type: .system)

  private var nearby: [NearbyServer] = []
  private var recents: [RecentItem] = []
  private var recentsCollapsed = false

  private let browser = NetServiceBrowser()
  private var isBrowsing = false
  private var resolving: [String: NetService] = [:]

  private struct NearbyServer {
    let name: String
    let link: URL
    let address: String
  }

  private struct RecentItem {
    let link: URL
    let name: String?
    let address: String
  }

  init(open: @escaping (URL, String?) -> Void) {
    self.openHandler = open
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  // MARK: - Links and recents

  static func canonicalLink(_ link: URL) -> URL? {
    guard let parsed = PocketLink(link),
          let host = parsed.server.host,
          let port = parsed.server.port else { return nil }
    return URL(string: "pocketgo://open/\(host)/\(port)/\(parsed.version)")
  }

  static func remember(_ link: URL) {
    guard let canonical = canonicalLink(link) else { return }
    let value = canonical.absoluteString
    let defaults = UserDefaults.standard
    var links = defaults.stringArray(forKey: recentsKey) ?? []
    links.removeAll { item in
      if item == value { return true }
      guard let url = URL(string: item), let other = canonicalLink(url) else { return false }
      return other.absoluteString == value
    }
    links.insert(value, at: 0)
    if links.count > maxRecents {
      links = Array(links.prefix(maxRecents))
    }
    defaults.set(links, forKey: recentsKey)

    var names = defaults.dictionary(forKey: recentNamesKey) as? [String: String] ?? [:]
    let kept = Set(links)
    names = names.filter { kept.contains($0.key) }
    defaults.set(names, forKey: recentNamesKey)
  }

  static func remember(_ link: URL, name: String) {
    guard let canonical = canonicalLink(link) else { return }
    remember(canonical)
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    let defaults = UserDefaults.standard
    var names = defaults.dictionary(forKey: recentNamesKey) as? [String: String] ?? [:]
    names[canonical.absoluteString] = trimmed
    defaults.set(names, forKey: recentNamesKey)
  }

  static func parseManual(_ text: String) -> URL? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.lowercased().hasPrefix("pocketgo:") {
      guard let url = URL(string: trimmed) else { return nil }
      return canonicalLink(url)
    }

    let withScheme = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
    guard let components = URLComponents(string: withScheme),
          let scheme = components.scheme?.lowercased(),
          scheme == "http", components.user == nil, components.password == nil,
          components.query == nil, components.fragment == nil,
          components.path.isEmpty || components.path == "/",
          let host = components.host,
          let port = components.port,
          let link = URL(string: "pocketgo://open/\(host)/\(port)/0.6.1") else { return nil }
    return canonicalLink(link)
  }

  private func loadRecents() {
    let defaults = UserDefaults.standard
    let links = defaults.stringArray(forKey: Self.recentsKey) ?? []
    let names = defaults.dictionary(forKey: Self.recentNamesKey) as? [String: String] ?? [:]
    recents = links.compactMap { item in
      guard let url = URL(string: item),
            let canonical = Self.canonicalLink(url),
            let parsed = PocketLink(canonical),
            let host = parsed.server.host,
            let port = parsed.server.port else { return nil }
      return RecentItem(
        link: canonical,
        name: names[canonical.absoluteString],
        address: "\(host):\(port)"
      )
    }
  }

  // MARK: - Lifecycle

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    setupLayout()
    loadRecents()
    render()
    browser.delegate = self
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    navigationController?.setNavigationBarHidden(true, animated: false)
    loadRecents()
    render()
    startBrowsing()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    stopBrowsing()
  }

  private func setupLayout() {
    headerView.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(headerView)

    let iconContainer = UIView()
    iconContainer.translatesAutoresizingMaskIntoConstraints = false
    iconContainer.backgroundColor = .systemBlue
    iconContainer.layer.cornerRadius = 11

    let icon = UIImageView(image: UIImage(systemName: "terminal.fill",
                                           withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)))
    icon.translatesAutoresizingMaskIntoConstraints = false
    icon.tintColor = .white
    icon.contentMode = .scaleAspectFit
    iconContainer.addSubview(icon)

    let titleLabel = UILabel()
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    titleLabel.text = "Pocket Go"
    titleLabel.font = .systemFont(ofSize: 24, weight: .bold)
    titleLabel.textColor = .label

    var menuConfig = UIButton.Configuration.plain()
    menuConfig.image = UIImage(systemName: "ellipsis",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold))
    menuConfig.baseForegroundColor = .label
    menuConfig.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)
    menuButton.translatesAutoresizingMaskIntoConstraints = false
    menuButton.configuration = menuConfig
    menuButton.showsMenuAsPrimaryAction = true
    menuButton.accessibilityLabel = "Menu"

    headerView.addSubview(iconContainer)
    headerView.addSubview(titleLabel)
    headerView.addSubview(menuButton)

    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.showsVerticalScrollIndicator = false
    scrollView.alwaysBounceVertical = true
    view.addSubview(scrollView)

    contentStack.translatesAutoresizingMaskIntoConstraints = false
    contentStack.axis = .vertical
    contentStack.spacing = 0
    contentStack.alignment = .fill
    scrollView.addSubview(contentStack)

    NSLayoutConstraint.activate([
      headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
      headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
      headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
      headerView.heightAnchor.constraint(equalToConstant: 48),

      iconContainer.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
      iconContainer.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
      iconContainer.widthAnchor.constraint(equalToConstant: 38),
      iconContainer.heightAnchor.constraint(equalToConstant: 38),

      icon.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
      icon.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),

      titleLabel.leadingAnchor.constraint(equalTo: iconContainer.trailingAnchor, constant: 12),
      titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

      menuButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
      menuButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
      menuButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
      menuButton.heightAnchor.constraint(equalToConstant: 44),

      scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 8),
      scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 8),
      contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
      contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 20),
      contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -20)
    ])

    updateMenu()
  }

  // MARK: - Rendering

  private func render() {
    contentStack.arrangedSubviews.forEach { view in
      contentStack.removeArrangedSubview(view)
      view.removeFromSuperview()
    }

    func add(_ view: UIView, spacing: CGFloat) {
      contentStack.addArrangedSubview(view)
      contentStack.setCustomSpacing(spacing, after: view)
    }

    if recents.isEmpty {
      add(makeFirstTimeHero(), spacing: 24)
    } else {
      add(makeCompactHero(), spacing: 20)
    }

    add(makeScanButton(), spacing: 16)
    add(makeManualButton(), spacing: 26)
    add(makeDivider(), spacing: 20)
    add(makeNearbyHeader(), spacing: 10)
    if nearby.isEmpty {
      add(makeNearbyEmpty(), spacing: 22)
    } else {
      for (index, server) in nearby.enumerated() {
        add(makeRow(
          icon: "wifi",
          title: server.name,
          address: server.address,
          action: { [weak self] in self?.openLink(server.link, name: server.name) }
        ), spacing: index == nearby.count - 1 ? 22 : 4)
      }
    }

    add(makeDivider(), spacing: 20)
    add(makeRecentsHeader(), spacing: 10)
    if recents.isEmpty {
      add(makeRecentsEmpty(), spacing: 20)
    } else if !recentsCollapsed {
      for (index, item) in recents.enumerated() {
        add(makeRow(
          icon: "clock.arrow.circlepath",
          title: item.name ?? "Projeto local",
          address: item.address,
          action: { [weak self] in self?.openLink(item.link, name: item.name) }
        ), spacing: index == recents.count - 1 ? 20 : 4)
      }
    } else {
      add(UIView(), spacing: 20)
    }

    let footer = UILabel()
    footer.text = "NitroUI 0.6.1"
    footer.font = .systemFont(ofSize: 13)
    footer.textColor = .secondaryLabel
    footer.textAlignment = .center
    contentStack.addArrangedSubview(footer)

    updateMenu()
  }

  private func makeFirstTimeHero() -> UIView {
    let stack = UIStackView()
    stack.axis = .vertical
    stack.alignment = .center
    stack.spacing = 12

    let motif = QRMotifView(large: true)
    motif.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      motif.widthAnchor.constraint(equalToConstant: 196),
      motif.heightAnchor.constraint(equalToConstant: 196)
    ])
    stack.addArrangedSubview(motif)
    stack.setCustomSpacing(18, after: motif)

    let title = UILabel()
    title.text = "Conectar projeto"
    title.font = .systemFont(ofSize: 28, weight: .bold)
    title.textColor = .label
    title.textAlignment = .center
    stack.addArrangedSubview(title)

    let hint = UILabel()
    hint.text = "Leia o QR do terminal na mesma rede Wi-Fi do computador."
    hint.font = .systemFont(ofSize: 15)
    hint.textColor = .secondaryLabel
    hint.textAlignment = .center
    hint.numberOfLines = 0
    stack.addArrangedSubview(hint)

    return stack
  }

  private func makeCompactHero() -> UIView {
    let stack = UIStackView()
    stack.axis = .vertical
    stack.alignment = .leading
    stack.spacing = 8

    let titleRow = UIStackView()
    titleRow.axis = .horizontal
    titleRow.alignment = .center
    titleRow.spacing = 12

    let title = UILabel()
    title.text = "Abrir projeto"
    title.font = .systemFont(ofSize: 30, weight: .bold)
    title.textColor = .label
    titleRow.addArrangedSubview(title)

    let motif = QRMotifView(large: false)
    motif.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      motif.widthAnchor.constraint(equalToConstant: 46),
      motif.heightAnchor.constraint(equalToConstant: 46)
    ])
    titleRow.addArrangedSubview(motif)
    stack.addArrangedSubview(titleRow)

    let hint = UILabel()
    hint.text = "Leia o QR do terminal na mesma rede Wi-Fi do computador."
    hint.font = .systemFont(ofSize: 15)
    hint.textColor = .secondaryLabel
    hint.numberOfLines = 0
    stack.addArrangedSubview(hint)

    return stack
  }

  private func makeScanButton() -> UIButton {
    var config = UIButton.Configuration.filled()
    config.title = "Escanear QR"
    config.image = UIImage(systemName: "qrcode.viewfinder",
                           withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold))
    config.imagePadding = 10
    config.baseBackgroundColor = .systemBlue
    config.baseForegroundColor = .white
    config.cornerStyle = .large
    config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
      var outgoing = incoming
      outgoing.font = .systemFont(ofSize: 17, weight: .semibold)
      return outgoing
    }
    let button = UIButton(configuration: config)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.heightAnchor.constraint(equalToConstant: 58).isActive = true
    button.addTarget(self, action: #selector(scanTapped), for: .touchUpInside)
    return button
  }

  private func makeManualButton() -> UIButton {
    var config = UIButton.Configuration.plain()
    config.title = "Inserir endereço manual"
    config.image = UIImage(systemName: "link",
                           withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
    config.imagePadding = 8
    config.baseForegroundColor = .systemBlue
    config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
    config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
      var outgoing = incoming
      outgoing.font = .systemFont(ofSize: 16, weight: .semibold)
      return outgoing
    }
    let button = UIButton(configuration: config)
    button.addTarget(self, action: #selector(manualTapped), for: .touchUpInside)
    return button
  }

  private func makeDivider() -> UIView {
    let line = UIView()
    line.backgroundColor = .separator
    line.translatesAutoresizingMaskIntoConstraints = false
    line.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
    return line
  }

  private func makeNearbyHeader() -> UIView {
    let stack = UIStackView()
    stack.axis = .horizontal
    stack.alignment = .center
    stack.spacing = 8
    let title = UILabel()
    title.text = "Na rede"
    title.font = .systemFont(ofSize: 21, weight: .bold)
    title.textColor = .label
    stack.addArrangedSubview(title)
    let spacer = UIView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    stack.addArrangedSubview(spacer)
    let icon = UIImageView(image: UIImage(systemName: "wifi",
                                           withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)))
    icon.tintColor = .systemBlue
    icon.contentMode = .scaleAspectFit
    stack.addArrangedSubview(icon)
    return stack
  }

  private func makeNearbyEmpty() -> UIView {
    let label = UILabel()
    label.text = "Procurando servidores na mesma rede Wi-Fi…"
    label.font = .systemFont(ofSize: 15)
    label.textColor = .secondaryLabel
    label.numberOfLines = 0
    let container = UIView()
    label.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)
    NSLayoutConstraint.activate([
      label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
      label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
      label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
      label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2)
    ])
    return container
  }

  private func makeRecentsHeader() -> UIView {
    let stack = UIStackView()
    stack.axis = .horizontal
    stack.alignment = .center
    stack.spacing = 8

    var toggleConfig = UIButton.Configuration.plain()
    toggleConfig.title = "Recentes"
    toggleConfig.image = UIImage(systemName: recentsCollapsed ? "chevron.right" : "chevron.down",
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold))
    toggleConfig.imagePlacement = .trailing
    toggleConfig.imagePadding = 6
    toggleConfig.baseForegroundColor = .label
    toggleConfig.contentInsets = .zero
    toggleConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
      var outgoing = incoming
      outgoing.font = .systemFont(ofSize: 21, weight: .bold)
      return outgoing
    }
    let toggle = UIButton(configuration: toggleConfig)
    toggle.accessibilityLabel = "Recentes"
    toggle.accessibilityHint = recentsCollapsed ? "Toque para expandir" : "Toque para recolher"
    toggle.addTarget(self, action: #selector(toggleRecents), for: .touchUpInside)
    stack.addArrangedSubview(toggle)

    let spacer = UIView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    stack.addArrangedSubview(spacer)

    if !recents.isEmpty {
      var clearConfig = UIButton.Configuration.plain()
      clearConfig.title = "Limpar"
      clearConfig.baseForegroundColor = .systemBlue
      clearConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 0)
      clearConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
        var outgoing = incoming
        outgoing.font = .systemFont(ofSize: 15, weight: .semibold)
        return outgoing
      }
      let clear = UIButton(configuration: clearConfig)
      clear.addTarget(self, action: #selector(clearRecents), for: .touchUpInside)
      stack.addArrangedSubview(clear)
    }

    return stack
  }

  private func makeRecentsEmpty() -> UIView {
    let label = UILabel()
    label.text = "Os projetos abertos recentemente aparecem aqui."
    label.font = .systemFont(ofSize: 15)
    label.textColor = .secondaryLabel
    label.numberOfLines = 0
    let container = UIView()
    label.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)
    NSLayoutConstraint.activate([
      label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
      label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
      label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
      label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2)
    ])
    return container
  }

  private func makeRow(icon: String, title: String, address: String, action: @escaping () -> Void) -> UIControl {
    let row = HomeRowControl(icon: icon, title: title, address: address)
    row.onTap = action
    return row
  }

  private func updateMenu() {
    let help = UIAction(title: "Como conectar", image: UIImage(systemName: "questionmark.circle")) { [weak self] _ in
      self?.showHelp()
    }
    let cache = UIAction(title: "Limpar cache de projetos", image: UIImage(systemName: "trash")) { [weak self] _ in
      let folder = URL.cachesDirectory.appending(path: "NitroUIDev/Bundles")
      do {
        if FileManager.default.fileExists(atPath: folder.path) {
          try FileManager.default.removeItem(at: folder)
        }
        self?.showAlert(title: "Cache limpo", message: "Os projetos recentes foram mantidos.")
      } catch {
        self?.showAlert(title: "Falha ao limpar cache", message: error.localizedDescription)
      }
    }
    var items: [UIMenuElement] = [help, cache]
    if !recents.isEmpty {
      let clear = UIAction(title: "Limpar histórico", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
        self?.clearRecentItems()
      }
      items.append(clear)
    }
    menuButton.menu = UIMenu(children: items)
  }

  // MARK: - Actions

  @objc private func scanTapped() {
    let scanner = PocketScanner { [weak self] url in
      guard let self else { return }
      self.dismiss(animated: true) {
        self.openLink(url)
      }
    }
    present(scanner, animated: true)
  }

  @objc private func manualTapped() {
    let alert = UIAlertController(
      title: "Inserir endereço",
      message: "Digite o IP e a porta, como 192.168.1.20:8081, ou cole um link do Pocket Go.",
      preferredStyle: .alert
    )
    alert.addTextField { field in
      field.placeholder = "IP:porta ou link"
      field.keyboardType = .URL
      field.autocapitalizationType = .none
      field.autocorrectionType = .no
    }
    alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
    alert.addAction(UIAlertAction(title: "Abrir", style: .default) { [weak self, weak alert] _ in
      let text = alert?.textFields?.first?.text ?? ""
      self?.submitManual(text)
    })
    present(alert, animated: true)
  }

  private func submitManual(_ text: String) {
    guard let link = Self.parseManual(text) else {
      showAlert(
        title: "Endereço inválido",
        message: "Use um IP de rede local com porta, como 192.168.1.20:8081, ou um link pocketgo://open/… válido."
      )
      return
    }
    openLink(link)
  }

  @objc private func toggleRecents() {
    recentsCollapsed.toggle()
    render()
  }

  @objc private func clearRecents() {
    clearRecentItems()
  }

  private func clearRecentItems() {
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: Self.recentsKey)
    defaults.removeObject(forKey: Self.recentNamesKey)
    recents = []
    recentsCollapsed = false
    render()
  }

  private func openLink(_ url: URL, name: String? = nil) {
    guard let canonical = Self.canonicalLink(url) else {
      showAlert(
        title: "Link incompatível",
        message: "Use o QR do Pocket Go em uma rede local."
      )
      return
    }
    openHandler(canonical, name ?? nearby.first { $0.link == canonical }?.name)
  }

  private func showHelp() {
    showAlert(
      title: "Como conectar",
      message: "Rode o projeto com a CLI do NitroUI no computador e escaneie o QR exibido no terminal. O iPhone precisa estar na mesma rede Wi-Fi."
    )
  }

  private func showAlert(title: String, message: String) {
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default))
    present(alert, animated: true)
  }

  // MARK: - Bonjour

  private func startBrowsing() {
    stopBrowsing()
    nearby = []
    render()
    isBrowsing = true
    browser.delegate = self
    browser.searchForServices(ofType: "_nitroui._tcp.", inDomain: "local.")
  }

  private func stopBrowsing() {
    isBrowsing = false
    browser.stop()
    resolving.values.forEach { service in
      service.delegate = nil
      service.stop()
    }
    resolving.removeAll()
  }

  private func serviceKey(_ service: NetService) -> String {
    "\(service.name)|\(service.type)|\(service.domain)"
  }

  func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
    let key = serviceKey(service)
    resolving[key] = service
    service.delegate = self
    service.resolve(withTimeout: 3)
  }

  func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
    let key = serviceKey(service)
    resolving[key]?.stop()
    resolving[key] = nil
    nearby.removeAll { $0.name == service.name && $0.address.hasSuffix(":\(service.port)") }
    render()
  }

  func netServiceBrowserDidStopSearch(_ browser: NetServiceBrowser) {
    isBrowsing = false
  }

  func netServiceBrowser(_ browser: NetServiceBrowser,
                         didNotSearch errorDict: [String: NSNumber]) {
    isBrowsing = false
  }

  func netServiceDidResolveAddress(_ sender: NetService) {
    let key = serviceKey(sender)
    resolving[key] = nil
    guard sender.port >= 1024,
          let ip = Self.privateIPv4(in: sender.addresses ?? [], port: sender.port) else { return }
    let address = "\(ip):\(sender.port)"
    guard let link = URL(string: "pocketgo://open/\(ip)/\(sender.port)/0.6.1"),
          let canonical = Self.canonicalLink(link) else { return }
    nearby.removeAll { $0.address == address }
    nearby.append(NearbyServer(name: sender.name, link: canonical, address: address))
    nearby.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    render()
  }

  func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
    resolving[serviceKey(sender)] = nil
  }

  private static func privateIPv4(in addresses: [Data], port: Int) -> String? {
    for data in addresses {
      var ip: String?
      data.withUnsafeBytes { raw in
        guard let base = raw.baseAddress,
              raw.count >= MemoryLayout<sockaddr_in>.size else { return }
        let family = base.assumingMemoryBound(to: sockaddr.self).pointee.sa_family
        guard family == sa_family_t(AF_INET) else { return }
        let address = base.assumingMemoryBound(to: sockaddr_in.self).pointee
        var sin = address.sin_addr
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        if inet_ntop(AF_INET, &sin, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
          ip = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
      }
      guard let ip,
            let url = URL(string: "pocketgo://open/\(ip)/\(port)/0.6.1"),
            PocketLink(url) != nil else { continue }
      return ip
    }
    return nil
  }
}

// MARK: - Supporting views

@MainActor
private final class QRMotifView: UIView {
  private let large: Bool
  private let outerCircle = UIView()
  private let middleCircle = UIView()
  private let innerCircle = UIView()
  private let iconView = UIImageView()

  init(large: Bool) {
    self.large = large
    super.init(frame: .zero)
    backgroundColor = .clear

    for circle in [outerCircle, middleCircle, innerCircle] {
      circle.isUserInteractionEnabled = false
      addSubview(circle)
    }
    outerCircle.backgroundColor = UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor.systemBlue.withAlphaComponent(0.10)
        : UIColor.systemBlue.withAlphaComponent(0.07)
    }
    middleCircle.backgroundColor = UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor.systemBlue.withAlphaComponent(0.18)
        : UIColor.systemBlue.withAlphaComponent(0.12)
    }
    innerCircle.backgroundColor = UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor.systemBlue.withAlphaComponent(0.34)
        : UIColor.systemBlue.withAlphaComponent(0.20)
    }

    iconView.contentMode = .scaleAspectFit
    iconView.tintColor = .systemBlue
    iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
      pointSize: large ? 42 : 21,
      weight: .semibold
    )
    iconView.image = UIImage(systemName: "qrcode")
    addSubview(iconView)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    layer.cornerRadius = bounds.width / 2
    let size = min(bounds.width, bounds.height)
    let center = CGPoint(x: bounds.midX, y: bounds.midY)

    func place(_ view: UIView, diameter: CGFloat) {
      view.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
      view.center = center
      view.layer.cornerRadius = diameter / 2
    }

    place(outerCircle, diameter: size)
    place(middleCircle, diameter: size * (large ? 0.72 : 0.76))
    place(innerCircle, diameter: size * (large ? 0.48 : 0.62))

    let iconSize = large ? size * 0.36 : size * 0.56
    iconView.bounds = CGRect(x: 0, y: 0, width: iconSize, height: iconSize)
    iconView.center = center
  }
}

@MainActor
private final class HomeRowControl: UIControl {
  private let iconBackground = UIView()
  private let iconView = UIImageView()
  private let titleLabel = UILabel()
  private let addressLabel = UILabel()
  private let chevron = UIImageView()
  var onTap: (() -> Void)?

  init(icon: String, title: String, address: String) {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    addTarget(self, action: #selector(tapped), for: .touchUpInside)
    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityLabel = "\(title), \(address)"

    iconBackground.translatesAutoresizingMaskIntoConstraints = false
    iconBackground.isUserInteractionEnabled = false
    iconBackground.layer.cornerRadius = 13
    iconBackground.backgroundColor = UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor.systemBlue.withAlphaComponent(0.22)
        : UIColor.systemBlue.withAlphaComponent(0.12)
    }
    addSubview(iconBackground)

    iconView.translatesAutoresizingMaskIntoConstraints = false
    iconView.image = UIImage(systemName: icon,
                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
    iconView.tintColor = .systemBlue
    iconView.contentMode = .scaleAspectFit
    iconBackground.addSubview(iconView)

    titleLabel.text = title
    titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
    titleLabel.textColor = .label
    titleLabel.numberOfLines = 1
    titleLabel.lineBreakMode = .byTruncatingTail

    addressLabel.text = address
    addressLabel.font = .systemFont(ofSize: 14)
    addressLabel.textColor = .secondaryLabel
    addressLabel.numberOfLines = 1
    addressLabel.lineBreakMode = .byTruncatingMiddle

    let textStack = UIStackView(arrangedSubviews: [titleLabel, addressLabel])
    textStack.isUserInteractionEnabled = false
    textStack.translatesAutoresizingMaskIntoConstraints = false
    textStack.axis = .vertical
    textStack.spacing = 3
    textStack.alignment = .leading
    addSubview(textStack)

    chevron.translatesAutoresizingMaskIntoConstraints = false
    chevron.image = UIImage(systemName: "chevron.right",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
    chevron.tintColor = .tertiaryLabel
    chevron.contentMode = .scaleAspectFit
    addSubview(chevron)

    NSLayoutConstraint.activate([
      heightAnchor.constraint(greaterThanOrEqualToConstant: 68),

      iconBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
      iconBackground.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconBackground.widthAnchor.constraint(equalToConstant: 52),
      iconBackground.heightAnchor.constraint(equalToConstant: 52),

      iconView.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),

      textStack.leadingAnchor.constraint(equalTo: iconBackground.trailingAnchor, constant: 14),
      textStack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
      textStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
      textStack.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -10),

      chevron.trailingAnchor.constraint(equalTo: trailingAnchor),
      chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
      chevron.widthAnchor.constraint(equalToConstant: 14),
      chevron.heightAnchor.constraint(equalToConstant: 18)
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  @objc private func tapped() {
    onTap?()
  }

  override var isHighlighted: Bool {
    didSet {
      alpha = isHighlighted ? 0.55 : 1
    }
  }
}
#endif
