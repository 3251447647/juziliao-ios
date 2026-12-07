import SwiftUI
import Foundation
import UIKit

@MainActor
struct MainTabView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection = 0
    @ObservedObject private var meeting = MeetingSession.shared

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
            if app.isOffline {
                offlineBanner
            }

            TabView(selection: $selection) {
                NavigationStack {
                    ConversationListView(onGoContacts: { selection = 1 })
                        .background(
                            OCTabBarBadgePulse(
                                index: 0,
                                count: app.unreadTotal,
                                reduceMotion: reduceMotion
                            )
                            .allowsHitTesting(false)
                        )
                }
                .tabItem {
                    Label("首页", systemImage: "bubble.left.and.bubble.right.fill")
                }
                .badge(badgeText(app.unreadTotal))
                .tag(0)

                NavigationStack {
                    ContactsView()
                        .background(
                            OCTabBarBadgePulse(
                                index: 1,
                                count: app.contactsBadge,
                                reduceMotion: reduceMotion
                            )
                            .allowsHitTesting(false)
                        )
                }
                .tabItem {
                    Label("通讯录", systemImage: "person.2.fill")
                }
                .badge(badgeText(app.contactsBadge))
                .tag(1)

                NavigationStack {
                    DiscoverView()
                        .background(
                            OCTabBarBadgePulse(
                                index: 2,
                                count: app.discoverBadge,
                                reduceMotion: reduceMotion
                            )
                            .allowsHitTesting(false)
                        )
                }
                .tabItem {
                    Label("发现", systemImage: "safari.fill")
                }
                .badge(badgeText(app.discoverBadge))
                .tag(2)

                NavigationStack {
                    MeView()
                }
                .tabItem {
                    Label("我的", systemImage: "person.crop.circle.fill")
                }
                .tag(3)
            }
            .tint(OCTheme.primary)
            .onChange(of: selection) { _ in
                OCHaptics.selection()
            }
            .onChange(of: app.pendingOpenConversationId) { value in
                guard value != nil else { return }
                selection = 0
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocOpenConversation)) { _ in
                selection = 0
            }
        }
            .background(OCTheme.background)
            .animation(.easeInOut(duration: 0.2), value: app.isOffline)
        }
        .overlay(alignment: .bottomTrailing) {
            if meeting.isActive, meeting.minimized {
                miniMeetingWindow
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .zIndex(20)
            }
        }
        .fullScreenCover(isPresented: meetingPresented) {
            if meeting.presentedIsCall {
                GroupCallView(
                    groupId: meeting.groupId,
                    groupName: meeting.groupName,
                    groupAvatar: meeting.groupAvatar,
                    meeting: meeting.meeting,
                    isHost: meeting.isHost
                )
            } else {
                GroupMeetingView(
                    groupId: meeting.groupId,
                    groupName: meeting.groupName,
                    groupAvatar: meeting.groupAvatar,
                    meeting: meeting.meeting,
                    meetingTitle: meeting.title,
                    isHost: meeting.isHost,
                    kind: meeting.effectiveKind
                )
            }
        }
        .ocVersionUpdateGate()
    }

    private var meetingPresented: Binding<Bool> {
        Binding(
            get: { meeting.isActive && !meeting.minimized },
            set: { presented in
                if !presented, meeting.isActive {
                    meeting.minimize()
                }
            }
        )
    }

    /// 跨 Tab 可见的迷你悬浮窗：140×84，可拖动，点按回到会议页。
    private var miniMeetingWindow: some View {
        GeometryReader { geo in
            MeetingMiniWindow(session: meeting, bounds: geo.size)
                .frame(width: 140, height: 84)
                .offset(x: meeting.miniOffset.width, y: meeting.miniOffset.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 12)
                .padding(.bottom, 86)
        }
        .allowsHitTesting(meeting.isActive && meeting.minimized)
    }

    private var offlineBanner: some View {
        HStack(spacing: 6) {
            ProgressView()
                .scaleEffect(0.55)
                .frame(width: 14, height: 14)
            Text("网络连接已断开，正在重连…")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.primaryDark)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 26)
        .background(OCTheme.dynamic(light: 0xFFF4E6, dark: 0x2A2118))
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func badgeText(_ count: Int) -> Text? {
        guard count > 0 else { return nil }
        return Text(count > 99 ? "99+" : "\(count)")
    }
}

/// 曾经通过遍历系统 TabBar 私有视图做角标动画；私有层级在系统升级后不稳定，
/// 首帧访问还可能在启动阶段崩溃，这里改成空实现，只保留调用点。
private struct OCTabBarBadgePulse: UIViewRepresentable {
    let index: Int
    let count: Int
    let reduceMotion: Bool

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
