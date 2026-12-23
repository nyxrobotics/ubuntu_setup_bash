#!/usr/bin/env python3
"""Keep Mozc's virtual keyboard layout US for per-device keyd remapping."""

from __future__ import annotations

import os
import re
import subprocess
import tempfile
from pathlib import Path


def config_path() -> Path:
    legacy = Path.home() / ".mozc"
    base = legacy if legacy.is_dir() else Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "mozc"
    return base / "ibus_config.textproto"


def rewrite_mozc_jp_layout(text: str) -> str:
    lines = text.splitlines(keepends=True)
    found = False
    output: list[str] = []
    i = 0
    while i < len(lines):
        line = lines[i]
        if not re.match(r"^\s*engines\s*\{", line):
            output.append(line)
            i += 1
            continue
        block = [line]
        depth = line.count("{") - line.count("}")
        i += 1
        while depth > 0 and i < len(lines):
            block.append(lines[i])
            depth += lines[i].count("{") - lines[i].count("}")
            i += 1
        block_text = "".join(block)
        if re.search(r'\bname\s*:\s*"mozc-jp"', block_text):
            found = True
            changed, count = re.subn(
                r'\blayout\s*:\s*"[^"]*"',
                'layout : "us"',
                block_text,
                count=1,
            )
            if not count:
                closing = block_text.rfind("}")
                changed = block_text[:closing].rstrip() + '\n  layout : "us"\n' + block_text[closing:]
            block_text = changed
        output.append(block_text)
    result = "".join(output)
    if not found:
        if result and not result.endswith("\n"):
            result += "\n"
        result += '\nengines {\n  name : "mozc-jp"\n  longname : "Mozc"\n  layout : "us"\n}\n'
    return result


def main() -> None:
    path = config_path()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    original = path.read_text() if path.exists() else None
    updated = rewrite_mozc_jp_layout(original or "")
    if updated == original:
        print(f"Mozc keyboard layout already US: {path}")
        return

    with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False, encoding="utf-8") as staged:
        staged.write(updated)
        staged_path = Path(staged.name)
    staged_path.chmod(0o600)
    staged_path.replace(path)
    engine = Path("/usr/lib/ibus-mozc/ibus-engine-mozc")
    if engine.exists():
        result = subprocess.run([str(engine), "--xml"], capture_output=True, text=True, timeout=15)
        if result.returncode:
            if original is None:
                path.unlink()
            else:
                path.write_text(original)
            raise RuntimeError(f"Mozc rejected the layout configuration: {result.stderr.strip()}")
    print(f"Set Mozc keyboard layout to US: {path}")


if __name__ == "__main__":
    main()
