# 開発と検証

[README](../README.md) · [利用ガイド](guide.md)

## 開発環境

Apple Silicon 搭載の Mac、Xcode（または Command Line Tools）、Python 3 を使用します。デプロイ先は macOS 13 以降です。

```sh
git clone https://github.com/moriyakeiichi/eps-to-pdf.git
cd eps-to-pdf/Source
python3 build.py
```

初回ビルド時のみ、`build-engine.sh` が GhostPDL 10.08.0 のソース（`ghostpdl-10.08.0.tar.xz`）を取得し、SHA-256 を照合したうえで外部ライブラリに依存しない `gs` バイナリを `.build/eps-tools/` 内にビルドします。ビルド完了後、リポジトリ直下の `output/` に `EPS2PDF.app` と配布用 ZIP が出力されます。

すでにビルド済みの `EPS2PDF.app` から Ghostscript エンジンを再利用してアプリ部分だけ再ビルドすることもできます。

```sh
EPS2PDF_BASE_APP="/path/to/EPS2PDF.app" python3 build.py
```

ビルドスクリプトはアドホック署名と署名検証まで行います。Apple の公証処理は含みません。

## テスト

ビルド後、`Source/` 内でエンジンテストとオフスクリーン UI テストを実行できます。引数に `gs` バイナリのパスを渡すと、ビルド済みアプリ同梱のエンジンでそのまま検証できます。

```sh
cd Source

# 変換エンジン・連番計算・自動配置・エラー処理（60項目）
bash test.sh

# オフスクリーン UI 操作・一括連番・重複警告・PDF 書き出し検証
bash test-ui.sh
```

アプリ同梱の `gs` を指定して実行する例：

```sh
bash test.sh "/path/to/EPS2PDF.app/Contents/Helpers/gs"
bash test-ui.sh "/path/to/EPS2PDF.app/Contents/Helpers/gs"
```

v1.2 の確認環境は Apple Silicon、macOS 26.7.3、Xcode 27.2、Swift 6.4.2 です。`test.sh`（60件）と `test-ui.sh`（UI操作・バッチ連番・3桁揃え・重複警告・PDF/EPS書き出し検証）のすべてが合格しました。

## コードの構成

| 場所 | 役割 |
| --- | --- |
| [Source/src/main.swift](../Source/src/main.swift) | アプリ起動、メニュー構成、終了確認、ファイルオープン処理 |
| [Source/src/Interface.swift](../Source/src/Interface.swift) | SwiftUI のメイン画面、サイドバー、設定パネル、結果シート |
| [Source/src/Workspace.swift](../Source/src/Workspace.swift) | ファイル管理、非同期読み込み・書き出し、Undo 履歴、連番再計算 |
| [Source/src/Canvas.swift](../Source/src/Canvas.swift) | AppKit（`NSView`）による PDF プレビュー描画、クリック追加・ドラッグ移動・右クリック編集 |
| [Source/src/Engine.swift](../Source/src/Engine.swift) | Ghostscript 実行（`-dSAFER`）、PostScript 番号描画フック、原子的なファイル保存、番号入り EPS の BoundingBox 補正 |
| [Source/src/Layout.swift](../Source/src/Layout.swift) | インクマップ解析、連結成分による図の検出、読み順・位置決め・行揃え、連番計画と重複判定 |
| [Source/build.py](../Source/build.py) | Swift コンパイル、アイコン生成、`.app` バンドル組み立て、アドホック署名、アーカイブ検証 |
| [Source/build-engine.sh](../Source/build-engine.sh) | GhostPDL 10.08.0 の取得、SHA-256 検証、独立バイナリのビルド |
| [Source/make_icons.swift](../Source/make_icons.swift) | アプリアイコン用 PNG セットの生成 |
| [Source/tests/](../Source/tests) | エンジン単体テスト（`main.swift`）およびオフスクリーン UI テスト（`UI.swift`） |

## Ghostscript の対応ソースとライセンス

アプリ本体と同梱の Ghostscript 10.08.0 は **GNU Affero General Public License v3.0 以降（AGPL-3.0-or-later）** でライセンスされています。

- ライセンス本文：[LICENSE](../LICENSE)（および [Source/LICENSE](../Source/LICENSE)）
- 同梱ソフトのライセンス表記：`EPS2PDF.app/Contents/Resources/Licenses/Ghostscript/`
- GhostPDL 10.08.0 ソース：`https://github.com/ArtifexSoftware/ghostpdl-downloads/releases/download/gs10080/ghostpdl-10.08.0.tar.xz`
- SHA-256：`94943e3c4adb7115d132b3c28b913672f2e62e6a9d802f7e754e716b1634174a`（[Source/build-engine.sh](../Source/build-engine.sh) で照合）

## 変更を提案する場合

再現に必要な最小限の変更とテストをまとめ、Pull Request に目的・動作確認の手順・結果を書いてください。未公開の原稿データ、実務の EPS/PDF、個人情報を含むファイル名やスクリーンショットを含めないでください。
