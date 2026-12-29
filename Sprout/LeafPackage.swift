import Foundation
import ZIPFoundation

struct LeafPackage {
	let identifier: String? = "io.github.jacktym.Leaf"
	let name: String? = "Leaf"
	let version: String?
	let url: URL

	init(url: URL) throws {
		self.url = url
		let archive = try Archive(url: url, accessMode: .read)
		let manifests = archive.filter { entry in
			let parts = entry.path.components(separatedBy: "/")
			return parts.count == 3 && parts[0] == "Payload" &&
				parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
		}
		guard manifests.count == 1, let entry = manifests.first,
			  entry.type == .file, entry.uncompressedSize <= 1048576 else {
			throw CocoaError(.fileReadCorruptFile)
		}
		var data = Data()
		let checksum = try archive.extract(entry) { chunk in
			guard data.count + chunk.count <= 1048576 else { throw CocoaError(.fileReadCorruptFile) }
			data.append(chunk)
		}
		guard checksum == entry.checksum,
			  let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
			  info["CFBundleIdentifier"] as? String == identifier,
			  let version = info["CFBundleShortVersionString"] as? String,
			  !version.isEmpty, version.range(of: #"^[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil else {
			throw CocoaError(.fileReadCorruptFile)
		}
		self.version = version
	}
}

typealias AppInfoPresentable = LeafPackage
