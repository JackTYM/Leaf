import SwiftUI
import CoreData
import NimbleExtensions

struct RepositoryBatch: Identifiable {
	let id = UUID()
	let requests: [RepositoryInstall]
}

struct RepositoryInstall: Identifiable {
	let id = UUID()
	let source: SourceAppProvenance
	let installedID: String?
	let certificate: CertificatePair?
}

@MainActor
final class RepositoryStore: ObservableObject {
	static let shared = RepositoryStore()
	@Published var install: RepositoryBatch?

	@Published private(set) var installed: [InstalledApp] = []
	private var latest: [URL: [String: AppSourceMetadata]] = [:]

	private var history = InstallHistory.load(from: .standard) {
		didSet { if history != oldValue { history.save(to: .standard) } }
	}

	static func registered(_ scheme: String) -> Bool {
		guard let url = URL(string: scheme + "://open") else { return false }
		return UIApplication.shared.canOpenURL(url)
	}

	func availableScheme() -> String? {
		let schemes = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String] ?? []
		return history.availableScheme(in: schemes, registered: Self.registered)
	}

	private func receipt(for app: AppInfoPresentable, version: String, scheme: String? = nil) -> InstallReceipt {
		let source = Storage.shared.sourceMetadata(for: app)
		return InstallReceipt(version: version, name: app.name, fileID: app.uuid,
							  sourceURL: source?.sourceRepositoryURL ?? app.source,
							  sourceID: source?.sourceAppIdentifier, sourceVersion: source?.sourceAppVersion,
							  certificateID: (app as? Signed)?.certificate?.uuid, scheme: scheme)
	}

	func stage(_ app: Signed, scheme: String?) {
		guard let id = app.identifier, id != Bundle.main.bundleIdentifier, let version = app.version else { return }
		history.stage(receipt(for: app, version: version, scheme: scheme), for: id)
	}

	func installationFinished(_ app: AppInfoPresentable) {
		guard let id = app.identifier, let version = app.version, !version.isEmpty else { return }
		if let pending = history.pending[id], pending.fileID == app.uuid {
			history.confirm(pending, for: id)
		} else if history.confirmed[id]?.fileID != app.uuid {
			history.confirm(receipt(for: app, version: version), for: id)
		}
		refreshInstalled()
	}

	func pendingInstall(for source: SourceAppProvenance) -> InstallReceipt? {
		history.pending.values.first {
			$0.sourceURL == source.sourceRepositoryURL && $0.sourceID == source.sourceAppIdentifier
		}
	}

	func confirmInstall(_ receipt: InstallReceipt) {
		guard let id = history.pending.first(where: { $0.value == receipt })?.key else { return }
		history.confirm(receipt, for: id)
		refreshInstalled()
	}

	func forgetInstallation(_ id: String) {
		history.forget(id)
		refreshInstalled()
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

		history.reconcile(registered: Self.registered)
		var saved = history
		let grouped = Dictionary(grouping: files, by: { $0.identifier ?? "" })
		let sproutID = InstalledApp.sproutID
		var ids = Set(grouped.keys).union(saved.confirmed.keys)
		ids.insert(sproutID)
		if let ownID = Bundle.main.bundleIdentifier { ids.insert(ownID) }
		installed = ids.compactMap { id -> InstalledApp? in
			let isLeaf = id == Bundle.main.bundleIdentifier
			guard !id.isEmpty else { return nil }
			var reportedVersion: NSString?
			let visible = isLeaf || LeafIsInstalled(id, &reportedVersion) ||
				(id == sproutID && UIApplication.shared.canOpenURL(InstalledApp.sproutURL))
			var receipt = saved.confirmed[id]
			guard visible || receipt != nil else { return nil }
			var version = isLeaf ? Bundle.main.version : reportedVersion as String?
			if id == sproutID, version == nil {
				// Each Sprout release registers a scheme for its own marketing version.
				let prefix = SproutHandoff.scheme + ".v"
				let schemes = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String]
				if let scheme = schemes?.first(where: {
					$0.hasPrefix(prefix) && UIApplication.shared.canOpenURL(URL(string: "\($0)://open")!)
				}) {
					version = String(scheme.dropFirst(prefix.count))
				}
			}
			let copies = grouped[id] ?? []
			version = version ?? receipt?.version
			// Upgrade older version-only records while their signed files are still available.
			if !isLeaf, receipt?.fileID == nil, let version,
			   let match = copies.first(where: { $0.version == version }), saved.pending[id] == nil {
				let upgraded = self.receipt(for: match, version: version)
				saved.confirm(upgraded, for: id)
				receipt = upgraded
			}
			let matched = receipt?.version == version ? receipt : nil
			let file = matched?.fileID.flatMap { uuid in copies.first { $0.uuid == uuid } }
				?? copies.first { $0.version == version }
				?? (matched == nil ? copies.first : nil)
			let record = file?.uuid.flatMap { metadata[$0] }
			let official = id == SproutHandoff.leafID || id == sproutID
			let url = matched?.sourceURL ?? record?.sourceRepositoryURL ?? file?.source ??
				(official ? URL(string: "https://raw.githubusercontent.com/JackTYM/Leaf/main/app-repo.json") : nil)
			return InstalledApp(id: id, name: isLeaf ? Bundle.main.name : matched?.name ?? file?.name ?? (id == sproutID ? "Sprout" : id),
								version: version, file: file, sourceURL: url,
								sourceID: matched?.sourceID ?? record?.sourceAppIdentifier ?? id,
								sourceVersion: matched?.sourceVersion, receiptOnly: !visible)
		}.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
		history = saved
	}

	func installedApp(for source: SourceAppProvenance) -> InstalledApp? {
		installed.first { $0.sourceURL == source.sourceRepositoryURL && $0.sourceID == source.sourceAppIdentifier }
	}

	func hasUpdate(_ source: SourceAppProvenance) -> Bool {
		source.isNewer(than: installedApp(for: source)?.updateVersion)
	}

	func start(_ source: SourceAppProvenance, previous preferred: Signed? = nil) {
		guard install == nil else { return }
		install = RepositoryBatch(requests: [request(source, current: installedApp(for: source), preferred: preferred)])
	}

	func updateAll(_ updates: [String: SourceAppProvenance]) {
		guard install == nil else { return }
		let ordered = installed.sorted { $0.id != Bundle.main.bundleIdentifier && $1.id == Bundle.main.bundleIdentifier }
		let requests = ordered.compactMap { app in
			updates[app.id].map { request($0, current: app) }
		}
		if !requests.isEmpty { install = RepositoryBatch(requests: requests) }
	}

	private func request(_ source: SourceAppProvenance, current: InstalledApp?, preferred: Signed? = nil) -> RepositoryInstall {
		var previous = preferred ?? current?.file
		if current == nil, previous == nil, let uuid = latest[source.sourceRepositoryURL]?[source.sourceAppIdentifier]?.appUUID {
			let fetch: NSFetchRequest<Signed> = Signed.fetchRequest()
			fetch.predicate = NSPredicate(format: "uuid == %@", uuid)
			fetch.fetchLimit = 1
			previous = try? Storage.shared.context.fetch(fetch).first
		}
		var certificate = previous?.certificate
		if certificate == nil, let id = current?.id, let uuid = history.confirmed[id]?.certificateID {
			let fetch: NSFetchRequest<CertificatePair> = CertificatePair.fetchRequest()
			fetch.predicate = NSPredicate(format: "uuid == %@", uuid)
			fetch.fetchLimit = 1
			certificate = try? Storage.shared.context.fetch(fetch).first
		}
		return RepositoryInstall(source: source, installedID: current?.id ?? previous?.identifier, certificate: certificate)
	}
}

