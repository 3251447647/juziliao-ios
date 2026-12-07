import SwiftUI
import UIKit

/// 邀请好友：邀请码 / 链接、邀请统计、阶梯奖励与邀请记录。
///
/// 注意：发现页另有一个轻量的 `InviteView`，为避免同名冲突，本页类型命名为
/// `MeInviteView`，作为「我的 - 邀请好友」的完整入口。
struct MeInviteView: View {
    @EnvironmentObject private var app: AppState

    @State private var summary: InviteSummary?
    @State private var records: [InviteRecord] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var loadingMore = false
    @State private var hasMore = true

    private let pageSize = 30

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if loading && summary == nil {
                    OCLoadingView(text: "正在加载邀请信息").padding(.top, 60)
                } else if let errorText, summary == nil {
                    OCErrorView(message: errorText) {
                        Task { await loadAll() }
                    }
                    .padding(.top, 40)
                } else if let summary {
                    inviteCard(summary)
                    statsCard(summary)
                    rewardsCard(summary)
                    recordsSection(summary)
                }
                Spacer(minLength: 20)
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("邀请好友")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await loadAll() }
        .task {
            if summary == nil { await loadAll() }
        }
    }

    // MARK: - 邀请码

    private func inviteCard(_ summary: InviteSummary) -> some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("我的邀请码")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)

                HStack(spacing: 10) {
                    Text(summary.code.isEmpty ? "—" : summary.code)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(OCTheme.primary)
                        .tracking(2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Spacer(minLength: 4)
                    Button {
                        copy(summary.code, tip: "邀请码已复制")
                    } label: {
                        Text("复制")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(OCTheme.primary)
                            .padding(.horizontal, 13)
                            .frame(height: 30)
                            .background(OCTheme.primary.opacity(0.1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(summary.code.isEmpty)
                }

                OCDivider(inset: 0)

                Text("邀请链接")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)

                HStack(spacing: 8) {
                    Text(summary.link.isEmpty ? "暂未生成邀请链接" : summary.link)
                        .font(.system(size: 12.5))
                        .foregroundColor(summary.link.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if !summary.link.isEmpty {
                        ShareLink(item: shareText(summary)) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(OCTheme.primary)
                                .frame(width: 32, height: 30)
                                .background(OCTheme.primary.opacity(0.1))
                                .clipShape(Capsule())
                        }
                    }
                }

                OCPrimaryButton(title: "分享给好友", enabled: !summary.code.isEmpty || !summary.link.isEmpty) {
                    UIPasteboard.general.string = shareText(summary)
                    app.showToast("邀请文案已复制，可粘贴给好友")
                }
            }
            .padding(16)
        }
    }

    private func shareText(_ summary: InviteSummary) -> String {
        var lines = ["我在橘子聊，快来找我玩！"]
        if !summary.code.isEmpty { lines.append("邀请码（我的橘子号）：\(summary.code)") }
        if !summary.link.isEmpty { lines.append(summary.link) }
        return lines.joined(separator: "\n")
    }

    // MARK: - 统计

    private func statsCard(_ summary: InviteSummary) -> some View {
        OCSectionCard {
            HStack(spacing: 0) {
                statCell(value: summary.verifiedCount, label: "已成功邀请")
                divider
                statCell(value: summary.pendingCount, label: "待验证")
                divider
                statCell(value: summary.totalRewardGranted, label: "已获奖励")
            }
            .padding(.vertical, 16)
        }
    }

    private func statCell(value: Int, label: String) -> some View {
        VStack(spacing: 3) {
            Text("\(value)")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundColor(OCTheme.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(width: 0.5, height: 30)
    }

    // MARK: - 阶梯奖励

    private func rewardsCard(_ summary: InviteSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("阶梯奖励")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if summary.totalRewardGranted > 0 {
                    Text("已发放 \(summary.totalRewardGranted) 份")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)

            OCSectionCard {
                VStack(spacing: 0) {
                    if summary.rewards.isEmpty {
                        Text("暂无奖励活动，邀请好友同样计入邀请记录")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(summary.rewards) { tier in
                            rewardRow(tier)
                            if tier.id != summary.rewards.last?.id { OCDivider() }
                        }
                    }
                }
            }
        }
    }

    private func rewardRow(_ tier: InviteRewardTier) -> some View {
        HStack(spacing: 10) {
            OCIconTile(
                icon: tier.isVip ? "crown.fill" : "number.circle.fill",
                tint: tier.isVip ? OCTheme.gold : OCTheme.pretty,
                size: 38
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(tier.threshold > 0 ? "邀请满 \(tier.threshold) 人" : "邀请好友")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.text)
                Text(tier.rewardText)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 6)
            if tier.granted {
                Text("已发放")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
            } else {
                Text(tier.progressText.isEmpty ? "待达成" : tier.progressText)
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    // MARK: - 邀请记录

    private func recordsSection(_ summary: InviteSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("邀请记录")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if summary.totalCount > 0 {
                    Text("共 \(summary.totalCount) 人")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 4)

            if records.isEmpty {
                OCSectionCard {
                    OCEmptyState(
                        icon: "gift",
                        title: "还没有邀请记录",
                        subtitle: "把邀请码分享给好友，好友注册后就会出现在这里"
                    )
                }
            } else {
                OCSectionCard {
                    VStack(spacing: 0) {
                        ForEach(records) { record in
                            NavigationLink {
                                UserProfileView(userId: record.user.id)
                            } label: {
                                recordRow(record)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if record.id == records.last?.id, hasMore, !loadingMore {
                                    Task { await loadMore() }
                                }
                            }
                            if record.id != records.last?.id { OCDivider(inset: 68) }
                        }
                        if loadingMore {
                            OCLoadingView(text: "加载中…")
                        } else if !hasMore {
                            Text("没有更多了")
                                .font(.system(size: 11))
                                .foregroundColor(OCTheme.tertiaryText)
                                .padding(.vertical, 10)
                        }
                    }
                }
            }
        }
    }

    private func recordRow(_ record: InviteRecord) -> some View {
        HStack(spacing: 12) {
            OCAvatar(url: record.user.avatar, size: 44, corner: 12, name: record.user.displayName)
            VStack(alignment: .leading, spacing: 3) {
                Text(record.user.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(TimeText.feed(record.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 8)
            Text(record.verified ? "已验证" : "待验证")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(record.verified ? OCTheme.primary : OCTheme.secondaryText)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(record.verified ? OCTheme.primary.opacity(0.1) : OCTheme.fieldBackground)
                .clipShape(Capsule())
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(OCTheme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }

    // MARK: - 数据

    private func loadAll() async {
        if summary == nil { loading = true }
        do {
            let value: InviteSummary = try await APIClient.shared.get("/invite/summary")
            summary = value
            errorText = nil
            await loadRecords(reset: true)
        } catch {
            if summary == nil { errorText = OCPageError.text(of: error) }
            else { app.showToast(OCPageError.text(of: error)) }
        }
        loading = false
    }

    private func loadRecords(reset: Bool) async {
        let before = reset ? nil : records.last?.id
        var query: [String: String] = ["limit": "\(pageSize)"]
        if let before, before > 0 { query["before"] = "\(before)" }
        do {
            let page: InviteRecordsResponse = try await APIClient.shared.get(
                "/invite/records",
                query: query
            )
            if reset {
                records = page.records
            } else {
                let existing = Set(records.map { $0.id })
                records.append(contentsOf: page.records.filter { !existing.contains($0.id) })
            }
            hasMore = page.hasMore && !page.records.isEmpty
        } catch {
            if reset && records.isEmpty { errorText = OCPageError.text(of: error) }
        }
    }

    private func loadMore() async {
        guard hasMore, !loadingMore else { return }
        loadingMore = true
        await loadRecords(reset: false)
        loadingMore = false
    }

    private func copy(_ value: String, tip: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        app.showToast(tip)
    }
}
