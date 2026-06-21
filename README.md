[**日本語**](./README.md) ・ [English](./README.en.md)

# GPX 標高プロファイル CLI(vertcut-cli)

<!-- tech-stack:start (auto-generated) -->
<p align="center">
  <img src="https://img.shields.io/badge/Zig-F7A41D?style=for-the-badge&logo=zig&logoColor=white" alt="Zig">
  <img src="https://img.shields.io/badge/Homebrew-FBB040?style=for-the-badge&logo=homebrew&logoColor=white" alt="Homebrew">
</p>
<!-- tech-stack:end -->

GPX / 位置ログを解析し、**獲得標高・勾配・ラップ・SVG 標高プロファイル**を吐く単一バイナリの CLI。
クラウドにアップロードせず、手元のトラックをその場で数値化する。`reachtrail` の派生だが、アプリではなく
**スクリプタブルな解析ツール**という別サーフェス。依存ゼロ・ネットワークアクセスなし。

## クイックスタート
```sh
zig build                                   # → zig-out/bin/vertcut
./zig-out/bin/vertcut testdata/sample.gpx   # 距離・獲得標高・勾配などのサマリ
```

```sh
vertcut ride.gpx --json                 # 全統計を JSON で
vertcut ride.gpx --profile out.svg      # 自己完結 SVG の標高プロファイル
vertcut ride.gpx --laps 1km             # 距離でラップ分割
vertcut ride.gpx --laps 10min           # 時間でラップ分割
cat ride.gpx | vertcut -                # stdin から読む
```

## コア体験
- **正確な獲得標高**: GPS ジッタを閾値ヒステリシス（既定 3m）で除去し、標高を水増ししない。
- **勾配統計**: 平均勾配・最大勾配・急勾配（既定 10% 以上）が占める距離割合を算出。
- **ラップ分割**: 距離（`1km`）または時間（`10min`）でセグメント化し、ラップ毎の距離・獲得標高・時間を表示。
- **SVG 標高プロファイル**: 外部依存のない自己完結 SVG を出力。README やページにそのまま埋め込める。
- **機械可読**: `--json` で全統計を 1 つの JSON として出力。パイプで他ツールに繋げる。

> v1 の入力は **GPX のみ**（FIT / TCX は対象外）。地図描画は持たず、標高プロファイルに専念。

## スタック
- **言語**: Zig 0.16（標準ライブラリのみ・サードパーティ依存なし）
- **パーサ**: 寛容な GPX プルパーサ（未知のタグ/属性を許容）
- **配布**: 単一の静的バイナリ（Homebrew / GitHub Release を想定）
- **対象**: macOS（arm64 / x86_64）・Linux（x86_64）

## 開発セットアップ

### 1. ツールチェーン
Zig 0.16 以降。macOS は Homebrew で:
```sh
brew install zig
```

### 2. ビルドとテスト
```sh
zig build                     # ビルド
zig build test --summary all  # 全テスト（33 件）
```

テストは haversine 距離・標高ヒステリシス・勾配/ラップ・GPX パース・JSON 出力に加え、
ハンド検証した基準トラックで獲得標高が 1% 以内に収まる精度ゲートを含む。
