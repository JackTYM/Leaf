import SwiftUI
import UniformTypeIdentifiers

@main
struct SproutApp: App {
	init() {
		UserDefaults.standard.register(defaults: ["Feather.serverMethod": 1, "Feather.ipFix": true])
	}

	var body: some Scene {
		WindowGroup { UpdateView() }
	}
}

struct UpdateView: View {
	@StateObject private var progress = InstallerStatusViewModel(isIdevice: false)
	@State private var installer: ServerInstaller?
	@State private var package: LeafPackage?
	@State private var picking = false
	private enum Stage { case idle, checking, ready, confirming, sending, sent, failed }
	@State private var stage = Stage.idle
	@State private var message = "Start an update in Leaf or choose a signed Leaf IPA from Files."
	@State private var transfer = UIBackgroundTaskIdentifier.invalid
	private var busy: Bool { stage == .checking || stage == .sending }

	var body: some View {
		NavigationStack {
			List {
				Section {
					VStack(spacing: 12) {
						Image(package == nil ? "Sprout" : "Leaf")
							.resizable().frame(width: 84, height: 84)
							.clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
							.accessibilityHidden(true)
						if let version = package?.version {
							Text("Leaf \(version)").font(.title2.bold())
						} else {
							Text("Update Leaf").font(.title2.bold())
						}
						Text(message).font(.subheadline).foregroundStyle(.secondary)
							.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
					}
					.frame(maxWidth: .infinity).padding(.vertical, 16)
					ViewThatFits(in: .horizontal) {
						HStack { status.fixedSize(); Spacer(); action.fixedSize() }
						VStack(alignment: .leading, spacing: 12) { status; action }
					}
					.fixedSize(horizontal: false, vertical: true)
				}
				Section {
					Button { picking = true } label: {
						Label("Choose Signed Update", systemImage: "folder")
					}
					.disabled(busy || stage == .confirming)
					if stage == .sent {
						Button { if let package { install(package) } } label: {
							Label("Retry Installation", systemImage: "arrow.clockwise")
						}
					}
					DisclosureGroup {
						Text("Semi Local sends the app name, version, bundle ID and local download URL to api.palera.in to create the install manifest. The IPA stays on this device.")
							.font(.footnote).foregroundStyle(.secondary)
					} label: {
						Label("Installation Privacy", systemImage: "hand.raised")
					}
				} footer: {
					Text("Sprout \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
				}
			}
			.navigationTitle("Sprout")
		}
		.tint(Color(uiColor: .systemGreen))
		.fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
			if case .success(let url) = result { receive(url) }
		}
		.onOpenURL(perform: receive)
		.onReceive(progress.$status) { status in
			switch status {
			case .sendingPayload:
				stage = .sending
				message = "Keep Sprout open while iOS receives the update."
			case .installing:
				endTransfer()
				stage = .sent
				message = "Wait for installation to finish on the Home Screen before opening Leaf."
			case .broken(let error): fail(error.localizedDescription)
			default: break
			}
		}
	}

	@ViewBuilder private var status: some View {
		switch stage {
		case .idle: Label("Waiting for Leaf", systemImage: "tray")
		case .checking: ProgressView("Checking update…")
		case .ready: Label("Ready", systemImage: "arrow.down.circle")
		case .confirming: Label("Awaiting approval", systemImage: "iphone")
		case .sending: ProgressView("Transferring…")
		case .sent: Label("Sent to iOS", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
		case .failed: Label("Update interrupted", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
		}
	}

	@ViewBuilder private var action: some View {
		if !busy {
			Group {
				if let package, stage != .sent {
					Button(stage == .confirming || stage == .failed ? "Try Again" : "Install") {
						install(package)
					}
				} else {
					Link("Open Leaf", destination: URL(string: "leaf://open")!)
				}
			}
			.font(.headline).buttonStyle(.bordered).buttonBorderShape(.capsule)
		}
	}

	private func fail(_ reason: String) {
		endTransfer()
		stage = .failed
		message = reason
	}

	private func receive(_ url: URL) {
		let handoff = SproutHandoff(link: url)
		guard !busy, url.isFileURL || handoff != nil else { return }
		stage = .checking
		endTransfer()
		installer = nil
		package = nil
		message = "Checking update…"
		Task {
			do {
				package = try await Task.detached {
					if let handoff {
						let session = URLSession(configuration: .ephemeral, delegate: LocalTransfer(), delegateQueue: nil)
						defer { session.invalidateAndCancel() }
						let (file, response) = try await session.download(from: handoff.fileURL)
						defer { try? FileManager.default.removeItem(at: file) }
						guard (response as? HTTPURLResponse)?.statusCode == 200 else {
							throw URLError(.badServerResponse)
						}
						return try Self.stage(file)
					}
					let access = url.startAccessingSecurityScopedResource()
					defer { if access { url.stopAccessingSecurityScopedResource() } }
					return try Self.stage(url)
				}.value
				stage = .ready
				message = "Only install updates you trust. iOS will verify the signature."
			} catch {
				stage = .failed
				message = handoff == nil
					? "Choose a signed Leaf update with the original bundle ID (io.github.jacktym.Leaf)."
					: "Couldn’t receive the update. Return to Leaf and use Share with Sprout."
			}
		}
	}

	nonisolated private static func stage(_ file: URL) throws -> LeafPackage {
		let copy = URL.temporaryDirectory.appendingPathComponent("Sprout.ipa")
		try? FileManager.default.removeItem(at: copy)
		try FileManager.default.copyItem(at: file, to: copy)
		return try LeafPackage(url: copy)
	}

	private func endTransfer() {
		if transfer != .invalid {
			UIApplication.shared.endBackgroundTask(transfer)
			transfer = .invalid
		}
	}

	private func install(_ package: LeafPackage) {
		do {
			if installer == nil {
				installer = try ServerInstaller(app: package, viewModel: progress)
			}
			guard let installer, let link = URL(string: installer.iTunesLinkExternal) else {
				throw URLError(.badURL)
			}
			installer.packageUrl = package.url
			endTransfer()
			transfer = UIApplication.shared.beginBackgroundTask { endTransfer() }
			stage = .confirming
			message = "Confirm the installation in iOS and keep Sprout open."
			UIApplication.shared.open(link) { opened in
				if !opened { fail("iOS couldn’t open the installer.") }
			}
		} catch {
			fail(error.localizedDescription)
		}
	}
}

private final class LocalTransfer: NSObject, URLSessionTaskDelegate {
	func urlSession(_ session: URLSession, task: URLSessionTask,
					willPerformHTTPRedirection response: HTTPURLResponse,
					newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
		completionHandler(nil)
	}
}
