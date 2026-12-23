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

# 指定したモジュールのみ実行
./ubuntu_setup.sh --only ubuntu_tools,japanese_input,dark_theme

# オプションアプリもまとめてインストール
./ubuntu_setup.sh --with-apps vscode,smartgit,openssh,docker
```

### 含まれる基本モジュール（`modules/core/`）
- `ubuntu_tools`: synaptic, aptitude, htop, git, terminator, gnome-tweaks, gparted, guvcview, gimp、apport 無効化、ロック画面無効化、GDM3 自動ログイン
- `hstr`: コマンド履歴インクリメンタル検索（22.04/24.04 は公式 universe リポジトリを使用）
- `sublimetext`: Sublime Text（公式 keyring + `signed-by` 形式）
- `japanese_input`: `ibus-mozc` インストール、`Ctrl+Space` 切替、Mozc 起動時のひらがな入力。22.04 では公式 backports 版を使用（[詳細](docs/japanese_input.md)）
- `dark_theme`: Yaru-dark / `prefer-dark` 設定
- `disable_update` / `popup_block`: 自動更新・通知ポップアップ抑止（両モジュールの競合を解消済み）
- `hide_ubuntu_pro`: APT の Ubuntu Pro / ESM 広告メッセージを非表示化
- `log_size_limit`: `uvcdynctrl-udev.log` 無効化および `journald` サイズ上限設定
- `set_wallpaper`: 黒背景設定（22.04/24.04 ダークモード用の `picture-uri-dark` 対応）とデスクトップアイコン非表示
- `consolas`, `ricty`, `ricty_diminished`: プログラミング向けフォントの導入

## 2. NVIDIA / CUDA セットアップ（`nvidia_setup.sh`）

OS バージョン（`ubuntu2204` / `ubuntu2404` / `ubuntu2004`）とアーキテクチャ（`amd64` / `arm64` Jetson）を自動判定します。

```bash
# デフォルト実行（amd64 22.04/24.04: CUDA 12.8 + nvidia-driver-570-open、Jetson: JetPack パス設定）
./nvidia_setup.sh

# プロファイル一覧を表示
./nvidia_setup.sh --list-profiles

# RTX 5000 シリーズ向け（CUDA 12.8 + cuDNN 9 + nvidia-driver-570-open）+ PrimaryGPU 設定
./nvidia_setup.sh --profile rtx5000-cuda128 --primary-gpu

# RTX 4000 シリーズ向け（Ubuntu 22.04 検証済みバージョン固定）
./nvidia_setup.sh --profile rtx4000-cuda128
./nvidia_setup.sh --profile rtx4000-cuda122

# Ubuntu 24.04 向け（CUDA 12.6 固定 / または任意バージョン指定）
./nvidia_setup.sh --profile cuda126-pinned
./nvidia_setup.sh --cuda 12.6 --driver nvidia-driver-560-open --cudnn

# 既存 NVIDIA / CUDA パッケージの完全削除のみ実行
./nvidia_setup.sh --remove

# PyTorch インストール（nvcc の CUDA バージョン自動判定）や Gazebo PRIME 設定のみ実行
./nvidia_setup.sh --torch --gazebo
```

> インストール完了後は再起動し、`nvidia-smi` と `nvcc --version` で動作を確認してください。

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
```
