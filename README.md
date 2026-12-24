# ubuntu_setup_bash

Ubuntu 22.04 LTS / 24.04 LTS（および 20.04 互換）向けの環境構築スクリプト集です。
OS・デスクトップの基本セットアップ（`ubuntu_setup.sh`）と NVIDIA ドライバ / CUDA セットアップ（`nvidia_setup.sh`）を分離し、全モジュールを冪等（再実行可能）かつ OS バージョン自動判定で動作するように整理しています。

## ディレクトリ構成

```text
.
├── ubuntu_setup.sh          # Ubuntu 基本環境セットアップ（NVIDIA 関連は含まない）
├── nvidia_setup.sh          # NVIDIA ドライバ / CUDA / cuDNN / Jetson / PyTorch セットアップ
├── lib/common.sh            # OS・アーキテクチャ判定、安全な gsettings / bashrc 管理などの共通関数
├── modules/
│   ├── core/                # ubuntu_setup.sh から実行される基本モジュール
│   ├── nvidia/              # nvidia_setup.sh から実行される NVIDIA / CUDA モジュール
│   ├── apps/                # オプションアプリ（VS Code, SmartGit, Docker, OpenSSH, Conda 等）
│   ├── ros/                 # ROS 2 (Humble / Jazzy), ROS 1 (Noetic), gz_usd, エイリアス設定
│   └── system/              # システム・センサー向けユーティリティ（時刻設定, カーネル整理 等）
├── aliases/                 # ~/.bashrc から source できるエイリアス・関数集
├── config/                  # APT / GDM3 / Autostart / Patch / Wallpaper 等の設定ファイル
├── docs/isaac_sim.md        # Isaac Sim / Isaac Lab セットアップ手順
└── legacy/ubuntu/           # 旧 EOL バージョン向けアーカイブ（16.04, 18.04）
```

## 1. Ubuntu 基本セットアップ（`ubuntu_setup.sh`）

NVIDIA 関連を含まないため、非 GPU 環境や VM でも安全に実行できます。

```bash
# 基本モジュールをすべて実行
./ubuntu_setup.sh

# 利用可能なモジュール一覧を表示
./ubuntu_setup.sh --list

# 変更を加えずに実行内容を確認（ドライラン）
./ubuntu_setup.sh --dry-run

# 一部モジュールをスキップして実行
./ubuntu_setup.sh --skip consolas,ricty

# キーボードごとの配列を対話で設定（日本語入力も設定）
./ubuntu_setup.sh --only keyboard_layout

# オプションアプリもまとめてインストール
./ubuntu_setup.sh --with-apps vscode,smartgit,openssh,docker
```

通常実行では、接続中のキーボードごとに JIS/US 配列を端末で選びます。
対話を省く場合は `--skip keyboard_layout` を指定してください。

### 含まれる基本モジュール（`modules/core/`）
- `ubuntu_tools`: synaptic, aptitude, htop, git, terminator, gnome-tweaks, gparted, guvcview, gimp、apport 無効化、ロック画面無効化、GDM3 自動ログイン
- `hstr`: コマンド履歴インクリメンタル検索（22.04/24.04 は公式 universe リポジトリを使用）
- `sublimetext`: Sublime Text（公式 keyring + `signed-by` 形式）。X11 (`GDK_BACKEND=x11`) ランチャーと `update_check: false` を設定し、libX11/XTest でライセンス催促ポップアップを自動で一瞬も見せず閉じる。LD_PRELOAD ヘルパーとプラグインで日本語のインライン変換表示を有効化
- `japanese_input`: `ibus-mozc` インストール、`Ctrl+Space` 切替、Mozc 起動時のひらがな入力。22.04 では公式 backports 版を使用（[詳細](docs/japanese_input.md)）
- `keyboard_layout`: 内蔵・USB/KVM キーボードごとに JIS/US を対話で選択。全角半角キーと Ctrl+Space、Xorg/Wayland 共通の設定（[詳細](docs/keyboard_layout.md)）
- `dark_theme`: Yaru-dark / `prefer-dark` 設定
- `disable_update` / `popup_block`: 自動更新・通知ポップアップ抑止（両モジュールの競合を解消済み）
- `hide_ubuntu_pro`: APT の Ubuntu Pro / ESM 広告メッセージを非表示化
- `log_size_limit`: `uvcdynctrl-udev.log` 無効化および `journald` サイズ上限設定
- `set_wallpaper`: 黒背景設定（22.04/24.04 ダークモード用の `picture-uri-dark` 対応）とデスクトップアイコン非表示
- `consolas`, `ricty`, `ricty_diminished`: プログラミング向けフォントの導入

## 2. NVIDIA / CUDA セットアップ（`nvidia_setup.sh`）

OS バージョン（`ubuntu2204` / `ubuntu2404` / `ubuntu2004`）、アーキテクチャ（`amd64` / `arm64` Jetson）、**GPU 世代（Blackwell / Ada / Ampere / Turing / Volta / Pascal / Maxwell / Kepler）およびハイブリッド GPU（Optimus）構成**を自動判定します。

