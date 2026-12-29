import Foundation

struct InstallReceipt: Codable, Equatable {
	let version: String
	var name: String?
	var fileID: String?
	var sourceURL: URL?
	var sourceID: String?
	var sourceVersion: String?
	var certificateID: String?
	var scheme: String?
}

struct InstallHistory: Codable, Equatable {
	private(set) var confirmed: [String: InstallReceipt] = [:]
	private(set) var pending: [String: InstallReceipt] = [:]

	static func load(from defaults: UserDefaults) -> Self {
		if let data = defaults.data(forKey: "Leaf.installHistory"),
		   let history = try? JSONDecoder().decode(Self.self, from: data) { return history }
		var history = Self()
		let legacy = defaults.dictionary(forKey: "Leaf.completedInstalls") as? [String: String] ?? [:]
		history.confirmed = legacy.mapValues { InstallReceipt(version: $0) }
		return history
	}

	func save(to defaults: UserDefaults) {
		guard let data = try? JSONEncoder().encode(self) else { return }
		defaults.set(data, forKey: "Leaf.installHistory")
	}

	// Never reuse a live marker for the next version, even for the same bundle ID.
	func availableScheme(in schemes: [String], registered: (String) -> Bool) -> String? {
		let reserved = Set(pending.values.compactMap(\.scheme) + confirmed.values.compactMap(\.scheme))
		return schemes.first { $0.hasPrefix("io.github.jacktym.leaf.install.") &&
			!reserved.contains($0) && !registered($0) }
	}

	mutating func stage(_ receipt: InstallReceipt, for id: String) {
		pending[id] = receipt
	}

	mutating func confirm(_ receipt: InstallReceipt, for id: String) {
		confirmed[id] = receipt
		pending[id] = nil
	}

	mutating func reconcile(registered: (String) -> Bool) {
		for (id, receipt) in pending {
			if let scheme = receipt.scheme, registered(scheme) { confirm(receipt, for: id) }
		}
	}

	mutating func forget(_ id: String) {
		confirmed[id] = nil
		pending[id] = nil
	}
}

struct InstallProgressTracker {
	private var peak = 0.0
	private var lastAdvance: Date
	private var missingSince: Date?

	init(now: Date) { lastAdvance = now }

	var fraction: Double { min(1, max(0, (peak - 0.6) / 0.3)) }
	var hasStarted: Bool { peak > 0 }

	mutating func observe(_ progress: Double?, at now: Date) {
		guard let progress, progress > 0 else {
			if hasStarted && missingSince == nil { missingSince = now }
			return
		}
		missingSince = nil
		if progress > peak {
			peak = progress
			lastAdvance = now
		}
	}

	func timedOut(at now: Date) -> Bool {
		if let missingSince { return now.timeIntervalSince(missingSince) >= 60 }
		return now.timeIntervalSince(lastAdvance) >= 180
	}
}
