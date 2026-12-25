import Foundation

struct PocketLink {
  let server: URL
  let version: String

  init?(_ link: URL) {
    let parts = link.absoluteString.components(separatedBy: "/")
    guard parts.count == 6, parts[0] == "pocketgo:", parts[1].isEmpty, parts[2] == "open",
          let port = UInt16(parts[4]), port >= 1024, String(port) == parts[4],
          ["0.8.0", "0.4.0"].contains(parts[5]) else { return nil }

    let ip = parts[3].components(separatedBy: ".").compactMap { UInt8($0) }
    guard ip.count == 4, ip.map({ String($0) }).joined(separator: ".") == parts[3],
          ip[0] == 10 || (ip[0] == 172 && (16...31).contains(ip[1])) ||
          ip.starts(with: [192, 168]) || ip == [127, 0, 0, 1],
          let url = URL(string: "http://\(parts[3]):\(port)") else { return nil }
    server = url
    version = parts[5]
  }
}
