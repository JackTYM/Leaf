//
//  ServerView.swift
//  Feather
//
//  Created by samara on 6.05.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct ServerView: View {
	@AppStorage("Feather.ipFix") private var _ipFix: Bool = false
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 0
	@AppStorage(LocalHTTPSCheck.lastAttempt) private var lastAttempt = ""
	@State private var report = ""
	@State private var testing = false
	private let _serverMethods: [String] = [.localized("Fully Local"), .localized("Semi Local")]
	
	// MARK: Body
	var body: some View {
		Group {
			Section {
				Picker(.localized("Server Type"), systemImage: "server.rack", selection: $_serverMethod) {
					ForEach(_serverMethods.indices, id: \.description) { index in
						Text(_serverMethods[index]).tag(index)
					}
				}
				Toggle(.localized("Only use localhost address"), systemImage: "lifepreserver", isOn: $_ipFix)
					.disabled(_serverMethod != 1)
			}
			
			if _serverMethod == 0 {
				Section("Fully Local") {
					Button {
						testing = true
						report = ""
						Task {
							report = await LocalHTTPSCheck.run()
							testing = false
						}
					} label: {
						if testing {
							ProgressView("Checking HTTPS…")
						} else {
							Label("Test Local HTTPS", systemImage: "stethoscope")
						}
					}
					.disabled(testing)
					if !report.isEmpty {
						Text(report).font(.footnote).textSelection(.enabled)
					}
					if !lastAttempt.isEmpty {
						VStack(alignment: .leading, spacing: 4) {
							Text("Last Fully Local install").font(.subheadline.bold())
							Text(lastAttempt).font(.footnote).textSelection(.enabled)
						}
					}
					Text("Fully Local requires an iOS-trusted certificate for a hostname that resolves to this device. Leaf looks for server.crt, server.pem and commonName.txt in its Documents folder. The previous certificate service has closed.")
						.font(.footnote).foregroundStyle(.secondary)
				}
			} else {
				Section {
					Text("Semi Local sends app metadata and the local download URL to api.palera.in. The IPA stays on this device.")
						.font(.footnote).foregroundStyle(.secondary)
				}
			}
		}
	}
}
