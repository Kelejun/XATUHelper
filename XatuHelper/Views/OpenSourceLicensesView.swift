import SwiftUI

struct OpenSourceLicensesLink: View {
    var showsIcon = false

    var body: some View {
        NavigationLink {
            OpenSourceLicensesView()
        } label: {
            if showsIcon {
                Label {
                    Text("开源许可与致谢")
                } icon: {
                    Image(systemName: "doc.text.fill")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("开源许可与致谢")
            }
        }
    }
}

struct OpenSourceLicensesView: View {
    @State private var query = ""

    private static let cachedIndex: SchoolIndexDocument? = try? UniversalImportCatalog.loadBundledIndex()
    private static let cachedLicenseText: String = (try? UniversalImportCatalog.loadBundledUpstreamLicense()) ?? ""
    private static let cachedContributors: [ContributorAttribution] = {
        guard let index = cachedIndex else { return [] }
        return UniversalImportCatalog.aggregatedContributors(from: index)
    }()

    private var filteredContributors: [ContributorAttribution] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return Self.cachedContributors }
        return Self.cachedContributors.filter { contributor in
            contributor.name.lowercased().contains(needle) ||
            contributor.schools.contains { $0.lowercased().contains(needle) }
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 160)

            List {
            Section("开源项目与许可") {
                if let url = URL(string: "https://github.com/ShiGuangSchedule/shiguang_warehouse") {
                    Link(destination: url) {
                        LabeledContent("ShiGuangSchedule/shiguang_warehouse", value: "MIT")
                    }
                }
                if let metadata = Self.cachedIndex?.metadata {
                    LabeledContent(
                        "索引范围",
                        value: "\(metadata.schoolCount) 所高校 · \(metadata.adapterCount) 个入口"
                    )
                    LabeledContent("参考版本", value: String(metadata.sourceCommit.prefix(7)))
                }
                NavigationLink("查看 MIT 许可证原文") {
                    UpstreamLicenseDetailView(licenseText: Self.cachedLicenseText)
                }
            }

            Section {
                if filteredContributors.isEmpty {
                    Text("没有匹配的贡献者记录")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredContributors) { contributor in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(contributor.name)
                                    .font(.body.weight(.medium))
                                Spacer()
                                Text("\(contributor.adapterCount) 项")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(contributor.schools.joined(separator: "、"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } header: {
                Text("高校适配贡献者（\(filteredContributors.count)）")
            } footer: {
                Text("名单由内置高校索引自动聚合生成，感谢所有为高校教务适配做出贡献的开发者。")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        }
        .navigationTitle("开源许可与致谢")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "搜索贡献者或学校")
    }
}

private struct UpstreamLicenseDetailView: View {
    let licenseText: String

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 160)

            ScrollView {
                Text(licenseText.isEmpty ? "暂时无法读取许可证内容。" : licenseText)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .xCard()
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("MIT 许可证")
        .navigationBarTitleDisplayMode(.inline)
    }
}
