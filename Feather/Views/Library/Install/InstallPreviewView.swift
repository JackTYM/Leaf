//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss

	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false
	@AppStorage("Feather.installationMethod") private var _installationMethod: Int = 0
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 0
	@State private var _isWebviewPresenting = false
	@State private var progressTask: Task<Void, Never>?
	
	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel
	@State private var installer: ServerInstaller?
	@State private var updateFile: URL?
	@State private var missingTLS = false
	@State private var retryPackage: URL?
	@State private var certificateTask: Task<Void, Never>?
	@State private var certificateIssue = ""
	
	@State var isSharing: Bool
	
	private let installScheme: String?
	private let onSuccess: (() -> Void)?
	@State private var unconfirmed = false
	@State private var previousVersion: String?

	init(app: AppInfoPresentable, isSharing: Bool = false, installScheme: String? = nil, onSuccess: (() -> Void)? = nil) {
		self.onSuccess = onSuccess
		self.installScheme = installScheme
		self.app = app
		self.isSharing = isSharing
		let viewModel = InstallerStatusViewModel(isIdevice: UserDefaults.standard.integer(forKey: "Feather.installationMethod") == 1)
		self._viewModel = StateObject(wrappedValue: viewModel)
	}
	
	// MARK: Body
	var body: some View {
		let cornerRadius = {
			if #available(iOS 26.0, *) {
				28.0
			} else {
				10.5
			}
		}()
		
		ZStack {
			if certificateTask != nil {
				ProgressView("Downloading SSL certificates…")
			} else if unconfirmed, let server = installer, let package = server.packageUrl {
				VStack(spacing: 10) {
					Text("\(app.name ?? "App") \(app.version ?? "")").font(.headline)
					Text(server.getServerMethod() == 1
						 ? "Semi Local sent the IPA. Leaf couldn’t verify installation."
						 : "Fully Local sent the IPA. Leaf couldn’t verify installation.")
						.font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
					HStack {
						Button("Retry Install") {
							retryPackage = package
							unconfirmed = false
							viewModel.installProgress = 0
							#if !targetEnvironment(macCatalyst)
							BackgroundAudioManager.shared.start()
							#endif
							retryServer(semiLocal: server.getServerMethod() == 1)
						}
						.buttonStyle(.borderedProminent)
						ShareLink(item: package) { Label("Export IPA", systemImage: "square.and.arrow.up") }
							.buttonStyle(.bordered)
					}
					Button("Close") { dismiss() }
				}
				.padding(.horizontal)
			} else if let updateFile {
				VStack(spacing: 12) {
					Text("Update Leaf with Sprout").font(.headline)
					Text("Confirm the update in Sprout. If it didn’t open, use the share sheet or install Sprout from the Leaf source.")
						.font(.footnote).multilineTextAlignment(.center)
					ShareLink(item: updateFile) { Label("Share with Sprout", systemImage: "square.and.arrow.up") }
						.buttonStyle(.borderedProminent)
				}
				.padding()
			} else {
				InstallProgressView(app: app, viewModel: viewModel)
				_status()
				_button()
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
		.background(Color(UIColor.secondarySystemBackground))
		.cornerRadius(cornerRadius)
		.padding()
		.sheet(isPresented: $_isWebviewPresenting) {
			if let installer { SafariRepresentableView(url: installer.pageEndpoint).ignoresSafeArea() }
		}
		.onReceive(viewModel.$status) { newStatus in
			if let installer {
				let method = installer.getServerMethod() == 1 ? "Semi Local" : "Fully Local"
				switch newStatus {
				case .sendingManifest: LocalHTTPSCheck.record("\(method) · iOS requested the manifest.")
				case .sendingPayload: LocalHTTPSCheck.record("\(method) · iOS requested the IPA.")
				case .installing: LocalHTTPSCheck.record("\(method) · IPA sent. Waiting for installation.")
				case .completed(.success): LocalHTTPSCheck.record("\(method) · Installer reported completion.")
				case .completed(.failure), .broken:
					LocalHTTPSCheck.record(unconfirmed ? "\(method) · IPA sent. Installation unconfirmed." : "\(method) · Transfer or installation failed.")
				default: break
				}
			}
			if case .completed(.success) = newStatus {
				RepositoryStore.shared.installationFinished(app)
				onSuccess?()
			}
			if _installationMethod == 0 {
				if case .sendingPayload = newStatus, installer?.getServerMethod() == 1 {
					_isWebviewPresenting = false
				}
				
				if case .installing = newStatus {
					if progressTask == nil {
						progressTask = startInstallProgressPolling(
							bundleID: app.identifier!,
							viewModel: viewModel
						)
					}
				}
				
				switch newStatus {
				case .completed, .broken(_):
					progressTask?.cancel()
					progressTask = nil
					#if !targetEnvironment(macCatalyst)
					BackgroundAudioManager.shared.stop()
					#endif
				default:
					break
				}
			}
		}
		.task(id: installer?.id) {
			guard let id = installer?.id, installer?.getServerMethod() == 0 else { return }
			do { try await Task.sleep(for: .seconds(15)) } catch { return }
			manifestFailed(id, message: "iOS didn’t request the manifest within 15 seconds. Check the HTTPS certificate and hostname.")
		}
		.alert("Fully Local couldn’t start", isPresented: $missingTLS) {
			if retryPackage != nil {
				Button("Retry Fully Local") { retryServer(semiLocal: false) }
				Button("Use Semi Local Once") { retryServer(semiLocal: true) }
			} else {
				Button("Use Semi Local") {
					_serverMethod = 1
					_install()
				}
			}
			Button("Cancel", role: .cancel) { dismiss() }
		} message: {
			Text("\(certificateIssue) See Settings → Installation for details. Semi Local sends app metadata and the local download URL to api.palera.in for the install manifest. The IPA stays on your device.")
		}
		.task(id: updateFile) {
			if let updateFile, app.identifier == SproutHandoff.leafID {
				await SproutTransfer.send(updateFile)
				#if !targetEnvironment(macCatalyst)
				// Sprout now serves the IPA. Let iOS suspend Leaf for replacement.
				BackgroundAudioManager.shared.stop()
				#endif
			}
		}
		.onAppear { if updateFile == nil { _install() } }
		
		#if !targetEnvironment(macCatalyst)
		.onAppear {
			if updateFile == nil { BackgroundAudioManager.shared.start() }
		}
		#endif
		
		.onDisappear {
			certificateTask?.cancel()
			certificateTask = nil
			RepositoryStore.shared.refreshInstalled()
			progressTask?.cancel()
			progressTask = nil
			
			#if !targetEnvironment(macCatalyst)
			BackgroundAudioManager.shared.stop()
			#endif
		}
	}
	
	@ViewBuilder
	private func _status() -> some View {
		Label(viewModel.statusLabel, systemImage: viewModel.statusImage)
			.padding()
			.labelStyle(.titleAndIcon)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
			.animation(.smooth, value: viewModel.statusImage)
	}
	
	@ViewBuilder
	private func _button() -> some View {
		ZStack {
			if viewModel.isCompleted {
				Button {
					InstalledApp.open(app.identifier ?? "")
				} label: {
					NBButton("Open", systemImage: "", style: .text)
				}
				.padding()
				.compatTransition()
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
		.animation(.easeInOut(duration: 0.3), value: viewModel.isCompleted)
	}
	
	@MainActor
	private func startServer(_ package: URL, semiLocalRetry: Bool = false) throws {
		previousVersion = installedVersion()
		let server = try ServerInstaller(app: app, viewModel: viewModel, semiLocalRetry: semiLocalRetry)
		server.packageUrl = package
		installer = server
		viewModel.status = .ready
		guard server.getServerMethod() == 0 else {
			LocalHTTPSCheck.record("Semi Local started. Waiting for the IPA request.")
			_isWebviewPresenting = true
			return
		}
		LocalHTTPSCheck.record("Fully Local · Server started. Waiting for the manifest request.")
		let id = server.id
		UIApplication.shared.open(URL(string: server.iTunesLink)!) { opened in
			if !opened { manifestFailed(id, message: "iOS declined to open the installation link.") }
		}
	}

	@MainActor
	private func manifestFailed(_ id: UUID, message: String) {
		guard let server = installer, server.id == id, case .ready = viewModel.status else { return }
		retryPackage = server.packageUrl
		installer = nil
		LocalHTTPSCheck.record(message)
		certificateIssue = message
		missingTLS = true
	}

	private func retryServer(semiLocal: Bool) {
		guard let retryPackage else { return }
		do {
			try startServer(retryPackage, semiLocalRetry: semiLocal)
			self.retryPackage = nil
		} catch {
			viewModel.status = .broken(error)
			UIAlertController.showAlertWithOk(title: .localized("Install"), message: error.localizedDescription) {
				dismiss()
			}
		}
	}

	private func _install() {
		let selfUpdate = !isSharing && app.identifier == Bundle.main.bundleIdentifier
		let canOpenSprout = selfUpdate && app.identifier == SproutHandoff.leafID &&
			UIApplication.shared.canOpenURL(InstalledApp.sproutURL)
		let handoff = selfUpdate && (canOpenSprout || _installationMethod == 0)
		let fullyLocal = !isSharing && !handoff && _installationMethod == 0 && _serverMethod == 0
		if fullyLocal && !ServerInstaller.hasTLSFiles {
			guard certificateTask == nil else { return }
			if ServerInstaller.hasCustomTLS {
				certificateIssue = "The custom HTTPS files in Documents are incomplete."
				LocalHTTPSCheck.record(certificateIssue)
				missingTLS = true
				return
			}
			certificateTask = Task { @MainActor in
				defer { certificateTask = nil }
				do {
					let result = try await LocalHTTPSCheck.download()
					guard !Task.isCancelled else { return }
					LocalHTTPSCheck.record(result)
					_install()
				} catch {
					guard !Task.isCancelled else { return }
					certificateIssue = "Couldn’t download or validate the Backloop pack."
					LocalHTTPSCheck.record(certificateIssue)
					missingTLS = true
				}
			}
			return
		}

		if fullyLocal { LocalHTTPSCheck.record("Preparing the IPA.") }
		Task.detached {
			do {
				let handler = await ArchiveHandler(app: app, viewModel: viewModel)
				try await handler.move()
				
				let packageUrl = try await handler.archive()
				
				if handoff {
					let file = packageUrl.deletingLastPathComponent().appendingPathComponent("Leaf.leafupdate")
					try FileManager.default.moveItem(at: packageUrl, to: file)
					await MainActor.run { updateFile = file }
				} else if await !isSharing {
					if await _installationMethod == 0 {
						try await MainActor.run {
							do {
								try startServer(packageUrl)
							} catch {
								if fullyLocal { LocalHTTPSCheck.record("Local server setup failed. Run Test Local HTTPS.") }
								throw error
							}
						}
					} else if await _installationMethod == 1 {
						let handler = await InstallationProxy(viewModel: viewModel)
						try await handler.install(at: packageUrl, suspend: app.identifier == Bundle.main.bundleIdentifier!)
					}
				} else {
					let package = try await handler.moveToArchive(packageUrl, shouldOpen: !_useShareSheet)
					
					if await !_useShareSheet {
						await MainActor.run {
							dismiss()
						}
					} else {
						if let package {
							await MainActor.run {
								dismiss()
								UIActivityViewController.show(activityItems: [package])
							}
						}
					}
				}
			} catch {
				await progressTask?.cancel()
				
				await MainActor.run {
					UIAlertController.showAlertWithOk(
						title: .localized("Install"),
						message: String(describing: error),
						action: {
							HeartbeatManager.shared.start(true)
							dismiss()
						}
					)
				}
			}
		}
	}
	
	@MainActor
	private func installedVersion() -> String? {
		guard let id = app.identifier else { return nil }
		var version: NSString?
		return LeafIsInstalled(id, &version) ? version as String? : nil
	}

	@MainActor
	private func verified(_ scheme: String, ended: Bool) -> Bool {
		if RepositoryStore.registered(scheme) { return true }
		// An existing copy of the same version cannot prove a reinstall succeeded.
		guard ended, let target = app.version, !target.isEmpty, target != previousVersion else { return false }
		return installedVersion() == target
	}

	private func startInstallProgressPolling(
		bundleID: String,
		viewModel: InstallerStatusViewModel
	) -> Task<Void, Never> {

		Task.detached(priority: .background) {
			var hasStarted = false
			var deadline = Date().addingTimeInterval(180)

			while !Task.isCancelled {
				let rawProgress = await UIApplication.installProgress(for: bundleID) ?? 0.0

				if rawProgress > 0 {
					hasStarted = true
				}

				let progress = await hasStarted
					? _normalizeInstallProgress(rawProgress)
					: 0.0

				Logger.misc.info("Install progress for \(bundleID): \(progress)")

				await MainActor.run {
					viewModel.installProgress = progress
				}

				let ended = hasStarted && rawProgress == 0
				if let installScheme {
					// Progress returns to zero on failure too. Wait for this build’s marker.
					if await !verified(installScheme, ended: ended) {
						if ended { deadline = min(deadline, Date().addingTimeInterval(15)) }
						if Date() >= deadline {
							await MainActor.run {
								unconfirmed = true
								viewModel.status = .broken(URLError(.timedOut))
							}
							break
						}
						try? await Task.sleep(for: .milliseconds(250))
						continue
					}
				}
				if ended || installScheme != nil {
					await MainActor.run {
						viewModel.installProgress = 1.0
						viewModel.status = .completed(.success(()))
					}
					break
				}

				try? await Task.sleep(for: .milliseconds(50))
			}
		}
	}

	private func _normalizeInstallProgress(_ rawProgress: Double) -> Double {
		min(1.0, max(0.0, (rawProgress - 0.6) / 0.3))
	}
}
