import SwiftUI

/// 群会议 / 群通话最小化后的迷你悬浮窗：点按回到会议页，右上角 X 只退出本地。
@MainActor
struct MeetingMiniWindow: View {
    @ObservedObject var session: MeetingSession
    /// 父容器尺寸，用于限制拖拽范围。
    var bounds: CGSize = .zero

    @State private var dragStart: CGSize?

    var body: some View {
        content
    }

    private var content: some View {
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 8) {
                OCAvatar(
                    url: session.groupAvatar,
                    size: 32,
                    corner: 10,
                    name: session.groupName,
                    isGroup: true,
                    glow: false
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.groupName.isEmpty ? session.kindName : session.groupName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: 0x34C759))
                            .frame(width: 4, height: 4)
                        Text(session.kindName)
                            .font(.system(size: 9.5))
                            .foregroundColor(.white.opacity(0.6))
                    }

                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(CallOverlayView.timeText(session.elapsedSeconds))
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundColor(OCTheme.primary)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.leading, 9)
            .padding(.trailing, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                OCHaptics.selection()
                session.restoreFromFloating()
            }
            .gesture(dragGesture)

            Button {
                OCHaptics.selection()
                Task { await session.leave() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 20, height: 20)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(5)
            .accessibilityLabel("退出")
        }
        .frame(width: 140, height: 84)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: 0x1B1B21))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 12, x: 0, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let start = dragStart ?? session.miniOffset
                if dragStart == nil { dragStart = start }
                session.miniOffset = Self.clamped(
                    CGSize(
                        width: start.width + value.translation.width,
                        height: start.height + value.translation.height
                    ),
                    bounds: bounds
                )
            }
            .onEnded { _ in
                dragStart = nil
            }
    }

    /// 悬浮窗宽 140、高 84，基线在右下角（右侧 12、底部 86）。
    private static func clamped(_ offset: CGSize, bounds: CGSize) -> CGSize {
        guard bounds.width > 0, bounds.height > 0 else { return offset }
        let minX = -max(0, bounds.width - 140 - 24)
        let minY = -max(0, bounds.height - 84 - 170)
        return CGSize(
            width: min(0, max(minX, offset.width)),
            height: min(0, max(minY, offset.height))
        )
    }
}
