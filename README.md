<img src="docs/app-icon.png" alt="" width="100" align="right">

# EPS2PDF

Illustrator などで作成した EPS ファイルを、Mac 内で PDF に変換するアプリです。図版が複数並んだ EPS に対して、図ごとに自動で連番を振ることもできます。

**[Mac版をダウンロード（v1.3）](https://github.com/moriyakeiichi/eps-to-pdf/releases/latest)**　·　[利用ガイド](docs/guide.md)　·　[更新履歴](CHANGELOG.md)　·　[開発・テスト](docs/development.md)　·　[GNU AGPL-3.0](LICENSE)

バージョン 1.3 ／ Apple Silicon 搭載の Mac（M1 以降） ／ macOS 13 以降 ／ 日本語UI

![同梱の見本 EPS を開いて図ごとに番号を自動配置した画面。左に EPS ファイル一覧、右に番号付きプレビューと設定が並ぶ](docs/sample.png)

## はじめに（見本で試す）

Illustrator、Python、Homebrew、Ghostscript の追加インストールは不要です。処理はすべて Mac の中で完結し、ファイルを外部へ送信しません。

1. [Releases](https://github.com/moriyakeiichi/eps-to-pdf/releases/latest) の **Assets** から `EPS2PDF-1.3-macOS-arm64.zip` をダウンロードします。
2. ZIP を展開し、`EPS2PDF.app` を「アプリケーション」フォルダへ移して開きます。
3. 同梱の [Examples/Illustrations.eps](Examples/Illustrations.eps) をウインドウにドロップします（6点の図を並べた動作確認用の見本です）。
4. そのまま「PDFに変換」を押すと通常の PDF 変換、「図ごとに番号を付ける」をオンにすると図ごとの自動連番と位置調整を試せます。出力例は [Examples/Illustrations_番号入り.pdf](Examples/Illustrations_番号入り.pdf) です。

> [!IMPORTANT]
> 配布版はアドホック署名で、Apple の公証を受けていません。macOS で起動が制限された場合は、入手元と[チェックサム](docs/guide.md#配布ファイルの確認)を確認のうえ、[Apple の案内](https://support.apple.com/ja-jp/guide/mac-help/mh40616/mac)を参照してください。[ソースからビルド](docs/development.md)することもできます。

## 主な機能

- **複数 EPS・フォルダの一括変換**：ファイルやフォルダのドラッグ＆ドロップ（⌘O / ⇧⌘O）でまとめて追加でき、下位フォルダの検索にも対応します。元の EPS は変更せず、既存ファイルへの上書きも避けて連番保存します。
- **図ごとの自動連番**：白い余白で離れた図を自動判定し、`01`、`02`、`03`… と配置します。複数 EPS にまたがる場合は前の末尾を切り上げて次の10の位＋1から開始し、100以上になると全件の桁をそろえます。EPS ごとの開始番号指定にも対応します。
- **プレビューでの微調整**：番号のサイズ（6〜60 pt）・色（黒地に白／赤地に白／白地に黒）・図の間隔・配置優先位置・並び順（左→右／右→左）を変更できます。クリックで追加、ドラッグで移動、右クリック（または Option＋クリック）で削除・順番変更、⌘Z で取り消しができます。
- **番号入り EPS の別名保存**：「番号入りEPSも別名で保存」をオンにすると、番号を付けたファイルに限り、同じ番号を描いた EPS も別名で出力します。

詳しい操作・連番ルール・制限事項は [利用ガイド](docs/guide.md)、バージョンごとの変更内容は [CHANGELOG.md](CHANGELOG.md) および [Releases](https://github.com/moriyakeiichi/eps-to-pdf/releases) にまとめています。

アプリ内のバージョンは、ウインドウ右下およびメニューバーの「EPS → PDF について」で確認できます。

## 出力

初期設定では元の EPS と同じフォルダに保存します（保存先の変更も可能）。1つの EPS につき 1つの PDF を作成します。

| 設定 | 出力ファイル |
| --- | --- |
| 通常の変換 | `図版.pdf` |
| 図ごとに番号を付ける | `図版_番号入り.pdf` |
| ＋ 番号入り EPS も別名で保存 | `図版_番号入り.pdf` と `図版_番号入り.eps` |

## 利用前に確認すること

- 拡張子 `.eps` / `.epsf` の 1ページの EPS が対象です。複数の絵を個別 PDF に切り分ける機能はありません。
- EPS は PostScript プログラムです。プレビュー作成時に Mac 内で実行するため、出所が分かるファイルを使用してください（Illustrator 由来と判別できない場合は確認が表示されます）。
- 出力は Ghostscript の `pdfwrite`（PDF 1.7）です。未埋め込みフォントや特殊な色指定などで見た目が変わる場合があるため、印刷用途では書き出した PDF を確認してください。
- 番号入り EPS は Ghostscript で書き出し直したもので、Illustrator のレイヤーや編集用データは引き継ぎません。編集には元の EPS を使用してください。

## 開発とライセンス

Swift（SwiftUI / AppKit）と同梱の Ghostscript 10.08.0 で構成しています。[ビルド手順・テスト範囲・コード構成](docs/development.md)を掲載しています。

不具合は [Issues](https://github.com/moriyakeiichi/eps-to-pdf/issues) へお寄せください（未公開の原稿や図版データは添付せず、再現用の簡単なデータをお使いください）。

このアプリは **GNU Affero General Public License v3.0 以降（AGPL-3.0-or-later）** です。全文は [LICENSE](LICENSE) にあります。

Ghostscript 10.08.0（GNU AGPL-3.0-or-later）およびその同梱ライブラリを含みます。各ライセンス表記はアプリ内の `Contents/Resources/Licenses` にあります。このリポジトリが、配布するアプリに対応するソースです（Ghostscript の取得元・SHA-256・ビルド設定は [Source/build-engine.sh](Source/build-engine.sh) を参照してください）。
