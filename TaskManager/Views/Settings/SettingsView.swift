import SwiftUI
import StoreKit
import UniformTypeIdentifiers

private enum SettingsAlert: Identifiable {
    case thankYou
    case deleteHistory
    case confirmRestore
    case exportSucceeded
    case restoreSucceeded(taskCount: Int, tabCount: Int)

    var id: String {
        switch self {
        case .thankYou: return "thankYou"
        case .deleteHistory: return "deleteHistory"
        case .confirmRestore: return "confirmRestore"
        case .exportSucceeded: return "exportSucceeded"
        case .restoreSucceeded(let taskCount, let tabCount):
            return "restoreSucceeded-\(taskCount)-\(tabCount)"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: TaskManager
    @ObservedObject var storeManager: StoreManager
    var onRestartGuide: () -> Void = {}
    @State private var activeAlert: SettingsAlert?
    @State private var isPurchasing = false
    @State private var isExportingBackup = false
    @State private var isImportingBackup = false
    @State private var backupDocument: PlannerBackupDocument?
    @State private var pendingRestore: PlannerBackup?

    private static let backupDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var backupFileName: String {
        "handwritten-daily-planner-\(Self.backupDateFormatter.string(from: Date()))"
    }

    var body: some View {
        Form {
            // アプリ情報
            Section {
                HStack {
                    Image(systemName: "pencil.and.scribble")
                        .font(.largeTitle)
                        .foregroundColor(.blue)
                        .frame(width: 60, height: 60)
                        .background(Color.blue.opacity(0.1))
                        .cornerRadius(12)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("手書き一日計画")
                            .font(.headline)
                        Text("バージョン 1.0.0")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.leading, 8)
                }
                .padding(.vertical, 8)
            } header: {
                Text("アプリ情報")
            }

            Section {
                Button(action: onRestartGuide) {
                    Label("はじめての使い方", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("settings.restartGuide")
            } header: {
                Text("使い方")
            } footer: {
                Text("予定を追加して、手書きし、完了にするまでを試せます。今ある予定はそのまま残ります。")
            }

            // 購入可能なチップがある場合だけ支援項目を表示する。
            if let product = storeManager.products.first {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("このアプリを気に入っていただけたら、開発者への支援をお願いします。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        Button {
                            isPurchasing = true
                            Task {
                                let success = await storeManager.purchase(product)
                                if success {
                                    activeAlert = .thankYou
                                }
                                isPurchasing = false
                            }
                        } label: {
                            HStack {
                                Image(systemName: "heart.fill")
                                    .foregroundColor(.pink)
                                Text("開発者を支援する")
                                Spacer()
                                if isPurchasing {
                                    ProgressView()
                                } else {
                                    Text(product.displayPrice)
                                        .fontWeight(.bold)
                                }
                            }
                            .padding()
                            .background(Color.pink.opacity(0.1))
                            .cornerRadius(12)
                        }
                        .disabled(isPurchasing)
                    }
                    .padding(.vertical, 8)
                } header: {
                    Text("開発者を支援")
                } footer: {
                    Text("チップは任意です。アプリの改善に役立てます。")
                }
            }

            PlannerSyncSettingsSection(service: store.syncService)

            // データ管理
            Section {
                Button {
                    backupDocument = PlannerBackupDocument(backup: store.makeBackup())
                    isExportingBackup = true
                } label: {
                    Label("バックアップを書き出す", systemImage: "square.and.arrow.up")
                }

                Button {
                    isImportingBackup = true
                } label: {
                    Label("バックアップから復元", systemImage: "square.and.arrow.down")
                }

                Button(role: .destructive) {
                    activeAlert = .deleteHistory
                } label: {
                    HStack {
                        Image(systemName: "trash")
                        Text("履歴を削除")
                        Spacer()
                        if store.deletableTaskCount > 0 {
                            Text("\(store.deletableTaskCount)件")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .disabled(store.deletableTaskCount == 0)
            } header: {
                Text("データ管理")
            } footer: {
                Text("バックアップには現在の予定とタブを書き出します。復元すると現在のデータを退避し、別の予定として追加します。削除した予定は「削除した予定・変更履歴」から復元できます。")
            }

            // クレジット
            Section {
                Text("Made with ❤️ in Japan")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("設定")
        .fileExporter(
            isPresented: $isExportingBackup,
            document: backupDocument,
            contentType: .json,
            defaultFilename: backupFileName
        ) { result in
            backupDocument = nil
            switch result {
            case .success:
                activeAlert = .exportSucceeded
            case .failure(let error):
                if !isUserCancellation(error) {
                    store.reportBackupError(error)
                }
            }
        }
        .fileImporter(
            isPresented: $isImportingBackup,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                do {
                    let hasSecurityAccess = url.startAccessingSecurityScopedResource()
                    defer {
                        if hasSecurityAccess {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }

                    let data = try Data(contentsOf: url)
                    pendingRestore = try PlannerBackupDocument.decode(data)
                    activeAlert = .confirmRestore
                } catch {
                    pendingRestore = nil
                    store.reportBackupError(error)
                }
            case .failure(let error):
                if !isUserCancellation(error) {
                    store.reportBackupError(error)
                }
            }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .thankYou:
                return Alert(
                    title: Text("ありがとうございます！"),
                    message: Text("開発者へのご支援、ありがとうございます！"),
                    dismissButton: .default(Text("OK"))
                )
            case .deleteHistory:
                return Alert(
                    title: Text("履歴を削除しますか？"),
                    message: Text("\(store.deletableTaskCount)件の予定が削除されます。iCloud同期中は他の端末にも反映されます。削除後も設定から復元できます。"),
                    primaryButton: .destructive(Text("削除")) {
                        store.deleteOldTasks()
                    },
                    secondaryButton: .cancel(Text("キャンセル"))
                )
            case .confirmRestore:
                return Alert(
                    title: Text("バックアップを復元しますか？"),
                    message: Text("バックアップ内の\(pendingRestore?.tasks.count ?? 0)件の予定と\(pendingRestore?.tabs.count ?? 0)個のタブを追加します。現在の予定は削除しません。復元前のデータも端末に退避します。iCloud同期中は追加した予定が他の端末にも反映されます。"),
                    primaryButton: .default(Text("追加して復元")) {
                        guard let backup = pendingRestore else { return }
                        do {
                            try store.restoreTasks(from: backup)
                            pendingRestore = nil
                            activeAlert = .restoreSucceeded(
                                taskCount: backup.tasks.count,
                                tabCount: backup.tabs.count
                            )
                        } catch {
                            pendingRestore = nil
                            store.reportBackupError(error)
                        }
                    },
                    secondaryButton: .cancel(Text("キャンセル")) {
                        pendingRestore = nil
                    }
                )
            case .exportSucceeded:
                return Alert(
                    title: Text("バックアップを書き出しました"),
                    message: Text("選択した保存先にJSONファイルを保存しました。"),
                    dismissButton: .default(Text("OK"))
                )
            case .restoreSucceeded(let taskCount, _):
                return Alert(
                    title: Text("バックアップを復元しました"),
                    message: Text("\(taskCount)件の予定を別の予定として追加しました。同じ名前のタブは既存のタブを使用します。"),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }

    private func isUserCancellation(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError
    }
}
