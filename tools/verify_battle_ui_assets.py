"""Offline checks for the pinned Phase 1 fonts, variable axes and icon cmap.

No packages, network, source generation, or database access are needed.
"""
import hashlib
import json
from pathlib import Path
import re
import struct

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "assets/fonts"


def tables(data):
    result = {}
    for i in range(struct.unpack_from(">H", data, 4)[0]):
        tag, _, offset, length = struct.unpack_from(">4sIII", data, 12 + i * 16)
        result[tag.decode()] = data[offset:offset + length]
    return result


def axes(font):
    data = tables(font)["fvar"]
    offset, count, size = (struct.unpack_from(">H", data, n)[0] for n in (4, 8, 10))
    result = {}
    for i in range(count):
        tag, low, default, high = struct.unpack_from(">4siii", data, offset + i * size)
        result[tag.decode()] = tuple(v / 65536 for v in (low, default, high))
    return result


def glyph(font, point):
    data = tables(font)["cmap"]
    for i in range(struct.unpack_from(">H", data, 2)[0]):
        platform, encoding, offset = struct.unpack_from(">HHI", data, 4 + i * 8)
        if platform not in (0, 3):
            continue
        fmt = struct.unpack_from(">H", data, offset)[0]
        if fmt == 12:
            groups = struct.unpack_from(">I", data, offset + 12)[0]
            for j in range(groups):
                start, end, gid = struct.unpack_from(">III", data, offset + 16 + j * 12)
                if start <= point <= end:
                    return gid + point - start
        elif fmt == 4 and point < 65536:
            count = struct.unpack_from(">H", data, offset + 6)[0] // 2
            end_at = offset + 14
            start_at = end_at + count * 2 + 2
            delta_at = start_at + count * 2
            range_at = delta_at + count * 2
            for j in range(count):
                end = struct.unpack_from(">H", data, end_at + j * 2)[0]
                start = struct.unpack_from(">H", data, start_at + j * 2)[0]
                if start <= point <= end:
                    delta = struct.unpack_from(">h", data, delta_at + j * 2)[0]
                    distance = struct.unpack_from(">H", data, range_at + j * 2)[0]
                    if not distance:
                        return (point + delta) & 65535
                    gid = struct.unpack_from(">H", data, range_at + j * 2 + distance + (point - start) * 2)[0]
                    return (gid + delta) & 65535 if gid else 0
    return 0


def main():
    manifest = json.loads((ASSETS / "battle_ui_assets.json").read_text())
    for item in manifest["assets"]:
        data = (ASSETS / item["file"]).read_bytes()
        assert len(data) == item["bytes"], item["file"]
        assert hashlib.sha256(data).hexdigest() == item["sha256"], item["file"]
    lora = (ASSETS / "Lora.ttf").read_bytes()
    symbols = (ASSETS / "BattleSymbolsOutlined.ttf").read_bytes()
    lora_axes = axes(lora)
    symbol_axes = axes(symbols)
    assert lora_axes["wght"][0] <= 600 <= 700 <= lora_axes["wght"][2]
    for tag, lo, hi in [("FILL", 0, 1), ("wght", 100, 700), ("opsz", 20, 48), ("GRAD", -50, 200)]:
        assert symbol_axes[tag][0] <= lo <= hi <= symbol_axes[tag][2], tag
    mapping = dict(line.split() for line in (ASSETS / "BattleSymbols.codepoints").read_text().splitlines())
    dart = (ROOT / "lib/features/battle/widgets/battle_icons.dart").read_text()
    for name, code in mapping.items():
        assert glyph(symbols, int(code, 16)) > 0, name
        assert f"0x{code}, fontFamily: family" in dart, name
        assert f"'{name}':" in dart, name
    # Every default icon and every JS-switched icon used by the references.
    references = ROOT / "docs/design_references/stitch_bible_battle_ui_ux_redesign"
    static_icons = set()
    for path in references.rglob("code.html"):
        static_icons.update(re.findall(r'material-symbols-outlined[^>]*>\s*([a-z_]+)\s*</span>', path.read_text(encoding="utf-8")))
    assert static_icons <= mapping.keys(), static_icons - mapping.keys()
    for code in map(ord, "Bible kaalaman Diyos áéíóúñ"):
        if code != 32:
            assert glyph(lora, code), chr(code)
    print(json.dumps({"assets_verified": len(manifest["assets"]), "icons_verified": len(mapping), "lora_axes": lora_axes, "symbols_axes": symbol_axes}, indent=2))


if __name__ == "__main__":
    main()
