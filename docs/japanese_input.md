# 日本語入力（Mozc）

`./ubuntu_setup.sh --only japanese_input` を実行すると、IBus/Mozc を導入し、
Mozc が起動したときの入力モードをひらがなに設定します。GNOME の入力ソースに
Mozc を追加して Ctrl+Space で切り替えられるようにします。既存のキーボード配列は
変更しません。

Ctrl+SpaceはGNOME側だけに登録し、IBus側の重複した登録を外します。
内蔵・外付けキーボードの配列を個別に設定する場合は
[キーボード配列設定](keyboard_layout.md)を実行してください。

Ubuntu 22.04 の標準 Mozc（2.26.4220）は `active_on_launch` に未対応です。
このモジュールは必要な場合に公式の `jammy-backports` を有効にして新しい
Mozc を導入し、ユーザーの `ibus_config.textproto` に
`active_on_launch: True` を設定します。既存の Mozc の配列設定などは保持します。
パッケージと設定は再起動後も残り、モジュールは再実行できます。

Ubuntu 24.04 では同じ設定を標準の Mozc に適用します。Ubuntu 20.04 で
利用可能な Mozc がこの設定に未対応の場合は警告を表示します。

IBus が動作中なら設定後に再起動します。動作中でなければ一度ログアウトして
再ログインしてください。英語入力から Ctrl+Space で Mozc に切り替え、`a` を押して
`あ` になることを確認できます。

参考: [Mozc の設定方法](https://github.com/google/mozc/blob/master/docs/configurations.md#activate-mozc-on-launch)、
[Ubuntu 22.04 backports の Mozc](https://packages.ubuntu.com/jammy-backports/ibus-mozc)。
