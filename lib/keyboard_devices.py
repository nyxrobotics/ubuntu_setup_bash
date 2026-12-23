#!/usr/bin/env python3
"""Discover physical keyboards and prepare per-device keyd configuration."""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Callable


DEVICE_ID = re.compile(r"^[0-9a-f]{4}:[0-9a-f]{4}$")
VALID_LAYOUTS = {"jp", "us", "skip"}


@dataclass(frozen=True)
class Keyboard:
    event: str
    name: str
    device_id: str
    bus: str

    @property
    def kind(self) -> str:
        if self.bus == "0011":
            return "本体内蔵候補"
        if self.bus == "0003":
            return "USB/KVM"
        return "その他"


def udev_properties(event: Path) -> dict[str, str]:
    result = subprocess.run(
        ["udevadm", "info", "--query=property", f"--path={event}"],
        text=True,
        capture_output=True,
        check=False,
    )
    if result.returncode:
        return {}
    return dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)


def detect_base_layout(
    keyboard_default: Path = Path("/etc/default/keyboard"),
    gsettings_get: Callable[[], str] | None = None,
) -> str:
    """Detect the active base XKB layout ('us' or 'jp') from GNOME or /etc/default/keyboard."""
    sources = ""
    if gsettings_get is not None:
        sources = gsettings_get()
    else:
        try:
            result = subprocess.run(
                ["gsettings", "get", "org.gnome.desktop.input-sources", "sources"],
                text=True,
                capture_output=True,
                check=False,
            )
            if result.returncode == 0:
                sources = result.stdout
        except OSError:
            sources = ""

    match = re.search(r"\('xkb',\s*'([^']+)'\)", sources)
    if match:
        layout = match.group(1).split("+", 1)[0].lower()
        if layout in {"us", "jp"}:
            return layout

    if keyboard_default.is_file():
        for line in keyboard_default.read_text().splitlines():
            m = re.match(r'^\s*XKBLAYOUT\s*=\s*"?([^"\s,]+)', line)
            if m:
                layout = m.group(1).lower()
                if layout in {"us", "jp"}:
                    return layout

    return ""


def discover_keyboards(
    input_dir: Path = Path("/sys/class/input"),
    properties: Callable[[Path], dict[str, str]] = udev_properties,
) -> list[Keyboard]:
    keyboards = []
    for event in sorted(input_dir.glob("event*"), key=lambda p: int(p.name[5:])):
        device = event / "device"
        if "/virtual/" in str(event.resolve()):
            continue
        props = properties(event)
        if props.get("ID_INPUT_KEYBOARD") != "1":
            continue
        try:
            name = (device / "name").read_text().strip()
            vendor = (device / "id/vendor").read_text().strip().lower()
            product = (device / "id/product").read_text().strip().lower()
            bus = (device / "id/bustype").read_text().strip().lower()
        except OSError:
            continue
        device_id = f"{vendor}:{product}"
        if not DEVICE_ID.fullmatch(device_id) or "keyd virtual" in name.lower():
            continue
        keyboards.append(Keyboard(event.name, name, device_id, bus))
    return keyboards


def read_state(
    path: Path,
    legacy_config: Path,
    keyboards: list[Keyboard] | None = None,
    base_layout: str = "",
) -> dict[str, tuple[str, str]]:
    selections: dict[str, tuple[str, str]] = {}
    if path.is_file():
        for line in path.read_text().splitlines():
            parts = line.split("\t", 2)
            if len(parts) == 3 and DEVICE_ID.fullmatch(parts[0]) and parts[1] in VALID_LAYOUTS:
                selections[parts[0]] = (parts[1], parts[2])
    elif legacy_config.is_file():
        in_ids = False
        for raw in legacy_config.read_text().splitlines():
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("[") and line.endswith("]"):
                in_ids = line == "[ids]"
                continue
            if not in_ids:
                continue
            match = re.fullmatch(r"(?:k:)?([0-9a-f]{4}:[0-9a-f]{4})", line.lower())
            if match:
                selections[match.group(1)] = ("jp", "以前の keyd 設定")

        # In keyd's jis.conf, any connected keyboard not listed in [ids] passes
        # through unchanged and uses the active base XKB layout (typically US).
        if keyboards:
            fallback_layout = base_layout if base_layout in {"us", "jp"} else "us"
            for keyboard in keyboards:
                if keyboard.device_id not in selections:
                    selections[keyboard.device_id] = (fallback_layout, keyboard.name)
    return selections


def format_layout_label(layout: str) -> str:
    if layout == "jp":
        return "JP"
    if layout == "us":
        return "US"
    if layout == "skip":
        return "除外(USベース)"
    return ""


