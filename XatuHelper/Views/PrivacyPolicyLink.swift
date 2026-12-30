import SwiftUI

struct PrivacyPolicyLink: View {
    var showsIcon = false

    var body: some View {
        NavigationLink {
            PrivacyPolicyView()
        } label: {
            if showsIcon {
                Label {
                    Text("隐私政策")
                } icon: {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(.blue)
                }
            } else {
                Text("隐私政策")
            }
        }
    }
}

struct PrivacyPolicyView: View {
    private static let paragraphs: [String] = {
        guard let url = Bundle.main.url(forResource: "PrivacyPolicy", withExtension: "md"),
              let policy = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return policy.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if Self.paragraphs.isEmpty {
                    Text("暂时无法读取隐私政策。")
                        .foregroundStyle(.secondary)
                }
                ForEach(Self.paragraphs, id: \.self) { paragraph in
                    if paragraph.hasPrefix("#") {
                        Text(paragraph.trimmingCharacters(in: CharacterSet(charactersIn: "# ")))
                            .font(.headline)
                            .padding(.top, 4)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Text(.init(paragraph))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .xCard(cornerRadius: XRadius.card)
            .frame(maxWidth: 680)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 180)
            }
        }
        .navigationTitle("隐私政策")
        .navigationBarTitleDisplayMode(.inline)
    }
}
