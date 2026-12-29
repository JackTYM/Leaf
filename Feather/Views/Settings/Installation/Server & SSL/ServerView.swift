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
	@State private var downloading = false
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
						downloading = true
						report = ""
						Task {
							defer { downloading = false }
							if ServerInstaller.hasCustomTLS {
								report = "Custom HTTPS files in Documents take priority. Move them out before downloading the Backloop pack."
								return
							}
							do { report = try await LocalHTTPSCheck.download() }
							catch { report = "Couldn’t download or validate the Backloop pack. Existing files were kept." }
						}
					} label: {
						if downloading {
							ProgressView("Downloading certificates…")
						} else {
							Label("Update SSL Certificates", systemImage: "arrow.down.doc")
						}
					}
					.disabled(testing || downloading)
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
					.disabled(testing || downloading)
					if !report.isEmpty {
						Text(report).font(.footnote).textSelection(.enabled)
					}
					if !lastAttempt.isEmpty {
						VStack(alignment: .leading, spacing: 4) {
							Text("Last Fully Local install").font(.subheadline.bold())
							Text(lastAttempt).font(.footnote).textSelection(.enabled)
						}
					}
					Text("Leaf downloads the shared Backloop pack on the first Fully Local install if needed. The archived certificate has expired and iOS may reject it. Custom files in Documents take priority.")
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