- **世代依存の自動切り替え**:
  - **Blackwell (RTX 50) / Hopper**: `-open` カーネルモジュール必須・CUDA 12.8 以上を自動選択（非互換な指定はガード）
  - **Ada (RTX 40) / Ampere (RTX 30) / Turing (RTX 20, GTX 16)**: `-open` カーネルモジュールを自動選択
  - **Volta / Pascal (GTX 10) / Maxwell (GTX 9, 750)**: GSP 非搭載のため `-open` 不可 → プロプライエタリ版 `nvidia-driver-580` を自動選択
  - **Kepler (GTX 600/700)**: レガシー `nvidia-driver-470` + CUDA 11.8 を自動選択
  - **ハイブリッド GPU（Intel/AMD iGPU + NVIDIA dGPU）**: `nvidia-prime` 導入 + `prime-select nvidia` を自動適用
- **Ubuntu 22.04 再現性ピン留め（[config/nvidia/ubuntu2204.env](config/nvidia/ubuntu2204.env)）**:
  - 検証済み環境（RTX 5090 Laptop GPU / Ubuntu 22.04.5 LTS）と同一の Ubuntu 公式ドライババージョン（`580.196.07-0ubuntu0.22.04.1`、`nvidia-prime=0.8.17.1`、`nvidia-settings=510.47.03-0ubuntu1.22.04.1`、`:i386` ライブラリ含む）を全パッケージ固定で再現し、`apt-mark hold` で保護します。
  - CUDA Toolkit（`12.8.1-1`）は `cuda-drivers` を含めずに追加導入するため、Ubuntu 公式ドライバと競合しません。

```bash
# GPU 世代・推奨ドライバ・ハイブリッド構成の事前確認
./nvidia_setup.sh --detect-gpu

# 自動判定 + バージョン固定ドライバ + CUDA 12.8.1 Toolkit 導入
./nvidia_setup.sh

# ドライバのみ再現（CUDA Toolkit なし: 検証機と完全同一のドライバ構成）
./nvidia_setup.sh --driver-only

# 厳密バージョン固定チェック（指定バージョンが APT に無い場合フォールバックせず失敗）
./nvidia_setup.sh --strict-pin --dry-run

# GPU 世代を手動指定してドライラン確認
./nvidia_setup.sh --gpu-gen pascal --dry-run

# プロファイル一覧を表示
./nvidia_setup.sh --list-profiles

# 既存プロファイル指定（RTX 4000 / 5000 / Ubuntu 24.04 CUDA 12.6 等）
./nvidia_setup.sh --profile rtx5000-cuda128 --primary-gpu
./nvidia_setup.sh --profile rtx4000-cuda128
./nvidia_setup.sh --profile cuda126-pinned

# 既存 NVIDIA / CUDA パッケージの完全削除のみ実行
./nvidia_setup.sh --remove

# PyTorch インストール（nvcc の CUDA バージョン自動判定）や Gazebo PRIME 設定のみ実行
./nvidia_setup.sh --torch --gazebo
```

> インストール完了後は再起動し、`nvidia-smi` で動作を確認してください。RTX 50 シリーズ等の最新ハードウェアを Ubuntu 22.04 で使う場合は、必要に応じて `bash modules/system/zabbly_kernel.sh` で新しいカーネルを導入できます。

## 3. オプションモジュール & ROS / エイリアス

個別スクリプトはすべて単体実行可能です。

```bash
# アプリ・開発ツール
bash modules/apps/vscode.sh         # amd64 / arm64 / armhf 対応（deb822 形式）
bash modules/apps/smartgit.sh       # amd64 / arm64 対応
bash modules/apps/docker.sh         # Docker Engine + Compose（amd64 / arm64 対応）
bash modules/apps/openssh.sh
bash modules/apps/conda.sh          # x86_64 / aarch64 対応
bash modules/apps/checkinstall.sh   # glibc >= 2.33 パッチ適用ビルド
bash modules/apps/virtualbox.sh     # 公式 APT リポジトリ（22.04 / 24.04 対応）
bash modules/apps/homebrew.sh
bash modules/apps/anydesk.sh
bash modules/apps/mainline.sh

# ROS 2（Ubuntu 22.04 -> Humble, Ubuntu 24.04 -> Jazzy を自動選択）
bash modules/ros/ros2.sh
bash modules/ros/setup_aliases.sh   # aliases/ros2.sh, pip.sh, conda.sh を ~/.bashrc に登録

# システムユーティリティ
bash modules/system/fix_time.sh                # Windows デュアルブート向け RTC ローカル時刻設定
bash modules/system/remove_unused_kernels.sh   # 未使用カーネルパッケージ削除
bash modules/system/zabbly_kernel.sh           # 新世代ハードウェア向け Zabbly カーネル導入（22.04 は 7.3.7-zabbly+ 固定）
bash modules/system/rtl8812au.sh               # RTL8812AU USB Wi-Fi ドライバ（DKMS）
```

`rtl8812au.sh` は `ubuntu_setup.sh` には含まれないため、必要な PC で個別に実行します。
[aircrack-ng/rtl8812au](https://github.com/aircrack-ng/rtl8812au) の固定コミットに、Ubuntu の 6.8.0-149 以降の 6.8 系カーネル向けパッチを当て、ヘッダーがある全カーネルへ DKMS でインストールします。
このドライバのビルド失敗でカーネル更新が中断した（`dpkg` がエラーになる）状態も、同じコマンドで復旧できます。
