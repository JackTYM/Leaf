import Foundation
import NIOSSL
import Vapor

@MainActor
enum LocalHTTPSCheck {
	static let lastAttempt = "Leaf.lastLocalInstall"

	static func record(_ stage: String) {
		let time = Date.now.formatted(date: .abbreviated, time: .standard)
		UserDefaults.standard.set("\(time) · \(stage)", forKey: lastAttempt)
	}

	private struct Pack: Decodable {
		struct Info: Decodable {
			struct Domains: Decodable { let commonName: String }
			let domains: Domains
		}
		let info: Info
		let cert: String
		let key1: String
		let key2: String
	}

	static func download() async throws -> String {
		guard !ServerInstaller.hasCustomTLS else { throw CocoaError(.fileWriteFileExists) }
		let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
		defer { session.invalidateAndCancel() }
		let url = URL(string: "https://backloop.dev/pack.json")!
		let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 15))
		try Task.checkCancellation()
		guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 65536 else {
			throw URLError(.badServerResponse)
		}
		let pack = try JSONDecoder().decode(Pack.self, from: data)
		let host = pack.info.domains.commonName
		guard host == "*.backloop.dev", !ServerInstaller.hasCustomTLS else { throw URLError(.badServerResponse) }
		let key = pack.key1 + pack.key2
		let certificates = try NIOSSLCertificate.fromPEMBytes(Array(pack.cert.utf8))
		guard let leaf = certificates.first else { throw URLError(.cannotDecodeContentData) }
		let configuration = try TLSConfiguration.makeServerConfiguration(
			certificateChain: certificates.map { .certificate($0) },
			privateKey: .privateKey(NIOSSLPrivateKey(bytes: Array(key.utf8), format: .pem))
		)
		_ = try NIOSSLContext(configuration: configuration)

		let manager = FileManager.default
		let destination = ServerInstaller.managedTLS
		let staging = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
		try manager.createDirectory(at: staging, withIntermediateDirectories: true)
		defer { try? manager.removeItem(at: staging) }
		for (file, value) in [("server.crt", pack.cert), ("server.pem", key), ("commonName.txt", host)] {
			try Data(value.utf8).write(to: staging.appendingPathComponent(file), options: .atomic)
		}
		if manager.fileExists(atPath: destination.path) {
			_ = try manager.replaceItemAt(destination, withItemAt: staging)
		} else {
			try manager.moveItem(at: staging, to: destination)
		}
		let expiry = Date(timeIntervalSince1970: Double(leaf.notValidAfter))
		return expiry < Date() ? "Downloaded. Certificate expired \(expiry.formatted()). iOS may reject it." :
			"Downloaded. Certificate expires \(expiry.formatted())."
	}

	static func run() async -> String {
		var lines = [String]()
		for (name, ext) in [("server", "crt"), ("server", "pem"), ("commonName", "txt")] {
			let file = name + "." + ext
			guard let url = ServerInstaller.getUrl(name, ext: ext) else {
				lines.append("\(file) — missing")
				continue
			}
			let location = ServerInstaller.hasCustomTLS ? "Documents" :
				(url.path.hasPrefix(ServerInstaller.managedTLS.path + "/") ? "Downloaded" : "App bundle")
			lines.append("\(file) — \(location)")
		}
		if let crt = ServerInstaller.getUrl("server", ext: "crt") {
			guard let cert = try? NIOSSLCertificate.fromPEMFile(crt.path).first else {
				return (lines + ["Couldn’t read a PEM certificate."]).joined(separator: "\n")
			}
			let start = Date(timeIntervalSince1970: Double(cert.notValidBefore))
			let end = Date(timeIntervalSince1970: Double(cert.notValidAfter))
			if start > Date() { lines.append("Not valid until \(start.formatted()).") }
			lines.append(end < Date() ? "Expired \(end.formatted())." : "Expires \(end.formatted()).")
		}
		if ServerInstaller.readCommonName()?.hasPrefix("*.") == true {
			lines.append("Wildcard hostname. Testing the literal address used by the installer.")
		}
		if ServerInstaller.hasTLSFiles {
			lines.append(await probe())
		} else {
			lines.append("HTTPS test skipped. Leaf needs all three files.")
		}
		return lines.joined(separator: "\n")
	}

	private static func probe() async -> String {
		guard let host = ServerInstaller.readCommonName(), !host.isEmpty else {
			return "Couldn’t read a hostname from commonName.txt."
		}
		let port = Int.random(in: 4000...8000)
		var endpoint = URLComponents()
		endpoint.scheme = "https"
		endpoint.host = host
		endpoint.port = port
		endpoint.path = "/health"
		guard host.range(of: #"^(\*\.)?[a-zA-Z0-9.-]+$"#, options: .regularExpression) != nil,
			  let url = endpoint.url else {
			return "Invalid hostname in commonName.txt."
		}
		let app: Application
		do {
			guard let tls = try ServerInstaller.tls() else { return "Missing TLS configuration." }
			app = try await Application.make(ServerInstaller.env)
			app.http.server.configuration.tlsConfiguration = tls
		} catch {
			return "Couldn’t load the certificate and private key or initialize the server."
		}

		let token = UUID().uuidString
		app.get("health") { _ in token }
		let result: String
		do {
			try await app.server.start(address: .hostname("127.0.0.1", port: port))
			result = await request(url, expected: token)
			await app.server.shutdown()
		} catch {
			result = "Couldn’t start local HTTPS. Check the certificate and key match, then retry."
		}
		try? await app.asyncShutdown()
		return result
	}

	private static func request(_ url: URL, expected: String) async -> String {
		let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
		defer { session.invalidateAndCancel() }
		do {
			let (body, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 8))
			guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200,
				  body == Data(expected.utf8) else {
				return "HTTPS reached a different endpoint. Check the hostname’s DNS."
			}
			return "Local HTTPS passed. The iOS installer was not invoked."
		} catch let error as URLError {
			let reason: String
			switch error.code {
			case .cannotFindHost, .dnsLookupFailed: reason = "Hostname lookup failed."
			case .cannotConnectToHost, .timedOut: reason = "Couldn’t reach the local server."
			case .serverCertificateHasBadDate, .serverCertificateNotYetValid: reason = "Invalid certificate dates."
			case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot: reason = "iOS didn’t trust the certificate."
			case .secureConnectionFailed: reason = "TLS negotiation failed."
			default: reason = "HTTPS request failed."
			}
			return "Server started. \(reason) (\(error.code.rawValue))"
		} catch {
			return "Server started. HTTPS request failed."
		}
	}
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
	func urlSession(_ session: URLSession, task: URLSessionTask,
					willPerformHTTPRedirection response: HTTPURLResponse,
					newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
		completionHandler(nil)
	}
}
