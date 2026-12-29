//
//  AboutView.swift
//  Feather
//
//  Created by samara on 30.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - Extension: Model
extension AboutView {
	struct CreditsModel: Codable, Hashable {
		let name: String?
		let desc: String?
		let github: String
	}
}

// MARK: - View
struct AboutView: View {
	private let _credits: [CreditsModel] = [
		.init(name: "C (@claration)", desc: "Creator of Feather", github: "claration"),
		.init(name: "Asami", desc: "Feather developer", github: "Nyasami"),
		.init(name: "Lakhan Lothiyi", desc: "AltStore sources in Feather", github: "llsc12"),
		.init(name: "JackTYM", desc: "Leaf fork maintainer", github: "JackTYM"),
	]
	
	static let sponsorURL = URL(string: "https://github.com/sponsors/claration")!
	private let pngURL = URL(string: "https://sponsors.claration.dev/sponsors.png")!
	
	// MARK: Body
	var body: some View {
		NBList(.localized("About")) {
			Section {
				VStack {
					FRAppIconView(size: 72)
					
					Text(Bundle.main.name)
						.font(.largeTitle)
						.bold()
						.foregroundStyle(Color.accentColor)
					
					HStack(spacing: 4) {
						Text(.localized("Version"))
						Text(Bundle.main.version)
					}
					.font(.footnote)
					.foregroundStyle(.secondary)
				}
			}
			.frame(maxWidth: .infinity)
			.listRowBackground(EmptyView())
			
			Section {
				Text("Leaf is JackTYM’s independent fork of Feather, the iOS app manager created by @claration. Leaf builds on Feather’s signing and installation tools so you can find updates in Library and tap Update to start the whole process.")
				Link("Leaf on GitHub", destination: URL(string: "https://github.com/JackTYM/Leaf")!)
				Link("Original Feather project", destination: URL(string: "https://github.com/claration/feather")!)
				Link("GPL-3.0 license", destination: URL(string: "https://github.com/JackTYM/Leaf/blob/main/LICENSE")!)
			}

			NBSection(.localized("Credits")) {
				ForEach(_credits, id: \.github) { credit in
					_credit(name: credit.name, desc: credit.desc, github: credit.github)
				}
				.transition(.slide)
			}
			
			NBSection(.localized("Sponsors")) {
				Link("Sponsor Feather’s creator", destination: Self.sponsorURL)
				Text("Donations go directly to @claration. Thank you to everyone who supports Feather and makes projects like Leaf possible.")
					.foregroundStyle(.secondary)
					.padding(.vertical, 2)
				AsyncImage(url: pngURL) { phase in
					switch phase {
					case .empty:
						ProgressView()
							.frame(maxWidth: .infinity)
							.frame(height: 120)
					case .success(let image):
						image
							.resizable()
							.scaledToFit()
							.frame(maxWidth: .infinity)
							.listRowInsets(EdgeInsets())
					case .failure:
						EmptyView()
					@unknown default:
						EmptyView()
					}
				}
			}
		}
	}
}

// MARK: - Extension: view
extension AboutView {
	@ViewBuilder
	private func _credit(
		name: String?,
		desc: String?,
		github: String
	) -> some View {
		Button {
			UIApplication.open("https://github.com/\(github)")
		} label: {
			HStack {
				FRIconCellView(
					title: name ?? github,
					subtitle: desc ?? "",
					iconUrl: URL(string: "https://github.com/\(github).png")!,
					size: 45,
					isCircle: true
				)
				
				Image(systemName: "arrow.up.right")
					.foregroundColor(.secondary.opacity(0.65))
			}
		}
	}
}
