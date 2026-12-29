import SwiftUI
import CoreData
import NimbleExtensions

struct RepositoryInstall: Identifiable {
	let id = UUID()
	let source: SourceAppProvenance
	let previous: Signed?
}

@MainActor
final class RepositoryStore: ObservableObject {
	static let shared = RepositoryStore()
	@Published var install: RepositoryInstall?

	@Published private(set) var installed: [InstalledApp] = []
	private var latest: [URL: [String: AppSourceMetadata]] = [:]

	func installationFinished(_ identifier: String?, version: String?) {
		refreshInstalled()
		guard let identifier else { return }
		func isCurrent() -> Bool {
			installed.contains { $0.id == identifier && $0.version == version }
		}
		guard !isCurrent() else { return }
		Task {
			// The installer can finish before iOS registers the app and its URL scheme.
			for delay in [300, 800, 1800] {
				try? await Task.sleep(for: .milliseconds(delay))
				refreshInstalled()
				if isCurrent() { return }
			}
		}
	}

	func refreshInstalled() {
		let fetch: NSFetchRequest<Signed> = Signed.fetchRequest()
		fetch.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
		guard let files = try? Storage.shared.context.fetch(fetch) else { return }
		var metadata: [String: AppSourceMetadata] = [:]
		latest = [:]
		for record in Storage.shared.getSourceMetadata() where record.appKind == SourceLinkedAppKind.signed.rawValue {
			guard let uuid = record.appUUID, let url = record.sourceRepositoryURL,
				  let id = record.sourceAppIdentifier else { continue }
			metadata[uuid] = record
			latest[url, default: [:]][id] = record
		}

		let grouped = Dictionary(grouping: files, by: { $0.identifier ?? "" })
		let sproutID = InstalledApp.sproutID
		var ids = Set(grouped.keys)
		ids.insert(sproutID)
		if let ownID = Bundle.main.bundleIdentifier { ids.insert(ownID) }
		installed = ids.compactMap { id -> InstalledApp? in
			let isLeaf = id == Bundle.main.bundleIdentifier
			guard !id.isEmpty else { return nil }
			var reportedVersion: NSString?
			guard isLeaf || LeafIsInstalled(id, &reportedVersion) ||
				(id == sproutID && UIApplication.shared.canOpenURL(InstalledApp.sproutURL)) else { return nil }
			let version = isLeaf ? Bundle.main.version : reportedVersion as String?
			let copies = grouped[id] ?? []
			let file = copies.first { $0.version == version } ?? copies.first
			let record = file?.uuid.flatMap { metadata[$0] }
			let official = id == SproutHandoff.leafID || id == sproutID
			let url = record?.sourceRepositoryURL ?? file?.source ??
				(official ? URL(string: "https://raw.githubusercontent.com/JackTYM/Leaf/main/app-repo.json") : nil)
			return InstalledApp(id: id, name: isLeaf ? Bundle.main.name : file?.name ?? (id == sproutID ? "Sprout" : id),
								version: version, file: file, sourceURL: url,
								sourceID: record?.sourceAppIdentifier ?? id)
		}.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
	}

	func installedApp(for source: SourceAppProvenance) -> InstalledApp? {
		installed.first { $0.sourceURL == source.sourceRepositoryURL && $0.sourceID == source.sourceAppIdentifier }
	}

	func hasUpdate(_ source: SourceAppProvenance) -> Bool {
		source.isNewer(than: installedApp(for: source)?.version)
	}

	func start(_ source: SourceAppProvenance, previous preferred: Signed? = nil) {
		guard install == nil else { return }
		var previous = preferred ?? installedApp(for: source)?.file
		if previous == nil, let uuid = latest[source.sourceRepositoryURL]?[source.sourceAppIdentifier]?.appUUID {
			let fetch: NSFetchRequest<Signed> = Signed.fetchRequest()
			fetch.predicate = NSPredicate(format: "uuid == %@", uuid)
			fetch.fetchLimit = 1
			previous = try? Storage.shared.context.fetch(fetch).first
		}
		install = RepositoryInstall(source: source, previous: previous)
	}
}