struct RepositoryInstallView: View {
	let batch: RepositoryBatch
	@State private var index = 0

	var body: some View {
		let request = batch.requests[index]
		VStack(spacing: 0) {
			if batch.requests.count > 1 {
				Text("\(request.source.sourceAppName ?? request.source.sourceAppIdentifier) · \(index + 1) of \(batch.requests.count)")
					.font(.subheadline.weight(.medium)).lineLimit(1).padding(.top, 18)
			}
			RepositoryInstallStep(request: request) {
				guard batch.requests[index].id == request.id, index + 1 < batch.requests.count else { return }
				index += 1
			}
			.id(request.id)
		}
		.presentationDetents([.height(batch.requests.count > 1 ? 280 : 240)])
		.presentationDragIndicator(.visible)
	}
}

private struct RepositoryInstallStep: View {
	let request: RepositoryInstall
	let onSuccess: () -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var signed: Signed?
	@State private var installScheme: String?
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
				InstallPreviewView(app: signed, installScheme: installScheme, onSuccess: onSuccess)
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
			  let certificate = request.certificate ?? Storage.shared.getCertificate(for: index)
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
		if let identifier = request.installedID {
			options.appIdentifier = identifier
		}
		let signer = SigningHandler(app: imported, options: options)
		signer.appCertificate = certificate
		if !options.removeURLScheme, (options.appIdentifier ?? imported.identifier) != Bundle.main.bundleIdentifier {
			signer.installScheme = RepositoryStore.shared.availableScheme()
		}
		do {
			try await signer.copy()
			try await signer.modify()
		} catch {
			try? await signer.clean()
			throw error
		}
		let result: Signed = try lookup(signer.uuid)
		if options.post_deleteAppAfterSigned { Storage.shared.deleteApp(for: imported) }
		RepositoryStore.shared.stage(result, scheme: signer.installScheme)
		installScheme = signer.installScheme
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
