# 画像ビューア 初期仕様

## 対象環境と範囲

- Apple Silicon（arm64）搭載の Mac、macOS 27 を対象とする。
- 内蔵ストレージと外付け SSD 上の画像を、元の場所から読み取り専用で閲覧する。
- 各 Mac で独立して利用する。ネットワークストレージ、端末間の同期や共有は対象外とする。
- タグはアプリ専用とし、Finder タグとの連携、元画像の編集・移動・削除・名前変更は行わない。
- JPEG、PNG、GIF、WebP、HEIC、TIFF を対象とする。初期案では複数フレームの画像は代表フレームを表示し、アニメーション再生は保留とする。

## 画面と操作

「フォルダを開く」または ⌘O でツリーの起点を選ぶ。同じフォルダを開き直すとツリーと一覧を再読み込みする。走査時は隠し項目、アプリなどのパッケージ、シンボリックリンクを除外する。

| 場所 | 動作 |
| --- | --- |
| 左ペイン上部 | ユーザーが開いたフォルダを起点に、ディレクトリだけをツリー表示する。子階層は展開時に読み込む。 |
| 左ペイン下部 | タグ一覧を表示し、選択したフォルダ内の画像をタグで絞り込む。 |
| 右ペインの一覧 | 初期状態ではサブフォルダも含める。直下のみに切り替えられる。ファイル名検索とタグによる絞り込みを併用できる。 |
| サムネイル表示 | ウィンドウ幅に応じて列数が変わるグリッドに画像を並べる。スライダーでサイズを変更できる。 |
| リスト表示 | ファイル名やファイルの作成日時などを列に表示し、並べ替えられる。 |
| 右ペインの拡大表示 | 一覧と切り替えて画像を表示する。ウィンドウに合わせた表示、拡大・縮小、表示位置の移動に対応する。画像ごとに複数のタグを付け外しできる。 |

1. 一覧でクリックして選択し、ダブルクリックまたは Return で開く。
2. 拡大表示では左右の矢印キーまたは画面上のボタンで、現在の検索結果と並び順に沿って前後へ移動する。
3. Esc または戻るボタンで一覧に戻る。最後に見ていた画像を選択し、見える位置に戻す。移動していなければ元のスクロール位置を維持する。

表示形式を切り替えても、対象フォルダ、フィルタ、並び順、選択画像を維持する。

## 技術構成

- Swift 6 と SwiftUI を使う。左右分割には `NavigationSplitView`、ツリーには `List` と `DisclosureGroup`、一覧には `LazyVGrid` と `Table` を使う。SwiftUI で実現できない操作に限り AppKit を使う。
- ファイル列挙は Foundation、画像の読み込みと縮小は Image I/O と Core Graphics、メモリキャッシュは `NSCache` を使う。走査、画像処理、タグ保存の処理は UI から分離する。
- タグには macOS 標準の SQLite を Swift の `SQLite3` モジュール経由で使う。SQL で直接保守できるように、アプリでテーブル定義を管理する。
- 数万枚規模を設計の目安とする。Swift Concurrency で走査と画像処理をメインスレッドから分離し、結果を順次表示する。フォルダ変更時は前の処理をキャンセルし、古い結果を表示しない。
- 一覧では表示サイズに合わせて縮小し、表示中の項目を優先する。同時処理数とキャッシュ容量に上限を設ける。拡大表示では前後の画像を先読みする。

## タグと画像の対応

画像の識別には、ファイル列挙で取得した絶対パスを文字列で使う。大文字小文字を変換せず、URL 形式やエスケープ済みの文字列には変換しない。画像一覧はファイルシステムから取得し、初めてタグを付けた時点で画像のレコードを作成する。

- 移動や名前変更には自動追従しない。別の画像が同じパスに置かれた場合も、そのパスのタグが表示される。
- 外付け SSD が未接続の場合を含め、ファイルが見つからなくてもタグの関連を自動削除しない。
- タグの関連は画像 ID を参照する。フォルダを移動した場合は `images.path` だけを一括更新すればよい。

### テーブル定義案

`PRAGMA foreign_keys = ON` は接続ごとにトランザクション開始前に実行する。

```sql
PRAGMA foreign_keys = ON;

CREATE TABLE images (
    id INTEGER PRIMARY KEY,
    path TEXT NOT NULL UNIQUE
);

CREATE TABLE tags (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL UNIQUE CHECK (length(trim(name)) > 0)
);

CREATE TABLE image_tags (
    image_id INTEGER NOT NULL REFERENCES images(id) ON DELETE CASCADE,
    tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    PRIMARY KEY (image_id, tag_id)
);

CREATE INDEX image_tags_by_tag ON image_tags(tag_id, image_id);
```

### フォルダ移動後の手動更新例

アプリを終了し、DB のバックアップを取る。移動元と移動先のフォルダの絶対パスを、それぞれ末尾に `/` を一つ付けて `:old_prefix` と `:new_prefix` にバインドする。末尾の区切りで似た名前の隣接フォルダを除外し、文字列の先頭だけを置換する。

```sql
BEGIN IMMEDIATE;

SELECT path AS old_path,
       :new_prefix || substr(path, length(:old_prefix) + 1) AS new_path
FROM images
WHERE substr(path, 1, length(:old_prefix)) = :old_prefix;
```

対象と変更後のパスを確認し、意図どおりなら同じ接続・同じパラメータで次を実行する。中止する場合は `ROLLBACK;` を実行する。

```sql
UPDATE OR ROLLBACK images
SET path = :new_prefix || substr(path, length(:old_prefix) + 1)
WHERE substr(path, 1, length(:old_prefix)) = :old_prefix;

SELECT changes() AS updated_count;
```

更新件数を確認して `COMMIT;` で確定する。確定前なら `ROLLBACK;` で取り消せる。パスの一意制約に違反した場合は更新全体が自動で取り消される。エラー時は処理を止め、衝突したレコードを確認する。

## 検証と配布

- 走査中、検索結果なし、アクセス権不足を画面上で区別する。画像の読み込みやタグの保存に失敗した場合は原因を示し、他の画像の閲覧は続けられるようにする。
- 実装変更後は `scripts/build.sh` と `scripts/test.sh` を実行する。Swift Testing はタグの永続化や絞り込み条件の組み合わせなど、誤りの影響が大きい処理や手動で確認しにくい処理に絞る。
- 当面、GUI は[開発計画](development-plan.md)の各段階でユーザーが手動で確認する。問題があれば修正して再確認し、ユーザーの了承を得て次へ進む。
- `scripts/package.sh` で自己完結した `.app` を生成する。開発・テスト用ツールは同梱せず、利用者に別途ランタイムやデータベースの導入を求めない。
