//
//  VariedTabbarView.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import SwiftUI

struct VariedTabbarView: View {
	@ObservedObject private var store = RepositoryStore.shared
	
	@FetchRequest(
		entity: AppSourceMetadata.entity(),
		sortDescriptors: [NSSortDescriptor(key: "createdAt", ascending: true)],
		predicate: NSPredicate(format: "appKind == %@", SourceLinkedAppKind.signed.rawValue)
	) private var records: FetchedResults<AppSourceMetadata>

	var body: some View {
		Group {
			if #available(iOS 18, *) {
				ExtendedTabbarView()
			} else {
				TabbarView()
			}
		}
		.onAppear { store.refresh(records) }
		.onChange(of: records.map(\.appUUID)) { _ in store.refresh(records) }
		.sheet(item: $store.install) { request in
			RepositoryInstallView(request: request)
		}
	}
}
