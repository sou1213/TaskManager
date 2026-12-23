# TaskManager

[English](README.md) · **日本語**

TaskManagerは、1日の予定を管理するiOSアプリです。PencilKitでの手書き入力、予定の日時設定、ローカル通知、JSON形式のバックアップと復元に対応しています。SwiftUIで実装しており、Xcodeプロジェクトは `TaskManager.xcodeproj` です。各機能の詳しい説明は `docs/` にあります。

## アーキテクチャ

**現在の実装**では、「今日」「履歴」「設定」の各画面が [ContentView.swift](ContentView.swift) の `TaskManager` を共有しています。

**目標とする設計**では、MVVMとRepositoryパターンを組み合わせます。以下の図とディレクトリ構成が示すように、各画面に専用のViewModelを用意し、予定とタブの保存・同期は共通のRepositoryに任せます。

![「今日」「履歴」「設定」の各画面がViewModelを介してRepositoryを共有し、端末やCloudKitからの変更が各画面に反映される構成図](docs/architecture/mvvm-repository.svg)

[構成図を開く](docs/architecture/mvvm-repository.svg) · [編集用のMermaidソースを見る](docs/architecture/mvvm-repository.mmd)

### 各層の役割とデータの流れ

| 層 | 役割 |
| --- | --- |
| View | 画面の状態を表示し、ユーザーの操作をViewModelに伝えます。フォーカス、アニメーション、画面遷移も管理します。 |
| ViewModel | イニシャライザでRepositoryを受け取ります。画面に必要なデータを整え、操作に応じて処理を呼び出し、エラーがあれば画面に伝えます。 |
| Model | 予定、タブ、予定表全体の状態を定義します。データの検証や予定の繰り越しルールは、SwiftUIに依存しない形で実装します。 |
| Repository | ワークスペース内で共有する予定とタブを管理します。データの保存と同期を調整し、変更を各ViewModelに通知します。 |
| Services | CloudKitとの通信、Visionによる文字認識、ローカル通知、StoreKitによる購入など、個々のフレームワークを使う処理を担当します。 |

たとえば、ユーザーがタブを削除すると、ViewModelはRepositoryにタブの削除を依頼します。Repositoryは1回の更新でタブを削除し、関連する予定からタブIDを外します。予定自体は残ります。iCloudから届いた変更も、同じ通知の仕組みで各画面に反映されます。

この設計では、ワークスペースごとに1つの `PlannerRepository` を共有します。テストやプレビューでは、`PlannerRepositoryProtocol` を通じて `MockPlannerRepository` に差し替えられるので、実際の保存データにアクセスせずに動作を確認できます。

### 目標とするディレクトリ構成

```text
TaskManager/
├── App/                 アプリの起動処理、依存性の注入、ContentView
├── Models/              TaskItem、CustomTaskTab、PlannerState、予定管理のルール
├── Views/
│   ├── Today/           今日の予定一覧と時間帯別のセクション
│   ├── History/         過去の予定と閲覧専用の詳細画面
│   ├── Settings/        バックアップ、復元、同期の設定
│   ├── Editor/          予定とタブの編集画面
│   └── Components/      共通の予定行、ガイドカード、PencilKitのキャンバス
├── ViewModels/          「今日」「履歴」「設定」の各画面の状態と操作
├── Repositories/        PlannerRepositoryProtocolとアプリ用の実装
├── Services/            クラウド同期、文字認識、通知、購入処理
└── Extensions/          共通のSwift型拡張
```

現在の実装については、[CloudKitとの通信](PlannerCloudSync.swift)、[変更履歴の保存](PlannerSyncStore.swift)、[ローカル通知](TaskNotificationManager.swift)を参照してください。

## ビルド方法

Xcodeで `TaskManager.xcodeproj` を開き、`TaskManager` スキームを選んで、iOSシミュレーターまたは実機で実行します。ターミナルからシミュレーター向けにビルドする場合は、次のコマンドを使います。

```sh
xcodebuild -project TaskManager.xcodeproj -scheme TaskManager -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

## テスト

XcodeをインストールしたmacOS環境で、変更履歴の保存とバックアップの安全性を確認します。

```sh
python3 scripts/test_sync_safety.py
```

テストでは、アプリで使う保存処理とCodableの実装をコンパイルし、PencilKitの描画部分をテスト用のスタブに置き換えます。CloudKitで実際に変更が届くかどうかや、Apple Pencilの操作は検証対象外です。GitHubのCIでは、このテストとシミュレーター向けのビルドを直接実行します。

## 機能別の資料

- [初回起動時のガイドと通知設定](docs/planner-first-run-guide.md)
- [すべての予定を対象にした検索](docs/planner-global-search.md)
- [CloudKitの設定と実機での未確認項目](docs/cloudkit-sync.md)
- [カスタムタブと手書き操作](docs/custom-task-tabs-v1.1.md)