def choose_layouts(
    keyboards: list[Keyboard],
    previous: dict[str, tuple[str, str]],
    ask: Callable[[str], str] = input,
    base_layout: str = "",
) -> dict[str, tuple[str, str]]:
    if not keyboards:
        raise ValueError("キーボードが検出されません。接続を確認してから再実行してください。")
    selected = previous.copy()
    groups: dict[str, list[Keyboard]] = {}
    for keyboard in keyboards:
        groups.setdefault(keyboard.device_id, []).append(keyboard)

    print("検出したキーボードの配列を選んでください。")
    for device_id, group in groups.items():
        for keyboard in group:
            print(f"  {keyboard.event}: {keyboard.name} [{keyboard.kind}, {device_id}]")
        if len(group) > 1:
            print("  同じ機器IDのため、このグループには同じ配列が適用されます。")
        saved_layout = selected.get(device_id, ("", ""))[0]
        if saved_layout in VALID_LAYOUTS:
            current = saved_layout
            suffix = f"（現在: {format_layout_label(current)}、Enterで維持）"
        elif base_layout in {"us", "jp"}:
            current = base_layout
            suffix = f"（現在: {format_layout_label(current)} [現行ベース]、Enterで維持）"
        else:
            current = ""
            suffix = ""
        while True:
            answer = ask(f"  {device_id} の配列 [J=日本語/U=US/S=除外(USベース)] {suffix}: ").strip().lower()
            if not answer and current:
                answer = current
            if answer in {"j", "jp", "jis"}:
                selected[device_id] = ("jp", group[0].name)
                break
            if answer in {"u", "us"}:
                selected[device_id] = ("us", group[0].name)
                break
            if answer in {"s", "skip"}:
                selected[device_id] = ("skip", group[0].name)
                break
            print("  J、U、S のいずれかを入力してください。")

    disconnected = set(selected) - set(groups)
    if disconnected:
        print("未接続のキーボード設定は保持します:")
        for device_id in sorted(disconnected):
            layout, name = selected[device_id]
            print(f"  {name} [{device_id}]: {format_layout_label(layout)}")
    return selected


def write_staging(directory: Path, selected: dict[str, tuple[str, str]]) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    state = "".join(
        f"{device_id}\t{layout}\t{name.replace(chr(9), ' ').replace(chr(10), ' ')}\n"
        for device_id, (layout, name) in sorted(selected.items())
    )
    (directory / "layouts.tsv").write_text(state)
    jis_ids = [device_id for device_id, (layout, _) in sorted(selected.items()) if layout == "jp"]
    if jis_ids:
        config = "\n".join(
            [
                "# Managed by ubuntu_setup_bash. Re-run keyboard_layout to change devices.",
                "[ids]",
                *(f"k:{device_id}" for device_id in jis_ids),
                "",
                "include ubuntu-setup-jp",
                "",
                "[global]",
                "default_layout = jp",
                "",
                "[main]",
                "grave = C-space",
                "zenkakuhankaku = C-space",
                "",
            ]
        )
        (directory / "jis.conf").write_text(config)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list", action="store_true", help="検出結果だけを表示")
    parser.add_argument("--output-dir", type=Path, help="設定ファイルの一時出力先")
    parser.add_argument("--state-file", type=Path, default=Path("/etc/keyd/ubuntu-setup-layouts.tsv"))
    parser.add_argument("--legacy-config", type=Path, default=Path("/etc/keyd/jis.conf"))
    args = parser.parse_args()

    keyboards = discover_keyboards()
    base_layout = detect_base_layout()
    previous = read_state(args.state_file, args.legacy_config, keyboards=keyboards, base_layout=base_layout)
    if args.list:
        for keyboard in keyboards:
            if keyboard.device_id in previous:
                layout = previous[keyboard.device_id][0]
            elif base_layout:
                layout = f"{base_layout}(ベース)"
            else:
                layout = "未設定"
            print(f"{keyboard.event}\t{keyboard.kind}\t{keyboard.name}\t{keyboard.device_id}\t{layout}")
        return 0
    if not args.output_dir:
        parser.error("--output-dir が必要です")
    if not sys.stdin.isatty():
        parser.error("対話式の設定です。端末で実行してください")
    try:
        selected = choose_layouts(keyboards, previous, base_layout=base_layout)
    except (EOFError, KeyboardInterrupt, ValueError) as exc:
        print(f"中止: {exc}", file=sys.stderr)
        return 1
    write_staging(args.output_dir, selected)
    print("選択を記録しました。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
