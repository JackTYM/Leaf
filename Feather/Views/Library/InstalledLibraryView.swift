import SwiftUI
import CoreData
import AltSourceKit
import NimbleViews

struct InstalledApp: Identifiable {
	let id: String
	let name: String
	let version: String?
	let file: Signed?
	let sourceURL: URL?
	let sourceID: String
	var sourceVersion: String?
	var updateVersion: String? { sourceVersion ?? version }
	var receiptOnly = false

	static let sproutID = "io.github.jacktym.LeafHelper"
	static let sproutURL = URL(string: "\(SproutHandoff.scheme)://open")!

	@MainActor
	static func open(_ id: String) {
		if id == sproutID && UIApplication.shared.canOpenURL(sproutURL) {
			UIApplication.shared.open(sproutURL)
		} else {
			UIApplication.openApp(with: id)
		}
	}
}

struct InstalledLibraryView: View {
	@ObservedObject private var store = RepositoryStore.shared
	@ObservedObject private var repositories = SourcesViewModel.shared
	@FetchRequest(entity: AltSource.entity(), sortDescriptors: []) private var sources: FetchedResults<AltSource>
	@State private var search = ""
	@State private var showFiles = false
	@State private var checking = false
	@Environment(\.scenePhase) private var phase

	private var updates: [String: SourceAppProvenance] {
		var result: [String: SourceAppProvenance] = [:]
		for installed in store.installed {
			guard let url = installed.sourceURL,
				  let source = sources.first(where: { $0.sourceURL == url }),
				  let repo = repositories.sources[source],
				  let app = repo.apps.first(where: { $0.id == installed.sourceID }),
				  let info = SourceAppProvenance(sourceURL: url, repository: repo, app: app),
				  info.sourceAppDownloadURL != nil, info.isNewer(than: installed.updateVersion) else { continue }
			result[installed.id] = info
		}
		return result
	}

	var body: some View {
		let available = updates
		let visible = store.installed.filter {
			search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.id.localizedCaseInsensitiveContains(search)
		}
		let outdated = visible.filter { available[$0.id] != nil }
		let current = visible.filter { available[$0.id] == nil }
		NBNavigationView(.localized("Library")) {
			List {
				if !outdated.isEmpty {
					Section {
						ForEach(outdated) { app in
							row(app, update: available[app.id])
						}
					} header: {
						HStack {
							Text("Updates (\(outdated.count))").font(.title2.bold()).foregroundStyle(.primary)
							Spacer()
							if search.isEmpty && outdated.count > 1 {
								Button("Update All") { store.updateAll(available) }
									.font(.headline).buttonStyle(.borderless)
									.disabled(checking || !repositories.isFinished)
							}
						}
						.textCase(nil)
					}
				}
				if !current.isEmpty {
					Section {
						ForEach(current) { app in row(app, update: nil) }
					} header: {
						if !outdated.isEmpty {
							Text("Installed").font(.title2.bold()).foregroundStyle(.primary).textCase(nil)
						}
					}
				}
				if !checking && repositories.isFinished && search.isEmpty && sources.contains(where: { repositories.sources[$0] == nil }) {
					Label("Some sources couldn’t be checked. Pull down to retry.", systemImage: "exclamationmark.triangle")
						.font(.footnote).foregroundStyle(.secondary)
				}
			}
			.listStyle(.plain)
			.refreshable { await refresh() }
			.overlay {
				if visible.isEmpty {
					if checking {
						ProgressView("Checking for updates…")
					} else {
						Text(search.isEmpty ? "No installed apps found" : "No matching apps").foregroundStyle(.secondary)
					}
				}
			}
			.searchable(text: $search, placement: .platform())
			.toolbar {
				ToolbarItem(placement: .topBarTrailing) {
					Button { showFiles = true } label: {
						Label("IPA Files", systemImage: "folder")
					}
				}
			}
			.sheet(isPresented: $showFiles) { LibraryView() }
			.task { await refresh() }
			.onChange(of: phase) { phase in
				if phase == .active { Task { await refresh() } }
			}
		}
	}

	private func refresh() async {
		guard !checking else { return }
		checking = true
		defer { checking = false }
		store.refreshInstalled()
		await repositories.fetchSources(sources, refresh: true)
	}

	private func row(_ app: InstalledApp, update: SourceAppProvenance?) -> some View {
		HStack(spacing: 14) {
			if app.file == nil && app.id != Bundle.main.bundleIdentifier {
				Image(systemName: "leaf.fill").foregroundStyle(.green).font(.title)
					.frame(width: 54, height: 54).background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
			} else {
				FRAppIconView(app: app.file, size: 54).id(app.file?.uuid ?? app.id)
			}
			VStack(alignment: .leading, spacing: 4) {
				Text(app.name).font(.headline).lineLimit(1)
				if let version = update?.sourceAppVersion, let current = app.updateVersion {
					Text("\(current) → \(version)").font(.subheadline).foregroundStyle(.secondary)
				} else {
					Text(app.version ?? "Version unavailable").font(.subheadline).foregroundStyle(.secondary)
				}
			}
			Spacer()
			if let update {
				Button("Update") { store.start(update, previous: app.file) }
					.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
			} else if app.id != Bundle.main.bundleIdentifier {
				Button("Open") { InstalledApp.open(app.id) }
					.buttonStyle(.bordered).buttonBorderShape(.capsule)
			}
		}
		.padding(.vertical, 5)
		.swipeActions {
			if app.receiptOnly {
				Button("Remove from Library", role: .destructive) { store.forgetInstallation(app.id) }
			}
		}
	}
}
