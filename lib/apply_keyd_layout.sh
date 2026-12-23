#!/bin/bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ] || [ "$#" -ne 2 ]; then
    echo 'Usage (as root): apply_keyd_layout.sh STAGING_DIR JP_LAYOUT_FILE' >&2
    exit 2
fi

staging_dir=$1
layout_file=$2
keyd_dir=/etc/keyd
config_file="$keyd_dir/jis.conf"
layout_target="$keyd_dir/ubuntu-setup-jp"
state_file="$keyd_dir/ubuntu-setup-layouts.tsv"

test -f "$staging_dir/layouts.tsv"
test -f "$layout_file"
command -v keyd >/dev/null

# Do not overwrite an unrelated file with the same name.
if [ -f "$config_file" ] && \
   ! grep -q '^# Managed by ubuntu_setup_bash' "$config_file" && \
   ! { grep -q '^include jp$' "$config_file" && \
       grep -q '^default_layout = jp$' "$config_file" && \
       grep -q '^zenkakuhankaku = C-space$' "$config_file"; }; then
    echo "Refusing to replace an unrelated keyd config: $config_file" >&2
    exit 1
fi

install -d -m 0755 "$keyd_dir"
backup_dir=$(mktemp -d /var/tmp/ubuntu-setup-keyd-backup.XXXXXX)
created_unit=0
for path in "$config_file" "$layout_target" "$state_file"; do
    if [ -e "$path" ]; then
        cp -a "$path" "$backup_dir/$(basename "$path")"
    fi
done

restore_previous() {
    code=$?
    trap - ERR
    echo "keyd setup failed; restoring previous files from $backup_dir" >&2
    for path in "$config_file" "$layout_target" "$state_file"; do
        old="$backup_dir/$(basename "$path")"
        if [ -e "$old" ]; then
            cp -a "$old" "$path"
        else
            rm -f "$path"
        fi
    done
    if [ "$created_unit" = 1 ]; then
        rm -f /etc/systemd/system/keyd.service
    fi
    systemctl daemon-reload || true
    if systemctl is-active --quiet keyd; then
        systemctl restart keyd || true
    fi
    exit "$code"
}
trap restore_previous ERR

install -m 0644 "$layout_file" "$layout_target"
install -m 0644 "$staging_dir/layouts.tsv" "$state_file"
if [ -f "$staging_dir/jis.conf" ]; then
    install -m 0644 "$staging_dir/jis.conf" "$config_file"
    check_output=$(keyd check "$config_file" 2>&1)
    printf '%s\n' "$check_output"
    if [[ $check_output == *'WARNING:'* ]]; then
        echo 'keyd reported a configuration warning.' >&2
    fi
    [[ $check_output != *'WARNING:'* ]]
else
    rm -f "$config_file"
fi

if ! systemctl cat keyd.service >/dev/null 2>&1; then
    keyd_binary=$(command -v keyd)
    cat > /etc/systemd/system/keyd.service <<EOF
[Unit]
Description=Per-device keyboard layouts (keyd)
After=systemd-udevd.service

[Service]
Type=simple
ExecStart=$keyd_binary
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF
    created_unit=1
fi
systemctl daemon-reload
systemctl enable --now keyd.service
systemctl restart keyd.service
sleep 1
systemctl is-active --quiet keyd.service
trap - ERR
echo "Installed per-device keyboard settings. Backup: $backup_dir"
