//
//  Server+TLS.swift
//  feather
//
//  Created by samara on 22.08.2024.
//  Copyright © 2024 Lakr Aream. All Rights Reserved.
//  ORIGINALLY LICENSED UNDER GPL-3.0, MODIFIED FOR USE FOR FEATHER
//

import Foundation
import NIOSSL
import NIOTLS
import Vapor
import SystemConfiguration.CaptiveNetwork

// MARK: - Class extension: TLS/Setup
extension ServerInstaller {
	// MARK: Setup
	static let env: Environment = {
		var env = try! Environment.detect()
		try! LoggingSystem.bootstrap(from: &env)
		return env
	}()
	
	func setupApp(port: Int) throws -> Application {
		let app = Application(Self.env)
		app.threadPool = .init(numberOfThreads: 1)
		
		if getServerMethod() != 1 {
			if let tls = try Self.tls() {
				app.http.server.configuration.tlsConfiguration = tls
			}
		}
		
		app.http.server.configuration.hostname = sni()
		app.http.server.configuration.tcpNoDelay = true
		let loopback = sni() == "127.0.0.1" || sni() == Self.backloopHost
		app.http.server.configuration.address = .hostname(loopback ? "127.0.0.1" : "0.0.0.0", port: port)
		app.http.server.configuration.port = port
		app.routes.defaultMaxBodySize = "128mb"
		app.routes.caseInsensitive = false
		
		return app
	}
	
	// MARK: Files/IP
	func sni() -> String {
		let localhost = "127.0.0.1"
		
		if getServerMethod() == 1 {
			return !self.getIPFix()
				? (Self.getLocalAddress() ?? localhost)
				: localhost
		} else {
			return Self.readCommonName() ?? localhost
		}
	}
	
	static func tls() throws -> TLSConfiguration? {
		guard
			let crt = Self.getUrl("server", ext: "crt"),
			let pem = Self.getUrl("server", ext: "pem")
		else {
			return nil
		}
		
		return try TLSConfiguration.makeServerConfiguration(
			certificateChain: NIOSSLCertificate.fromPEMFile(crt.path).map {
				NIOSSLCertificateSource.certificate($0)
			},
			privateKey: .privateKey(
				try NIOSSLPrivateKey(file: pem.path, format: .pem)
			)
		)
	}
	
	static let backloopHost = "leaf.backloop.dev"

	static func readCommonName() -> String? {
		guard let url = Self.getUrl("commonName", ext: "txt") else {
			return nil
		}
		
		let name = try? String(contentsOf: url, encoding: .utf8)
			.trimmingCharacters(in: .whitespacesAndNewlines)
		// The pack supplies a certificate pattern, not a DNS hostname.
		return name == "*.backloop.dev" ? backloopHost : name
	}
}

extension ServerInstaller {
	static var hasTLSFiles: Bool {
		getUrl("server", ext: "crt") != nil && getUrl("server", ext: "pem") != nil &&
			getUrl("commonName", ext: "txt") != nil
	}

	static var managedTLS: URL {
		URL.applicationSupportDirectory.appendingPathComponent("LeafHTTPS", isDirectory: true)
	}

	// Never combine a user-supplied certificate with a downloaded key.
	static var hasCustomTLS: Bool {
		["server.crt", "server.pem", "commonName.txt"].contains {
			FileManager.default.fileExists(atPath: URL.documentsDirectory.appendingPathComponent($0).path)
		}
	}

	static func getUrl(_ name: String, ext: String) -> URL? {
		let directory = hasCustomTLS ? URL.documentsDirectory : managedTLS
		let url = directory.appendingPathComponent("\(name).\(ext)")
		if FileManager.default.fileExists(atPath: url.path) { return url }
		return hasCustomTLS ? nil : Bundle.main.url(forResource: name, withExtension: ext)
	}

	static func getLocalAddress() -> String? {
		var address: String?
		var ifaddr: UnsafeMutablePointer<ifaddrs>?
		
		if getifaddrs(&ifaddr) == 0 {
			var ptr = ifaddr
			while ptr != nil {
				let interface = ptr!.pointee
				let addrFamily = interface.ifa_addr.pointee.sa_family
				
				if addrFamily == UInt8(AF_INET) {
					
					let name = String(cString: interface.ifa_name)
					if name == "en0" {
						
						var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
						if getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
						               &hostname, socklen_t(hostname.count),
						               nil, socklen_t(0), NI_NUMERICHOST) == 0 {
							address = String(cString: hostname)
						}
						
					}
				}
				ptr = ptr!.pointee.ifa_next
			}
			freeifaddrs(ifaddr)
		}
		
		return address
	}
}
