#!/usr/bin/env python3
"""Let GNOME handle Ctrl+Space, without a second IBus toggle."""

from __future__ import annotations

import ast
import subprocess
import sys


def parse_gsettings_list(value: str) -> list[str]:
    if value.startswith("@as "):
        value = value[4:]
    parsed = ast.literal_eval(value)
    if not isinstance(parsed, list) or any(not isinstance(item, str) for item in parsed):
        raise ValueError(f"Unexpected gsettings value: {value}")
    return parsed


def is_ctrl_space(key: str) -> bool:
    normalized = key.casefold().replace("ctrl", "control").replace(" ", "")
    return normalized in {"control+space", "<control>space", "<control>+space"}


def update_list(schema: str, key: str, transform) -> None:
    result = subprocess.run(
        ["gsettings", "get", schema, key], text=True, capture_output=True, check=False
    )
    if result.returncode:
        print(f"Skipping unavailable gsettings key: {schema} {key}", file=sys.stderr)
        return
    current = parse_gsettings_list(result.stdout.strip())
    desired = transform(current)
    if desired != current:
        subprocess.run(["gsettings", "set", schema, key, str(desired)], check=True)
        print(f"Updated {schema} {key}: {desired}")


def main() -> None:
    update_list(
        "org.gnome.desktop.wm.keybindings",
        "switch-input-source",
        lambda keys: ["<Control>space"] + [key for key in keys if not is_ctrl_space(key)],
    )
    update_list(
        "org.freedesktop.ibus.general.hotkey",
        "trigger",
        lambda keys: [key for key in keys if not is_ctrl_space(key)],
    )


if __name__ == "__main__":
    main()
