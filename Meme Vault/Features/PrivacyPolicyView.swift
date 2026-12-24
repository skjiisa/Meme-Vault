import SwiftUI

struct PrivacyPolicyButton: View {
    @State private var showingPolicy = false

    var body: some View {
        Button("Privacy Policy") { showingPolicy = true }
            .sheet(isPresented: $showingPolicy) {
                PrivacyPolicyView()
            }
    }
}

struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    static func makeViewController() -> UIViewController {
        UIHostingController(rootView: PrivacyPolicyView())
    }

    // The synchronized group links to the repository's policy. Xcode copies
    // its contents into the app so reading the policy needs no connection.
    private static let paragraphs: [String] = {
        guard let url = Bundle.main.url(forResource: "PRIVACY", withExtension: "md"),
              let policy = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return policy.components(separatedBy: "\n\n")
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // The navigation title replaces the Markdown document title.
                    ForEach(Self.paragraphs.dropFirst().indices, id: \.self) { index in
                        let paragraph = Self.paragraphs[index]
                        if paragraph.hasPrefix("## ") {
                            Text(paragraph.dropFirst(3))
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                        } else {
                            Text((try? AttributedString(markdown: paragraph)) ?? AttributedString(paragraph))
                        }
                    }

                    Link("View Privacy Policy on GitHub",
                         destination: URL(string: "https://github.com/skjiisa/Meme-Vault/blob/main/PRIVACY.md")!)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .textSelection(.enabled)
            }
            .navigationTitle("Privacy Policy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
