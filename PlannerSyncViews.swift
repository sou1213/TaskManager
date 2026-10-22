import SwiftUI
import PencilKit

struct PlannerWorkspaceGate<Content: View>: View {
    @ObservedObject var service: PlannerCloudSync
    @ViewBuilder var content: () -> Content
    var body: some View {
        if service.isWorkspaceReady {
            content()
        } else {
            VStack(spacing: 18) {
                ProgressView()
                Text(service.status).font(.headline)
                Text("以前のアカウントの予定は端末に保管しています。アカウントを確認してから開きます。")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("もう一度確認する") { Task { await service.syncNow() } }
                Button("同期せず端末だけで使う") { service.beginOfflineWorkspace() }
                    .buttonStyle(.bordered)
                if let error = service.errorMessage { Text(error).font(.footnote).foregroundStyle(.secondary) }
            }
            .padding().frame(maxWidth: 520)
        }
    }
}

struct PlannerSyncStatusLine: View {
    @ObservedObject var service: PlannerCloudSync
    var body: some View {
        if service.isEnabled || service.errorMessage != nil || !service.workspace.conflicts.isEmpty {
            HStack(spacing: 6) {
                if service.isWorking { ProgressView().controlSize(.small) }
                else { Image(systemName: service.errorMessage == nil ? "icloud" : "exclamationmark.icloud") }
                Text(service.status)
                if !service.workspace.conflicts.isEmpty {
                    Text("確認が必要な予定 \(service.workspace.conflicts.count)件")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("sync.status")
        }
    }
}

struct PlannerSyncSettingsSection: View {
    @ObservedObject var service: PlannerCloudSync
    @State private var confirmsEnable = false
    var body: some View {
        Section {
            Label(service.status, systemImage: service.errorMessage == nil ? "icloud" : "exclamationmark.icloud")
                .accessibilityIdentifier("sync.settings.status")
            if let date = service.workspace.lastSync {
                LabeledContent("最終同期", value: date.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: "ja_JP"))))
            }
            if let error = service.errorMessage { Text(error).font(.footnote).foregroundStyle(.secondary) }
            if service.needsEnrollment {
                Button("端末内の予定をiCloudへ追加する") { confirmsEnable = true }
            }
            if service.isEnabled {
                Button("今すぐ同期") { Task { await service.syncNow() } }
                    .disabled(service.isWorking || !PlannerCloudSync.supportsCloud)
                Button("同期を一時停止") { service.pause() }
            } else {
                Button("iCloud同期をオンにする") { confirmsEnable = true }
                    .disabled(!PlannerCloudSync.supportsCloud)
                    .accessibilityIdentifier("sync.enable")
            }
            NavigationLink {
                PlannerRecoveryView(service: service)
            } label: {
                Label("削除した予定・変更履歴", systemImage: "clock.arrow.circlepath")
            }
            .accessibilityIdentifier("sync.recovery")
            if !service.workspace.conflicts.isEmpty {
                Text("\(service.workspace.conflicts.count)件の予定に異なる変更内容が保存されています。「削除した予定・変更履歴」で内容を確認してください。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("iCloud同期")
        } footer: {
            Text(PlannerCloudSync.supportsCloud
                 ? "同じApple AccountのiPhone・iPadで同期します。通信できない間も端末に保存します。同期はバックアップの代わりにはなりません。予定の変更履歴は自動削除しません。"
                 : "このシミュレータでは端末内に保存します。iCloud同期の接続確認には、CloudKitの署名設定とiCloudにサインインした端末が必要です。")
        }
        .confirmationDialog("iCloud同期をオンにしますか？", isPresented: $confirmsEnable, titleVisibility: .visible) {
            Button("オンにする") { Task { await service.enable() } }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("未同期の予定とタブを、現在のiCloudアカウントへ送信します。アカウントを変更しても、別のアカウントの予定を自動で混ぜることはありません。")
        }
    }
}

struct PlannerRecoveryView: View {
    @ObservedObject var service: PlannerCloudSync
    var body: some View {
        List {
            if !service.workspace.conflicts.isEmpty {
                Section("確認が必要な予定") {
                    ForEach(service.workspace.conflicts, id: \.first!.objectID) { versions in
                        NavigationLink("変更内容の確認が必要な予定 · \(versions.count)件") {
                            List(versions) { revision in
                                NavigationLink {
                                    PlannerRevisionView(service: service, revision: revision, allowsSelection: true)
                                } label: { PlannerRevisionLabel(revision: revision) }
                            }
                            .navigationTitle("変更内容を比較")
                        }
                    }
                }
            }
            Section {
                if service.workspace.deletedTasks.isEmpty {
                    Text("削除した予定はありません").foregroundStyle(.secondary)
                }
                ForEach(service.workspace.deletedTasks) { revision in
                    NavigationLink {
                        PlannerRevisionView(service: service, revision: revision, allowsSelection: false)
                    } label: { PlannerRevisionLabel(revision: revision) }
                }
            } header: { Text("削除した予定") }
              footer: { Text("復元すると新しい予定として追加します。古い端末から編集が届いても、削除した予定は自動では復活しません。") }
            Section {
                ForEach(service.workspace.taskVersions) { revision in
                    NavigationLink {
                        PlannerRevisionView(service: service, revision: revision, allowsSelection: false)
                    } label: { PlannerRevisionLabel(revision: revision) }
                }
            } header: { Text("予定の変更履歴") }
              footer: { Text("変更時に保存した予定の内容を一覧で確認できます。以前の内容を確認したり、別の予定として復元したりできます。") }
            if !service.recoveryBackups.isEmpty {
                Section {
                    ForEach(service.recoveryBackups, id: \.self) { url in
                        ShareLink(item: url) {
                            Label("復元前のバックアップ · " + ((try? url.resourceValues(forKeys: [.creationDateKey]).creationDate)?.formatted(.dateTime.year().month().day().hour().minute().second().locale(Locale(identifier: "ja_JP"))) ?? "保存済み"), systemImage: "square.and.arrow.up")
                        }
                    }
                } header: { Text("復元前の退避データ") }
                  footer: { Text("ファイルに保存してから、設定の「バックアップから復元」で追加できます。退避データはこの端末に保存しています。") }
            }
        }
        .navigationTitle("データの復元")
        .accessibilityIdentifier("sync.recovery.list")
    }
}

private struct PlannerRevisionLabel: View {
    let revision: PlannerRevision
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(revision.task?.recognizedText.isEmpty == false ? revision.task!.recognizedText : "手書きの予定")
                .lineLimit(2)
            Text(revision.createdAt.formatted(.dateTime.year().month().day().hour().minute().second().locale(Locale(identifier: "ja_JP"))))
                .font(.caption).foregroundStyle(.secondary)
            if let task = revision.task {
                Text(task.startDate.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: "ja_JP"))))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct PlannerRevisionView: View {
    @ObservedObject var service: PlannerCloudSync
    let revision: PlannerRevision
    let allowsSelection: Bool
    @State private var confirmsSelection = false
    @State private var didRecover = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PlannerRevisionLabel(revision: revision)
                if let task = revision.task {
                    if let drawing = try? PKDrawing(data: task.drawingData), !drawing.strokes.isEmpty {
                        let scale = min(1, 1200 / max(drawing.bounds.width, drawing.bounds.height, 1))
                        Image(uiImage: drawing.image(from: drawing.bounds, scale: scale))
                            .resizable().scaledToFit().frame(maxHeight: 400)
                            .accessibilityLabel("保存した手書き")
                    }
                    Text(task.isCompleted ? "完了済み" : "未完了").foregroundStyle(.secondary)
                    Button(didRecover ? "新しい予定として追加しました" : "別の予定として復元") {
                        didRecover = service.recover(revision)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(didRecover)
                    .accessibilityIdentifier("sync.recover.copy")
                    if allowsSelection {
                        Button("この内容を使う") { confirmsSelection = true }
                            .buttonStyle(.bordered)
                    }
                    Text("元の内容も変更履歴に残ります。復元する予定の日時も確認してください。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 820, alignment: .leading).padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("保存時の内容")
        .confirmationDialog("この内容を使いますか？", isPresented: $confirmsSelection, titleVisibility: .visible) {
            Button("この内容を使う") { service.useVersion(revision) }
        } message: {
            Text("現在の予定を表示中の内容に変更します。iCloud同期中は他の端末にも反映されます。ほかの変更内容も履歴に残ります。")
        }
    }
}
