import SwiftUI

/// 通讯录分组管理（独立入口）：新建 / 重命名 / 删除分组，进入分组详情维护成员。
/// 与通讯录「分组」页保持同一套行样式：40 图标块（圆角 12）+ 15 Medium 名称 + 12 人数。
struct ContactGroupManageView: View {
    @EnvironmentObject private var app: AppState

    @State private var groups: [ContactGroup] = []
    @State private var loading = true
    @State private var loaded = false
    @State private var errorText: String?
    @State private var busy = false

    @State private var creating = false
    @State private var renaming: ContactGroup?
    @State private var deleting: ContactGroup?
    @State private var showNameDialog = false
    @State private var showDeleteDialog = false
    @State private var menuGroup: ContactGroup?

    var body: some View {
        content
            .background(OCTheme.card)
            .navigationTitle("通讯录分组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        creating = false
                        renaming = nil
                        showNameDialog = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(busy)
                }
            }
            .task { await load() }
            .confirmationDialog(
                menuGroup?.displayName ?? "分组操作",
                isPresented: Binding(
                    get: { menuGroup != nil },
                    set: { if !$0 { menuGroup = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("重命名") {
                    renaming = menuGroup
                    creating = false
                    menuGroup = nil
                    showNameDialog = true
                }
                Button("删除", role: .destructive) {
                    deleting = menuGroup
                    menuGroup = nil
                    showDeleteDialog = true
                }
                Button("取消", role: .cancel) { menuGroup = nil }
            }
            .overlay {
                if showNameDialog {
                    OCInputOverlay(
                        title: renaming == nil ? "新建分组" : "重命名分组",
                        placeholder: "分组名称（最多 12 字）",
                        initialValue: renaming?.name ?? "",
                        confirmText: creating ? "创建中…" : (renaming == nil ? "创建" : "保存"),
                        maxLength: 12,
                        onConfirm: { name in
                            showNameDialog = false
                            submitName(name)
                        },
                        onDismiss: { showNameDialog = false }
                    )
                }
                if showDeleteDialog, let target = deleting {
                    OCConfirmOverlay(
                        title: "删除分组",
                        message: "删除「\(target.name)」后，好友仍会保留在通讯录中。",
                        confirmText: "删除",
                        danger: true,
                        onConfirm: {
                            showDeleteDialog = false
                            delete(target)
                        },
                        onDismiss: { showDeleteDialog = false }
                    )
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && !loaded {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if groups.isEmpty {
            OCContactsEmpty(
                icon: "folder",
                title: "还没有自定义分组",
                hint: "按关系给好友分组，找人更方便",
                actionTitle: "新建分组",
                action: {
                    creating = false
                    renaming = nil
                    showNameDialog = true
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            groupList
        }
    }

    private var groupList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                OCListHeaderRow(
                    title: "共 \(groups.count) 个分组",
                    actionTitle: "新建分组",
                    action: {
                        creating = false
                        renaming = nil
                        showNameDialog = true
                    }
                )
                ForEach(groups) { group in
                    HStack(spacing: 0) {
                        NavigationLink {
                            ContactGroupDetailView(groupId: group.id, initialName: group.name)
                        } label: {
                            OCContactGroupRow(
                                title: group.displayName,
                                countText: "\(group.memberIds.count)人",
                                icon: "folder.fill",
                                showsChevron: false
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            menuGroup = group
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(OCFont.semibold(18))
                                .foregroundColor(OCTheme.secondaryText)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 8)
                    }
                    OCRowDivider(inset: 68)
                }
                Color.clear.frame(height: 16)
            }
        }
        .refreshable { await load(force: true) }
    }

    private func submitName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            app.showToast("请输入分组名称")
            return
        }
        guard trimmed.count <= 12 else {
            app.showToast("分组名称最多 12 个字符")
            return
        }
        guard !busy else { return }
        busy = true
        let target = renaming
        if target == nil { creating = true }
        Task {
            do {
                if let target {
                    let updated = try await GroupService.renameContactGroup(id: target.id, name: trimmed)
                    if let index = groups.firstIndex(where: { $0.id == updated.id }) {
                        groups[index] = updated
                    }
                    app.showToast("分组已重命名")
                } else {
                    let created = try await GroupService.createContactGroup(name: trimmed)
                    groups.append(created)
                    groups.sort { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
                    app.showToast("已创建分组「\(created.displayName)」")
                }
                errorText = nil
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            renaming = nil
            creating = false
            busy = false
        }
    }

    private func delete(_ group: ContactGroup) {
        guard !busy else { return }
        busy = true
        Task {
            do {
                try await GroupService.deleteContactGroup(id: group.id)
                groups.removeAll { $0.id == group.id }
                app.showToast("已删除分组「\(group.displayName)」")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busy = false
        }
    }

    private func load(force: Bool = false) async {
        if !force, loaded { return }
        if !loaded { loading = true }
        do {
            groups = try await GroupService.contactGroups()
                .sorted { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loaded = true
        loading = false
    }
}
