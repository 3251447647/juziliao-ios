import SwiftUI
import Foundation

@MainActor
struct GroupSearchView: View {
    @State private var query = ""
    @State private var results: [GroupSummary] = []
    @State private var searching = false
    @State private var hasSearched = false
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                TextField("搜索群名或群靓号", text: $query)
                    .font(.system(size: 15))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .submitLabel(.search)
                    .onSubmit { search() }
                if !query.isEmpty {
                    Button {
                        query = ""
                        results = []
                        hasSearched = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            SwiftUI.Group {
                if searching && results.isEmpty {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, results.isEmpty {
                    OCErrorView(message: errorText) {
                        search()
                    }
                    .padding(.top, 60)
                } else if results.isEmpty {
                    OCEmptyState(
                        icon: "person.3",
                        title: hasSearched ? "没有找到相关群聊" : "搜索群聊",
                        subtitle: hasSearched ? "换个群名或群靓号试试" : "输入群名或群靓号，找到后申请加入"
                    )
                    .padding(.top, 50)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(results) { group in
                                NavigationLink(destination: GroupPreviewView(group: group)) {
                                    groupRow(group)
                                }
                                .buttonStyle(.plain)
                                if group.id != results.last?.id {
                                    OCRowDivider(leading: 74)
                                }
                            }
                        }
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                        .padding(.horizontal, 16)
                        .padding(.bottom, 30)
                    }
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("加入群聊")
        .ocHidesTabBar()
    }

    private func groupRow(_ group: GroupSummary) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: group.avatar,
                size: 48,
                corner: 14,
                name: group.name,
                isGroup: true,
                pretty: group.hasPretty
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(group.name)
                        .font(.system(size: 15, weight: .medium))
                        .ocGroupNameStyle(pretty: group.hasPretty)
                        .lineLimit(1)
                    if group.hasPretty {
                        OCGroupPrettyBadge()
                    }
                }
                Text("\(group.memberCount ?? 0) 位成员 · 群号 \(group.groupNumber)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if group.requestPending == true {
                Text("已申请")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.primary)
            } else if group.isMember == true {
                Text("已加入")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                Text(group.joinApproval == false ? "可直接加入" : "申请")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.primary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !searching else { return }
        searching = true
        errorText = nil
        Task {
            do {
                let response: GroupSearchResponse = try await APIClient.shared.searchGroups(text)
                results = response.groups
                hasSearched = true
            } catch let error as ApiError {
                if case .unauthorized = error {
                    searching = false
                    return
                }
                errorText = error.message
                hasSearched = true
            } catch {
                errorText = "网络异常，请稍后重试"
                hasSearched = true
            }
            searching = false
        }
    }
}
