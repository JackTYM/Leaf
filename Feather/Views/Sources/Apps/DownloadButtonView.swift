//
//  DownloadButtonView.swift
//  Feather
//
//  Created by samsam on 7/25/25.
//

import SwiftUI
import Combine
import AltSourceKit
import NimbleViews

struct DownloadButtonView: View {
	let sourceURL: URL?
	let source: ASRepository?
	let app: ASRepository.App
	@ObservedObject private var downloadManager = DownloadManager.shared

	@ObservedObject private var store = RepositoryStore.shared
	@State private var pendingInstall: InstallReceipt?
	@State private var downloadProgress: Double = 0
	@State private var cancellable: AnyCancellable?

	var body: some View {
		ZStack {
			if let currentDownload = downloadManager.getDownload(by: app.currentUniqueId) {
				ZStack {
					Circle()
						.trim(from: 0, to: downloadProgress)
						.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
						.rotationEffect(.degrees(-90))
						.frame(width: 31, height: 31)
						.animation(.smooth, value: downloadProgress)

					Image(systemName: downloadProgress >= 0.75 ? "archivebox" : "square.fill")
						.foregroundStyle(.tint)
						.font(.footnote).bold()
				}
				.onTapGesture {
					if downloadProgress <= 0.75 {
						downloadManager.cancelDownload(currentDownload)
					}
				}
				.compatTransition()
			} else {
				let sourceInfo = _sourceProvenance()
				let installed = sourceInfo.flatMap { store.installedApp(for: $0) }
				let needsUpdate = sourceInfo.map { store.hasUpdate($0) } ?? false
				Button {
					if let installed, !needsUpdate {
						InstalledApp.open(installed.id)
					} else if let sourceInfo {
						store.start(sourceInfo)
					} else {
						downloadOnly()
					}
				} label: {
					Text(needsUpdate ? "Update" : installed != nil ? "Open" : sourceInfo != nil ? "Install" : .localized("Get"))
						.lineLimit(0)
						.font(.headline.bold())
						.foregroundStyle(Color.accentColor)
						.padding(.horizontal, 24)
						.padding(.vertical, 6)
						.background(Color(uiColor: .quaternarySystemFill))
						.clipShape(Capsule())
				}
				.buttonStyle(.borderless)
				.disabled(app.currentDownloadUrl == nil && installed == nil)
				.contextMenu {
					if let sourceInfo, installed != nil, !needsUpdate {
						Button("Reinstall") { store.start(sourceInfo) }
					}
					if let sourceInfo, let receipt = store.pendingInstall(for: sourceInfo) {
						Button("Mark \(receipt.version) as Installed") { pendingInstall = receipt }
					}
					Button("Download Only") { downloadOnly() }
				}
				.compatTransition()
			}
		}
		.alert("Confirm Installation", isPresented: Binding(
			get: { pendingInstall != nil },
			set: { if !$0 { pendingInstall = nil } }
		), presenting: pendingInstall) { receipt in
			Button("Mark as Installed") { store.confirmInstall(receipt) }
			Button("Cancel", role: .cancel) {}
		} message: { receipt in
			Text("Only confirm if you opened \(receipt.name ?? "the app") \(receipt.version) on your Home Screen. Leaf will use this version to check for updates.")
		}
		.onAppear(perform: setupObserver)
		.onDisappear { cancellable?.cancel() }
		.onChange(of: downloadManager.downloads.description) { _ in
			setupObserver()
		}
		.animation(.easeInOut(duration: 0.3), value: downloadManager.getDownload(by: app.currentUniqueId) != nil)
	}

	private func downloadOnly() {
		guard let url = app.currentDownloadUrl else { return }
		_ = downloadManager.startDownload(from: url, id: app.currentUniqueId, sourceProvenance: _sourceProvenance())
	}

	private func setupObserver() {
		cancellable?.cancel()
		guard let download = downloadManager.getDownload(by: app.currentUniqueId) else {
			downloadProgress = 0
			return
		}
		downloadProgress = download.overallProgress

		let publisher = Publishers.CombineLatest(
			download.$progress,
			download.$unpackageProgress
		)

		cancellable = publisher.sink { _, _ in
			downloadProgress = download.overallProgress
		}
	}
	
	private func _sourceProvenance() -> SourceAppProvenance? {
		guard let source else { return nil }
		return SourceAppProvenance(sourceURL: sourceURL, repository: source, app: app)
	}
}
