//
//  VariedTabbarView.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import SwiftUI
import CoreData

struct VariedTabbarView: View {
	@Environment(\.scenePhase) private var phase
	@ObservedObject private var store = RepositoryStore.shared
	
	@FetchRequest(entity: Signed.entity(), sortDescriptors: [])
	private var files: FetchedResults<Signed>

	var body: some View {
		Group {
			if #available(iOS 18, *) {
				ExtendedTabbarView()
			} else {
				TabbarView()
			}
		}
		.onAppear { store.refreshInstalled() }
		.onChange(of: files.map(\.uuid)) { _ in store.refreshInstalled() }
		.onChange(of: phase) { if $0 == .active { store.refreshInstalled() } }
		.sheet(item: $store.install) { request in
			RepositoryInstallView(request: request)
		}
	}
}
