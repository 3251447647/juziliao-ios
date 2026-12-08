import SwiftUI
import UIKit

/// 邀请好友：与 Android `InviteScreen` 的 LazyColumn 逐项对齐。
///
/// item 顺序：invite-code（邀请码卡）→ invite-stats（两列统计）→ invite-rewards（阶梯奖励）
/// → invite-records-header（邀请记录标题）→ loading / empty / 记录行 → records-footer
/// → invite-help（邀请说明）。内容区 top 12 / bottom 24。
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
            LazyVStack(spacing: 0) {
                if loading && summary == nil {
                    OCLoadingView(text: "正在加载邀请信息")
                        .padding(.top, 60)
                } else if let errorText, summary == nil {
                    OCErrorView(message: errorText) {
                        Task { await loadAll() }
                    }
                    .padding(.top, 40)
                } else if let summary {
                    inviteCard(summary)
                    statsCard(summary)
                    rewardsCard(summary)
                    recordsHeader(summary)
                    recordsSection(summary)
                    helpCard
                }
                Color.clear.frame(height: 24)
            }
            .padding(.top, 12)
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

    // MARK: - invite-code

    /// InviteCodeCard：圆角 20 白卡，「我的邀请码」12 → 6 → 30 Bold 邀请码 + 「复制」小按钮
    /// → 12 → 0.5 分割线 → 12 → 「邀请链接」12 → 4 → 链接 13 + 「复制」→ 6 → 分享按钮。
    private func inviteCard(_ summary: InviteSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("我的邀请码")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 6)
            HStack(spacing: 0) {
                Text(summary.code.isEmpty ? "—" : summary.code)
                    .font(OCFont.bold(30))
                    .tracking(3)
                    .foregroundColor(OCTheme.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                smallActionButton(title: "复制") {
                    copy(summary.code, tip: "邀请码已复制")
                }
                .disabled(summary.code.isEmpty)
            }

            Color.clear.frame(height: 12)
            Rectangle().fill(OCTheme.separator).frame(height: 0.5)
            Color.clear.frame(height: 12)

            Text("邀请链接")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 4)
            HStack(spacing: 0) {
                Text(summary.link.isEmpty ? "暂未生成邀请链接" : summary.link)
                    .font(OCFont.regular(13))
                    .foregroundColor(summary.link.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Button {
                    copy(summary.link, tip: "邀请链接已复制")
                } label: {
                    Text("复制")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.orange)
                        .padding(.horizontal, 6)
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .disabled(summary.link.isEmpty)
            }

            Color.clear.frame(height: 6)
            OCPrimaryButton(title: "分享给好友") {
                share(summary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    /// SmallActionButton：高 30、圆角 15、品牌渐变底 12 白字、左右 14（对齐 Android `SmallActionButton`）。
    private func smallActionButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(OCFont.regular(12))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(OCTheme.gradient)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - invite-stats

    /// InviteStatsCard：两列，24 Bold 数值 + 2 + 11 标签，中间 0.5×30 分割线。
    private func statsCard(_ summary: InviteSummary) -> some View {
        HStack(spacing: 0) {
            statCell(value: summary.verifiedCount, label: "已成功邀请（人）")
            Rectangle()
                .fill(OCTheme.separator)
                .frame(width: 0.5, height: 30)
            statCell(value: summary.pendingCount, label: "待验证（人）")
        }
        .padding(.vertical, 16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private func statCell(value: Int, label: String) -> some View {
        VStack(spacing: 0) {
            Text("\(value)")
                .font(OCFont.bold(24))
                .foregroundColor(OCTheme.orange)
                .lineLimit(1)
            Color.clear.frame(height: 2)
            Text(label)
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - invite-rewards

    /// InviteRewardCard：标题行（15 Bold + 已发放 N 份 11）→ 6 → 奖励行 / 空文案。
    private func rewardsCard(_ summary: InviteSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("阶梯奖励")
                    .font(OCFont.bold(15))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                if summary.totalRewardGranted > 0 {
                    Text("已发放 \(summary.totalRewardGranted) 份")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            Color.clear.frame(height: 6)

            if summary.rewards.isEmpty {
                Text("暂无奖励活动，邀请好友同样计入邀请记录")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.vertical, 10)
            } else {
                ForEach(Array(summary.rewards.enumerated()), id: \.offset) { index, tier in
                    if index > 0 {
                        Rectangle().fill(OCTheme.separator).frame(height: 0.5)
                    }
                    rewardRow(tier)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    /// RewardRow：38（圆角 11）橙奶油图标块 + 10 + 标题/奖励文案 + 「已发放」药丸 / 进度文字。
    private func rewardRow(_ tier: InviteRewardTier) -> some View {
        HStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(OCTheme.orangeSoft)
                Image(systemName: tier.isVip ? "crown.fill" : "diamond.fill")
                    .font(.system(size: 20))
                    .foregroundColor(tier.isVip ? OCTheme.gold : OCTheme.pretty)
            }
            .frame(width: 38, height: 38)

            Color.clear.frame(width: 10, height: 1)

            VStack(alignment: .leading, spacing: 0) {
                Text(tier.threshold > 0 ? "邀请满 \(tier.threshold) 人" : "邀请好友")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Color.clear.frame(height: 2)
                Text(tier.rewardText)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: 8, height: 1)

            if tier.granted {
                Text("已发放")
                    .font(OCFont.medium(11))
                    .foregroundColor(OCTheme.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(OCTheme.orangeSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text(tier.progressText.isEmpty ? "待达成" : tier.progressText)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 11)
    }

    // MARK: - invite-records

    private func recordsHeader(_ summary: InviteSummary) -> some View {
        HStack(spacing: 0) {
            Text("邀请记录")
                .font(OCFont.bold(15))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            if summary.totalCount > 0 {
                Text("共 \(summary.totalCount) 人")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func recordsSection(_ summary: InviteSummary) -> some View {
        if records.isEmpty && hasMore {
            OCLoadingView(text: "正在加载邀请记录")
                .frame(height: 160)
        } else if records.isEmpty {
            OCEmptyState(
                icon: "gift.fill",
                title: "还没有邀请记录",
                subtitle: "把邀请码分享给好友，好友注册后就会出现在这里"
            )
            .frame(height: 250)
        } else {
            ForEach(records) { record in
                recordRow(record)
                    .onAppear {
                        if record.id == records.last?.id, hasMore, !loadingMore {
                            Task { await loadMore() }
                        }
                    }
            }
            recordsFooter
        }
    }

    @ViewBuilder
    private var recordsFooter: some View {
        if !records.isEmpty {
            if loadingMore {
                OCLoadingView(text: "加载中…")
            } else if !hasMore {
                Text("没有更多了")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.tertiaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        }
    }

    /// InviteRecordRow：圆角 16 白卡，14/11 内边距 → 42 头像（圆角 12）+ 10 → 昵称 14 Medium
    /// → 3 → 橘子号 · 时间 11 → 「已验证 / 待验证」药丸。
    private func recordRow(_ record: InviteRecord) -> some View {
        NavigationLink {
            UserProfileView(userId: record.user.id)
        } label: {
            HStack(spacing: 0) {
                OCAvatar(
                    url: record.user.avatar,
                    size: 42,
                    corner: 12,
                    name: record.user.displayName
                )
                Color.clear.frame(width: 10, height: 1)
                VStack(alignment: .leading, spacing: 0) {
                    Text(record.user.displayName)
                        .font(OCFont.medium(14))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Color.clear.frame(height: 3)
                    Text(recordLine(record))
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: 8, height: 1)

                Text(record.verified ? "已验证" : "待验证")
                    .font(OCFont.regular(11))
                    .foregroundColor(record.verified ? OCTheme.orange : OCTheme.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(record.verified ? OCTheme.orangeSoft : OCTheme.chipBg)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    private func recordLine(_ record: InviteRecord) -> String {
        TimeText.conversation(record.createdAt)
    }

    // MARK: - invite-help

    private var helpCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("邀请说明")
                .font(OCFont.medium(12))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 6)
            ForEach(helpLines, id: \.self) { line in
                Text(line)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var helpLines: [String] {
        [
            "1. 把邀请码或邀请链接发给好友，好友注册时填写你的橘子号即可绑定邀请关系。",
            "2. 好友完成邮箱验证后计入「已成功邀请」，阶梯奖励自动发放给邀请人。",
            "3. 邀请码就是你的橘子号，可随时在「我的 - 邀请好友」查看。"
        ]
    }

    // MARK: - 数据

    private func share(_ summary: InviteSummary) {
        var lines = ["我在橘子聊，快来找我玩！"]
        if !summary.code.isEmpty { lines.append("邀请码（我的橘子号）：\(summary.code)") }
        if !summary.link.isEmpty { lines.append(summary.link) }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        app.showToast("邀请文案已复制，可粘贴给好友")
    }

    private func copy(_ value: String, tip: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        app.showToast(tip)
    }

    private func loadAll() async {
        if summary == nil { loading = true }
        do {
            let value: InviteSummary = try await APIClient.shared.get("/invite/summary")
            summary = value
            errorText = nil
            await loadRecords(reset: true)
        } catch {
            if summary == nil {
                errorText = OCPageError.text(of: error)
            } else {
                if records.isEmpty { hasMore = false }
                app.showToast(OCPageError.text(of: error))
            }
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
}