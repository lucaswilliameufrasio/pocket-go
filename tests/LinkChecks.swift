import Foundation

@main
struct LinkChecks {
  static func main() throws {
    for address in ["10.0.0.1", "172.31.255.1", "192.168.1.2", "127.0.0.1"] {
      let url = URL(string: "pocketgo://open/\(address)/8081/0.8.0")!
      precondition(PocketLink(url)?.server.absoluteString == "http://\(address):8081")
    }
    for path in [
      "172.32.0.1/8081/0.8.0", "10.0.0.256/8081/0.8.0", "010.0.0.1/8081/0.8.0",
      "192.168.1.2@outside.example/8081/0.8.0", "192.168.1.2/65536/0.8.0",
      "192.168.1.2/8081/0.8.0?x=y", "192.168.1.2/8081/0.7.0",
    ] {
      let url = URL(string: "pocketgo://open/\(path)")!
      precondition(PocketLink(url) == nil, path)
    }
  }
}
