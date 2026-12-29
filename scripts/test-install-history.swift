// swiftc Feather/Backend/Storage/InstallHistory.swift scripts/test-install-history.swift -o /tmp/leaf-history && /tmp/leaf-history
import Foundation

@main
enum InstallHistoryTests {
	static func main() throws {
		let start = Date()
		var tracker = InstallProgressTracker(now: start)
		tracker.observe(0.75, at: start)
		tracker.observe(nil, at: start.addingTimeInterval(1))
		precondition(abs(tracker.fraction - 0.5) < 0.001)
		precondition(!tracker.timedOut(at: start.addingTimeInterval(20)))
		tracker.observe(0.7, at: start.addingTimeInterval(21))
		precondition(abs(tracker.fraction - 0.5) < 0.001)
		precondition(!tracker.timedOut(at: start.addingTimeInterval(65)))
		tracker.observe(0.85, at: start.addingTimeInterval(170))
		precondition(!tracker.timedOut(at: start.addingTimeInterval(190)))
		tracker.observe(0, at: start.addingTimeInterval(191))
		tracker.observe(nil, at: start.addingTimeInterval(240))
		precondition(tracker.timedOut(at: start.addingTimeInterval(252)))
		precondition(InstallProgressTracker(now: start).timedOut(at: start.addingTimeInterval(181)))

		let suite = "LeafTests." + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }

		let plist = try Data(contentsOf: URL(fileURLWithPath: "Feather/Resources/Info.plist"))
		let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as! [String: Any]
		let schemes = info["LSApplicationQueriesSchemes"] as! [String]
		precondition(schemes.count <= 25 && Set(schemes).count == schemes.count)

		let id = "com.example.client.custom"
		defaults.set([id: "1.0"], forKey: "Leaf.completedInstalls")
		var history = InstallHistory.load(from: defaults)
		precondition(history.confirmed[id]?.version == "1.0")

		let first = history.availableScheme(in: schemes) { _ in false }!
		let release = InstallReceipt(version: "1.1", name: "Client", fileID: "A",
									 sourceURL: URL(string: "https://example.com/apps.json"), sourceID: "com.example.client",
									 sourceVersion: "2.0", certificateID: "cert", scheme: first)
		history.stage(release, for: id)
		history.reconcile { _ in false }
		precondition(history.confirmed[id]?.version == "1.0")
		history.save(to: defaults)
		history = InstallHistory.load(from: defaults)
		precondition(history.pending[id] == release)
		history.reconcile { $0 == first }
		precondition(history.confirmed[id] == release && history.pending.isEmpty)

		let next = history.availableScheme(in: schemes) { _ in false }!
		precondition(next != first)
		history.stage(InstallReceipt(version: "1.2", scheme: next), for: id)
		history.reconcile { $0 == first }
		precondition(history.confirmed[id] == release)
		precondition(history.availableScheme(in: [first, next]) { _ in false } == nil)
		precondition(history.availableScheme(in: schemes) { _ in true } == nil)
		history.stage(InstallReceipt(version: "1.3"), for: id)
		history.reconcile { _ in true }
		precondition(history.confirmed[id] == release)
		history.confirm(InstallReceipt(version: "1.3"), for: id)
		history.save(to: defaults)
		precondition(InstallHistory.load(from: defaults).confirmed[id]?.version == "1.3")
		history.forget(id)
		precondition(history.pending.isEmpty && history.confirmed.isEmpty)
		print("Install history tests passed")
	}
}
