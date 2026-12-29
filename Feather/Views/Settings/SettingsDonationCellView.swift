//
//  SettingsDonationCellView.swift
//  Feather
//
//  Created by samara on 30.04.2025.
//

#if !NIGHTLY && !DEBUG
	import SwiftUI

	struct SettingsDonationCellView: View {
		var body: some View {
			Section {
				Link(destination: AboutView.sponsorURL) {
					Label("Sponsor Feather’s creator", systemImage: "heart.fill")
				}
			} footer: {
				Text("Leaf is JackTYM’s independent fork of Feather. Donations go directly to @claration, the original developer of Feather.")
			}
		}
	}
#endif
