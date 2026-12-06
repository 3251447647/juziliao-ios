import SwiftUI
import Foundation
import UIKit

/// 邀请好友：GET /invite/summary + GET /invite/records?before=&limit=。
@MainActor
struct InviteView: View {
    @EnvironmentObject private var app: AppState

    @State private var summary: InviteSummary?
    @State private var records: [InviteRecord] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = true
    @State private var errorText: String?

    private let pageSize = 30

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading && summary == nil {
                    OCLoadingView(text: "正在加载邀请信息")
                        .padding(.top, 60)
                } else if let errorText, summary == nil {
                    OCErrorView(message: errorText) {
                        Task { await loadAll(showLoading: true) }
                    }
                    .padding(.top, 40)
                } else if let summary {
                    inviteCard(summary)
                    statsCard(summary)
                    rewardsCard(summary)
                    recordsSection
                }

                Spacer(minLength: 20)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .refreshable {
            await loadAll(showLoading: false)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("邀请好友")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .task {
            await loadAll(showLoading: true)
        }
    }

    // MARK: - 邀请码与链接

    private func inviteCard(_ summary: InviteSummary) -> some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("我的邀请码")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)

                HStack(spacing: 12) {
                    Text(summary.inviteCode.isEmpty ? "—" : summary.inviteCode)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(OCTheme.primary)
                        .tracking(2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)

                    Spacer(minLength: 4)

                    Button {
                        copyCode(summary.inviteCode)
                    } label: {
                        Text("复制邀请码")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(OCTheme.primary)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(OCTheme.primary.opacity(0.1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(OCPressButtonStyle())
                    .disabled(summary.inviteCode.isEmpty)
                    .opacity(summary.inviteCode.isEmpty ? 0.45 : 1)
                }

                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)

                Text("邀请链接")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)

                HStack(spacing: 10) {
                    Text(summary.inviteLink.isEmpty ? "暂未生成邀请链接" : summary.inviteLink)
                        .font(.system(size: 12.5))
                        .foregroundColor(summary.inviteLink.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    ShareLink(item: shareText(summary)) {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                            Text("分享")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundColor(OCTheme.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(OCTheme.primary.opacity(0.1))
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(16)
        }
    }

    private func shareText(_ summary: InviteSummary) -> String {
        var text = "我在橘子聊，快来找我玩！"
        if !summary.inviteCode.isEmpty {
            text += "\n邀请码（我的橘子号）：\(summary.inviteCode)"
        }
        if !summary.inviteLink.isEmpty {
            text += "\n\(summary.inviteLink)"
        }
        return text
    }

    // MARK: - 统计

    private func statsCard(_ summary: InviteSummary) -> some View {
        OCSectionCard {
            HStack(spacing: 0) {
                statCell(value: summary.verified, label: "已成功邀请（人）")
                statDivider
                statCell(value: summary.pending, label: "待验证（人）")
                statDivider
                statCell(value: summary.rewardGranted, label: "已获奖励（份）")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
        }
    }

    private func statCell(value: Int, label: String) -> some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundColor(OCTheme.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(width: 0.5, height: 30)
    }

    // MARK: - 阶梯奖励

    private func rewardsCard(_ summary: InviteSummary) -> some View {
        let tiers = summary.tiers
        return OCSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("阶梯奖励")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    if summary.rewardGranted > 0 {
                        Text("已发放 \(summary.rewardGranted) 份")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)

                if tiers.isEmpty {
                    Text("暂无奖励活动，邀请好友同样计入邀请记录")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                } else {
                    ForEach(tiers) { tier in
                        if tier.id != tiers.first?.id {
                            OCRowDivider(leading: 16)
                        }
                        rewardRow(tier: tier, verified: summary.verified)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func rewardRow(tier: InviteRewardTier, verified: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(OCTheme.primary.opacity(0.1))
                    .frame(width: 38, height: 38)
                Image(systemName: tier.isVip ? "crown.fill" : "number.circle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(tier.isVip ? OCTheme.goldDeep : OCTheme.pretty)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("\(tier.thresholdText) → \(tier.rewardText(vipName: app.vipName(for: tier.vipLevel ?? 0)))")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if tier.isGranted {
                        Text("已发放")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(OCTheme.primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(OCTheme.primary.opacity(0.1))
                            .clipShape(Capsule())
                    } else {
                        Text(tier.progressLabel)
                            .font(.system(size: 11.5))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }

                if !tier.isGranted, tier.thresholdValue > 0 {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(OCTheme.separator)
                            Capsule()
                                .fill(OCTheme.gradient)
                                .frame(width: proxy.size.width * rewardProgress(tier: tier, verified: verified))
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 3)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func rewardProgress(tier: InviteRewardTier, verified: Int) -> CGFloat {
        guard tier.thresholdValue > 0 else { return 0 }
        let ratio = Double(verified) / Double(tier.thresholdValue)
        return CGFloat(min(1, max(0, ratio)))
    }

    // MARK: - 被邀请人

    private var recordTotal: Int {
        (summary?.verified ?? 0) + (summary?.pending ?? 0)
    }

    private var recordsSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("邀请记录")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                if recordTotal > 0 {
                    Text("共 \(recordTotal) 人")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 4)

            if loading && records.isEmpty {
                OCLoadingView(text: "正在加载邀请记录")
            } else if records.isEmpty {
                if let errorText {
                    OCErrorView(message: errorText) {
                        Task { await loadAll(showLoading: false) }
                    }
                } else {
                    OCEmptyState(
                        icon: "gift",
                        title: "还没有邀请记录",
                        subtitle: "把邀请码分享给好友，好友注册后就会出现在这里"
                    )
                }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(records) { record in
                        recordRow(record)
                            .onAppear {
                                if record.id == records.last?.id, hasMore, !loadingMore {
                                    Task { await loadMore() }
                                }
                            }
                        if record.id != records.last?.id {
                            OCRowDivider(leading: 68)
                        }
                    }
                }
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))

                if loadingMore {
                    OCLoadingView(text: "加载中…")
                        .padding(.vertical, 4)
                } else if !hasMore {
                    Text("没有更多了")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                        .padding(.vertical, 8)
                }
            }
        }
    }

    private func recordRow(_ record: InviteRecord) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: record.user?.avatar,
                size: 44,
                corner: 12,
                name: record.user?.displayName ?? ""
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(record.user?.displayName ?? "橘子用户")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(record.subtitleText)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(record.isVerified ? "已验证" : "待验证")
                .font(.system(size: 11))
                .foregroundColor(record.isVerified ? OCTheme.primary : OCTheme.secondaryText)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(record.isVerified ? OCTheme.primary.opacity(0.1) : OCTheme.fieldBackground)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - 数据

    private func loadAll(showLoading: Bool) async {
        if showLoading {
            loading = true
        }
        do {
            let value = try await APIClient.shared.fetchInviteSummary()
            summary = value
            errorText = nil
            await loadRecords(reset: true)
        } catch let error as ApiError {
            if case .unauthorized = error {
                loading = false
                return
            }
            if summary == nil {
                errorText = error.message
            } else {
                app.showToast(error.message)
            }
        } catch {
            if summary == nil {
                errorText = "网络异常，请稍后重试"
            } else {
                app.showToast("网络异常，请稍后重试")
            }
        }
        loading = false
    }

    private func loadRecords(reset: Bool) async {
        let before = reset ? nil : records.last?.id
        do {
            let page = try await APIClient.shared.fetchInviteRecords(before: before, limit: pageSize)
            if reset {
                records = page.items
            } else {
                let existing = Set(records.map { $0.id })
                records += page.items.filter { !existing.contains($0.id) }
            }
            hasMore = page.hasMorePages && !page.items.isEmpty
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if reset, records.isEmpty {
                errorText = error.message
            } else {
                app.showToast(error.message)
            }
        } catch {
            if reset, records.isEmpty {
                errorText = "网络异常，请稍后重试"
            } else {
                app.showToast("网络异常，请稍后重试")
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !loadingMore else { return }
        loadingMore = true
        await loadRecords(reset: false)
        loadingMore = false
    }

    private func copyCode(_ code: String) {
        guard !code.isEmpty else { return }
        UIPasteboard.general.string = code
        app.showToast("邀请码已复制")
    }
}