import SwiftUI
import Foundation

@MainActor
struct GroupListView: View {
    @EnvironmentObject private var app: AppState

    @State private var openedConversation: Conversation?
    @State private var showChat = false
    @State private var showCreateGroup = false

    private var groups: [Conversation] {
        app.groupConversations
    }

    var body: some View {
        SwiftUI.Group {
            if groups.isEmpty {
                ScrollView {
                    searchEntry
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    if app.conversationLoading {
                        OCLoadingView()
                            .padding(.top, 90)
                    } else if let error = app.conversationError {
                        OCErrorView(message: error) {
                            Task { await app.refreshConversations(showLoading: true) }
                        }
                        .padding(.top, 70)
                    } else {
                        OCEmptyState(
                            icon: "person.3",
                            title: "还没有群聊",
                            subtitle: "创建一个群，和好友一起聊",
                            actionTitle: "发起群聊"
                        ) {
                            showCreateGroup = true
                        }
                        .padding(.top, 70)
                    }
                }
                .refreshable {
                    await app.refreshConversations(showLoading: true)
                }
            } else {
                ScrollView {
                    searchEntry
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    LazyVStack(spacing: 0) {
                        ForEach(groups) { conversation in
                            Button {
                                openedConversation = conversation
                                showChat = true
                            } label: {
                                groupRow(conversation)
                            }
                            .buttonStyle(.plain)
                            if conversation.id != groups.last?.id {
                                OCRowDivider(leading: 78)
                            }
                        }
                    }
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                    .padding(16)
                }
                .refreshable {
                    await app.refreshConversations()
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群聊")
        .ocHidesTabBar()
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                NavigationLink(destination: GroupSearchView()) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(OCTheme.text)
                }
                .accessibilityLabel("搜索群聊")

                Button {
                    showCreateGroup = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(OCTheme.text)
                }
            }
        }
        .navigationDestination(isPresented: $showChat) {
            if let conversation = openedConversation {
                ChatScreen(conversation: conversation)
            }
        }
        .navigationDestination(isPresented: $showCreateGroup) {
            CreateGroupView()
        }
        .task {
            await app.refreshConversations()
        }
    }

    private var searchEntry: some View {
        NavigationLink(destination: GroupSearchView()) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Text("搜索群聊")
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.5))
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func groupRow(_ conversation: Conversation) -> some View {
        let pretty = conversation.groupIsPretty
        return HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 50,
                corner: 14,
                name: conversation.title,
                isGroup: true,
                pretty: pretty
            )
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(conversation.title)
                        .font(.system(size: 15, weight: .medium))
                        .ocGroupNameStyle(pretty: pretty)
                        .lineLimit(1)
                    if pretty {
                        OCGroupPrettyBadge()
                    }
                }
                HStack(spacing: 8) {
                    Text("\(conversation.memberCount ?? 0) 人")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}