struct RepositoryInstallView: View {
	let request: RepositoryInstall
	@Environment(\.dismiss) private var dismiss
	@State private var signed: Signed?
	private enum Stage: String {
		case downloading = "Downloading…"
		case unpacking = "Unpacking…"
		case signing = "Signing…"
	}
	@State private var status = Stage.downloading
	@State private var failure: String?

	var body: some View {
		ZStack {
			if let signed {
				InstallPreviewView(app: signed)
			} else {
				VStack(spacing: 12) {
					Text(request.source.sourceAppName ?? request.source.sourceAppIdentifier).font(.headline)
					if let failure {
						Text(failure).multilineTextAlignment(.center)
						Button("Close") { dismiss() }
					} else {
						ProgressView(status.rawValue)
					}
				}
				.padding()
			}
		}
		.presentationDetents([.height(240)])
		.presentationDragIndicator(.visible)
		.interactiveDismissDisabled(status == .signing && signed == nil && failure == nil)
		.task {
			do { try await prepare() }
			catch { failure = error.localizedDescription }
		}
	}

	@MainActor
	private func prepare() async throws {
		let source = request.source
		guard let url = source.sourceAppDownloadURL else { throw URLError(.badURL) }
		var options = OptionsManager.shared.options
		let index = UserDefaults.standard.integer(forKey: "feather.selectedCert")
		guard options.signingOption == .default,
			  let certificate = request.previous?.certificate ?? Storage.shared.getCertificate(for: index)
		else {
			failure = "Select a signing certificate and use default signing in Settings, or use Download Only and sign manually in Library → IPA Files."
			return
		}

		let (file, response) = try await URLSession.shared.download(from: url)
		defer { try? FileManager.default.removeItem(at: file) }
		guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
			throw URLError(.badServerResponse)
		}
		try Task.checkCancellation()
		status = .unpacking
		let ipa = file.appendingPathExtension("ipa")
		try FileManager.default.moveItem(at: file, to: ipa)
		defer { try? FileManager.default.removeItem(at: ipa) }
		let unpack = AppFileHandler(file: ipa, sourceProvenance: source)
		do {
			try await unpack.copy()
			try await unpack.extract()
			try Task.checkCancellation()
			guard let payload = unpack.uniqueWorkDirPayload,
				  let appURL = FileManager.default.getPath(in: payload, for: "app"),
				  Bundle(url: appURL)?.bundleIdentifier == source.sourceAppIdentifier else {
				failure = "The downloaded app’s bundle identifier doesn’t match the repository."
				try? await unpack.clean()
				return
			}
			try await unpack.move()
			try await unpack.addToDatabase()
		} catch {
			try? await unpack.clean()
			throw error
		}

		let imported: Imported = try lookup(unpack.uuid)
		try Task.checkCancellation()
		status = .signing
		options.applyDefaults(for: imported, certificate: certificate)
		if let identifier = request.previous?.identifier {
			options.appIdentifier = identifier
		}
		let signer = SigningHandler(app: imported, options: options)
		signer.appCertificate = certificate
		do {
			try await signer.copy()
			try await signer.modify()
		} catch {
			try? await signer.clean()
			throw error
		}
		let result: Signed = try lookup(signer.uuid)
		if options.post_deleteAppAfterSigned { Storage.shared.deleteApp(for: imported) }
		signed = result
	}

	@MainActor
	private func lookup<T: NSManagedObject>(_ uuid: String) throws -> T {
		let fetch = T.fetchRequest()
		fetch.predicate = NSPredicate(format: "uuid == %@", uuid)
		fetch.fetchLimit = 1
		guard let app = try Storage.shared.context.fetch(fetch).first as? T else {
			throw CocoaError(.fileNoSuchFile)
		}
		return app
	}
}
