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
	@State private var message = "Start a Leaf update in Leaf, or choose a signed Leaf IPA from Files."
	@State private var busy = false
	@State private var transfer = UIBackgroundTaskIdentifier.invalid

	var body: some View {
		VStack(spacing: 20) {
			Image(systemName: "leaf.fill").font(.system(size: 64)).foregroundStyle(.green)
			Text("Sprout").font(.largeTitle.bold())
			Text(message).multilineTextAlignment(.center)
			if busy { ProgressView() }
			if let package {
				Button("Install Leaf \(package.version ?? "")") { install(package) }
					.buttonStyle(.borderedProminent)
				Text("Only install updates you trust. Semi Local sends the app name, version, bundle ID and local download URL to api.palera.in to create the install manifest. The IPA stays on this device.")
					.font(.footnote).foregroundStyle(.secondary)
			}
			Button("Choose signed update") { picking = true }
			Link("Open Leaf", destination: URL(string: "leaf://open")!)
		}
		.padding(28)
		.disabled(busy)
		.tint(.green)
		.fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
			if case .success(let url) = result { receive(url) }
		}
		.onOpenURL(perform: receive)
		.onReceive(progress.$status) { status in
			switch status {
			case .sendingPayload: message = "Sending Leaf to iOS…"
			case .installing: endTransfer(); message = "Update transferred. Wait for iOS to finish before opening Leaf."
			case .broken(let error): endTransfer(); message = error.localizedDescription
			default: break
			}
		}
	}

	private func receive(_ url: URL) {
		let handoff = SproutHandoff(link: url)
		guard !busy, url.isFileURL || handoff != nil else { return }
		busy = true
		endTransfer()
		installer = nil
		package = nil
		message = "Checking update…"
		Task {
			defer { busy = false }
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
				message = "Ready to install. iOS will verify the signature."
			} catch {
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
			message = "Confirm the installation in iOS and keep Sprout open."
			UIApplication.shared.open(link) { opened in
				if !opened { endTransfer(); message = "iOS couldn’t open the installer." }
			}
		} catch {
			message = error.localizedDescription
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
