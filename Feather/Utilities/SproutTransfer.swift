import UIKit
import Vapor

enum SproutTransfer {
	@MainActor
	static func send(_ file: URL) async {
		let handoff = SproutHandoff(port: Int.random(in: 4000...8000), id: UUID())
		guard UIApplication.shared.canOpenURL(handoff.link),
			  let server = try? await Application.make(ServerInstaller.env) else { return }

		let (events, finished) = AsyncStream<Void>.makeStream()
		server.get(.constant(handoff.fileURL.lastPathComponent)) { request in
			request.fileio.streamFile(at: file.path) { _ in finished.finish() }
		}
		do {
			try await server.server.start(address: .hostname("127.0.0.1", port: handoff.port))
			if !Task.isCancelled, await UIApplication.shared.open(handoff.link) {
				let timeout = Task {
					try? await Task.sleep(for: .seconds(45))
					finished.finish()
				}
				for await _ in events {}
				timeout.cancel()
			}
			await server.server.shutdown()
		} catch {
			// The share sheet remains available if the local transfer cannot start.
		}
		try? await server.asyncShutdown()
	}
}
