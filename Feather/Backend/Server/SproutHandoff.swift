import Foundation

struct SproutHandoff {
	static let scheme = "io.github.jacktym.leafhelper"
	static let leafID = "io.github.jacktym.Leaf"
	let port: Int
	let id: UUID

	init(port: Int, id: UUID) {
		self.port = port
		self.id = id
	}

	init?(link: URL) {
		guard let port = link.port, (4000...8000).contains(port),
			  let id = UUID(uuidString: link.lastPathComponent) else { return nil }
		self.init(port: port, id: id)
		guard link.absoluteString == self.link.absoluteString else { return nil }
	}

	var link: URL { URL(string: "\(Self.scheme)://update:\(port)/\(id)")! }
	var fileURL: URL { URL(string: "http://127.0.0.1:\(port)/\(id).ipa")! }
}
