import SwiftUI

/// 通讯录分组管理：新建 / 重命名 / 删除分组，进入分组详情维护成员。
struct ContactGroupManageView: View {
    @EnvironmentObject private var app: AppState

    @State private var groups: [ContactGroup] = []
    @State private var loading = true
    @State private var loaded = false
    @State private var errorText: String?
    @State private var busy = false

    @State private var showNameAlert = false
    @State private var nameDraft = ""
    @State private var renameTarget: ContactGroup?
    @State private var deleteTarget: ContactGroup?

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("通讯录分组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        beginCreate()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(busy)
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
            .alert(
                renameTarget == nil ? "新建分组" : "重命名分组",
                isPresented: $showNameAlert
            ) {
                TextField("分组名称（最多 12 字）", text: $nameDraft)
                Button("取消", role: .cancel) {
                    renameTarget = nil
                    nameDraft = ""
                }
                Button(renameTarget == nil ? "创建" : "保存") {
                    submitName()
                }
            } message: {
                Text("分组名称最多 12 个字符，且不能与已有分组重名。")
            }
            .confirmationDialog(
                "删除分组",
                isPresented: Binding(
                    get: { deleteTarget != nil },
                    set: { if !$0 { deleteTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除分组", role: .destructive) {
                    if let target = deleteTarget { delete(target) }
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            } message: {
                Text("删除后分组内的好友不会被删除，只是不再属于该分组。")
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && !loaded {
            OCLoadingView(text: "正在加载分组…")
        } else if let errorText, groups.isEmpty {
            OCErrorView(message: errorText) {
                Task { await load(force: true) }
            }
        } else if groups.isEmpty {
            OCEmptyState(
                icon: "folder",
                title: "还没有自定义分组",
                subtitle: "按关系给好友分组，找人更方便",
                actionTitle: "新建分组",
                action: beginCreate
            )
        } else {
            groupList
        }
    }

    private var groupList: some View {
        List {
            Section {
                ForEach(groups) { group in
                    NavigationLink {
                        ContactGroupDetailView(groupId: group.id, initialName: group.name)
                    } label: {
                        OCIconRow(
                            icon: "folder.fill",
                            title: group.displayName,
                            subtitle: "\(group.memberIds.count) 位好友"
                        )
                    }
                    .listRowInsets(EdgeInsets())
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deleteTarget = group
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        Button {
                            beginRename(group)
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }
                        .tint(OCTheme.primary)
                    }
                }
            } header: {
                Text("共 \(groups.count) 个分组")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await load(force: true) }
    }

    private func beginCreate() {
        renameTarget = nil
        nameDraft = ""
        showNameAlert = true
    }

    private func beginRename(_ group: ContactGroup) {
        renameTarget = group
        nameDraft = group.name
        showNameAlert = true
    }

    private func submitName() {
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            app.showToast("请输入分组名称")
            return
        }
        guard name.count <= 12 else {
            app.showToast("分组名称最多 12 个字符")
            return
        }
        guard !busy else { return }
        busy = true
        let target = renameTarget
        Task {
            do {
                if let target {
                    let updated = try await GroupService.renameContactGroup(id: target.id, name: name)
                    if let index = groups.firstIndex(where: { $0.id == updated.id }) {
                        groups[index] = updated
                    }
                    app.showToast("分组已重命名")
                } else {
                    let created = try await GroupService.createContactGroup(name: name)
                    groups.append(created)
                    groups.sort { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
                    app.showToast("已创建分组「\(created.displayName)」")
                }
                errorText = nil
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            renameTarget = nil
            nameDraft = ""
            busy = false
        }
    }

    private func delete(_ group: ContactGroup) {
        guard !busy else { return }
        deleteTarget = nil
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
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loaded = true
        loading = false
    }
}
