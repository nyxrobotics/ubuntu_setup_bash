# キーボードごとの配列設定

GNOME の端末から `./ubuntu_setup.sh --only keyboard_layout` を実行します。
通常の `./ubuntu_setup.sh` にもこのモジュールが含まれます。接続中の物理
キーボードを名前・機器IDつきで表示し、各キーボードに `J`（日本語/JIS）、
`U`（US）、`S`（対象外）を選びます。ノートPCの内蔵キーボードとUSB/KVM経由の
キーボードを別々に選べます。
`S` は機器IDを保存せず、keydによる変換をしません（基本配列のUSが適用されます）。

```bash
# 検出したキーボードを確認
bash modules/core/keyboard_layout.sh --list

# 配列を対話式で設定
./ubuntu_setup.sh --only keyboard_layout

# 変更せず実行内容を確認
./ubuntu_setup.sh --only keyboard_layout --dry-run
```

このモジュールはGNOMEとシステムの基本配列をUSにし、選択したJISキーボードだけを
`keyd` で日本語配列からUSの仮想配列へ変換します。GNOMEの入力ソースは
`US` と `Mozc` の2つになります。JISの全角半角キーはCtrl+Spaceと同じ切替にし、
Ctrl+SpaceはGNOMEだけが処理するようIBus側の重複したショートカットを外します。
Mozc側の配列もUSに合わせ、起動時のひらがな入力を設定します。
`keyd` は表示方式に依存しないため、XorgとWaylandの両方で同じ機器別設定を
使用できます。

機器IDごとの選択は `/etc/keyd/ubuntu-setup-layouts.tsv` に保存します。
一時的に外したUSBキーボードの選択も保持し、再接続時に適用します。同じ
Vendor:Product IDを持つ複数のキーボードは区別できないため、同じ配列が
適用されます。配列を変更する場合はキーボードを接続して再実行してください。

Ubuntu 22.04で `keyd` がない場合は、[公式リリース v2.6.0](https://github.com/rvaiya/keyd/releases/tag/v2.6.0)
を固定のコミットからビルドします。Mozcの22.04対応は
[日本語入力の説明](japanese_input.md)を参照してください。
