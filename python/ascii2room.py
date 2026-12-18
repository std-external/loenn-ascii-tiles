#!/usr/bin/env python3
"""ascii2room — 把 ASCII 点阵逐格写进 Celeste 地图 .bin。

Celeste 1.4+ 的地图里，实心方块层（solids）和背景层（bg）就是一张
「每格一个字符」的字符画（innerText）：

    solids:  '3' 雪地  '1' 泥土  '4' 钢架  '5' 塔  '6' 石头  '7' 水泥
             '8' 岩石  '9' 木  'a'.. 等（见 Content/Graphics/ForegroundTiles.xml）
    bg:      '1' bgDirt '2' bgBrick ...（见 BackgroundTiles.xml）
    '0' = 空格

所以只需要把你自己画的 ASCII 点阵按图例换成这些字符，写回房间的
solids / bg 的 innerText 即可，1 格 = 8 像素。

子命令:
  list    map.bin                         列出地图里的房间
  export  map.bin ROOM out.txt            把房间的 solids/bg 导出成 ASCII
  import  map.bin ROOM grid.txt           把 ASCII 写进已有房间（可自动改房间尺寸）
  new-room map.bin NAME grid.txt          以模板房间克隆出一个新房间并写入 ASCII

例:
  python3 ascii2room.py import MyMap.bin lvl_3 room.txt
  python3 ascii2room.py new-room MyMap.bin lvl_new room.txt -o NewMap.bin
"""
import argparse
import copy
import os
import sys

from celeste_bin import (B, Element, I, S, Value, decode_map, encode_map)

# 原版 ForegroundTiles.xml 里定义的地形字符（'0' 是空）
SOLID_CHARS = "013456789abcdefgGhijklmn"
# 原版 BackgroundTiles.xml 里定义的地形字符（'0' 是空）
BG_CHARS = "0123456789abcde"
EMPTY = "0"
DEFAULT_SOLID = "3"      # 3 = snow（雪山/雪地），原版最常见的实心块
DEFAULT_BG = "b"         # b = bgSnow
LAYERS = ("solids", "bg")


# --------------------------------------------------------------------------
# 地图结构小工具
# --------------------------------------------------------------------------
def get_levels(root):
    for c in root.children:
        if c.name == "levels":
            return c
    raise SystemExit("这个 bin 里没有 <levels> 节点，不是正常的 Celeste 地图？")


def rooms(root):
    return get_levels(root).children


def norm_name(s):
    s = s.strip()
    return s if s.startswith("lvl_") else "lvl_" + s


def find_room(root, name):
    want = norm_name(name)
    for r in rooms(root):
        if r.get("name") == want:
            return r
    # 也允许只写去掉 lvl_ 前缀的短名
    for r in rooms(root):
        n = str(r.get("name", ""))
        if n[4:] == name or n == name:
            return r
    names = ", ".join(str(r.get("name")) for r in rooms(root))
    raise SystemExit(f"没找到房间 {name!r}；地图里有: {names}")


def get_or_make_layer(room, layer):
    for c in room.children:
        if c.name == layer:
            return c
    el = Element(layer)
    if layer in LAYERS:
        el.attrs["offsetX"] = I(0)
        el.attrs["offsetY"] = I(0)
    elif layer.endswith("tiles"):
        el.attrs["offsetX"] = I(0)
        el.attrs["offsetY"] = I(0)
        el.attrs["tileset"] = S("Scenery")
        el.attrs["exportMode"] = B(0)
    room.children.append(el)
    return el


def get_or_make_child(room, name):
    for c in room.children:
        if c.name == name:
            return c
    el = Element(name)
    if name in ("entities", "triggers", "bgdecals", "fgdecals") or name.endswith("tiles"):
        el.attrs["offsetX"] = I(0)
        el.attrs["offsetY"] = I(0)
    room.children.append(el)
    return el


def room_dims_tiles(room):
    w = int(room.get("width", 0))
    h = int(room.get("height", 0))
    return w // 8, h // 8


# --------------------------------------------------------------------------
# ASCII <-> 地形网格
# --------------------------------------------------------------------------
def parse_mapping(spec, layer, solid_char):
    """--map "#=3,^=4" 以及默认图例 -> {char: tile_char}"""
    valid = SOLID_CHARS if layer == "solids" else BG_CHARS
    m = {
        ".": "0", " ": "0", "\t": "0", "_": "0", "x": "0", "X": "0",
        "#": solid_char,
    }
    # 已经写成 Celeste 地形字符的，直接放行（'0' 是空）
    for ch in valid:
        if ch != "0":
            m[ch] = ch
    m["0"] = "0"
    if spec:
        for part in spec.split(","):
            part = part.strip()
            if not part:
                continue
            if "=" not in part or len(part) < 3:
                raise SystemExit(f"--map 的项要写成 『符号=地形字符』，例如 '#=3,^=4'（这里是 {part!r}）")
            k, v = part.split("=", 1)
            k = k.strip()
            v = v.strip()
            if len(k) != 1:
                raise SystemExit(f"--map 左边的符号必须是单个字符: {k!r}")
            if len(v) != 1:
                raise SystemExit(f"--map 右边的地形字符必须是单个字符: {v!r}")
            if v not in valid:
                print(f"[警告] {v!r} 不在原版 {'前景' if layer == 'solids' else '背景'}地形字符表 {valid} 里（mod 自定义地形可忽略）", file=sys.stderr)
            m[k] = v
    return m


def ascii_to_grid(text, mapping, layer):
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    # 去掉文件末尾的空行（不是网格的一部分）
    while lines and lines[-1].strip() == "":
        lines.pop()
    if not lines:
        raise SystemExit("点阵文件是空的")
    cols = max(len(line) for line in lines)
    rows = []
    unknown = {}
    for y, line in enumerate(lines):
        if len(line) < cols:
            line = line + " " * (cols - len(line))
        out = []
        for x, ch in enumerate(line):
            if ch not in mapping:
                unknown.setdefault(ch, (x, y))
                out.append("?")
            else:
                out.append(mapping[ch])
        rows.append("".join(out))
    if unknown:
        detail = ", ".join(f"{ch!r}@{pos[0]},{pos[1]}" for ch, pos in unknown.items())
        valid = SOLID_CHARS if layer == "solids" else BG_CHARS
        raise SystemExit(
            f"点阵里有不认识的字符: {detail}\n"
            f"  默认认识: # . 空格 和原版地形字符 {valid}\n"
            f"  别的字符请用 --map '符号=地形字符' 指定，例如 --map '#=3,^=4,*=7'"
        )
    # 去掉行尾的空白（空字符），缩短体积；全空的行保留成空行
    rows = [r.rstrip(EMPTY) for r in rows]
    while rows and rows[-1] == "":
        rows.pop()
    if not rows:
        rows = [""]
    return rows


def grid_to_text(rows):
    return "\n".join(rows)


def read_grid_from_room(room, layer, pretty=False, solid_char=DEFAULT_SOLID):
    cols, rows_n = room_dims_tiles(room)
    el = get_or_make_layer(room, layer)
    text = el.get("innerText", "") or ""
    lines = text.replace("\r\n", "\n").split("\n") if text else []
    out_rows = []
    for y in range(rows_n):
        line = lines[y] if y < len(lines) else ""
        line = line.ljust(cols, "0")[:cols]
        if pretty:
            chars = []
            for ch in line:
                if ch == "0":
                    chars.append(".")
                elif ch == solid_char:
                    chars.append("#")
                else:
                    chars.append(ch)
            line = "".join(chars)
        out_rows.append(line.rstrip("." if pretty else "0") if pretty else line)
    if pretty:
        out_rows = [r.rstrip(".") for r in out_rows]
        while out_rows and out_rows[-1] == "":
            out_rows.pop()
    return "\n".join(out_rows) + ("\n" if out_rows else "")


def apply_grid(room, layer, rows, resize=True, quiet=False):
    cols = max((len(r) for r in rows), default=0)
    row_n = len(rows)
    rows = [r.ljust(cols, "0") for r in rows]
    w_old, h_old = room_dims_tiles(room)
    if (cols, row_n) != (w_old, h_old):
        if resize:
            room.attrs["width"] = I(cols * 8)
            room.attrs["height"] = I(row_n * 8)
            if not quiet:
                print(f"  房间尺寸 {w_old}x{h_old} 格 -> {cols}x{row_n} 格（{cols*8}x{row_n*8} 像素）")
        else:
            if cols > w_old or row_n > h_old:
                raise SystemExit(
                    f"点阵 {cols}x{row_n} 比房间 {w_old}x{h_old} 大；去掉 --no-resize 或换大点的房间"
                )
    el = get_or_make_layer(room, layer)
    if "offsetX" not in el.attrs:
        el.attrs["offsetX"] = I(0)
    if "offsetY" not in el.attrs:
        el.attrs["offsetY"] = I(0)
    el.attrs["innerText"] = S(grid_to_text(rows))
    return cols, row_n


# --------------------------------------------------------------------------
# 子命令
# --------------------------------------------------------------------------
def cmd_list(args):
    pkg, root = decode_map(open(args.map, "rb").read())
    print(f"{args.map}  (package={pkg})")
    for i, r in enumerate(rooms(root)):
        wt, ht = room_dims_tiles(r)
        solid = get_or_make_layer(r, "solids").get("innerText", "") or ""
        filled = sum(1 for ch in solid if ch not in "0\n")
        print(f"  [{i:2}] {r.get('name'):<16} x={r.get('x')} y={r.get('y')} "
              f"{int(r.get('width'))}x{int(r.get('height'))}px ({wt}x{ht}格) "
              f"实体={len(get_or_make_child(r, 'entities').children)} "
              f"实心格={filled}")


def cmd_export(args):
    pkg, root = decode_map(open(args.map, "rb").read())
    room = find_room(root, args.room)
    text = read_grid_from_room(room, args.layer, pretty=args.pretty, solid_char=args.solid)
    if args.out == "-":
        sys.stdout.write(text)
    else:
        open(args.out, "w", encoding="utf-8", newline="\n").write(text)
        print(f"已导出 {room.get('name')} 的 {args.layer} 到 {args.out}")


def cmd_import(args):
    pkg, root = decode_map(open(args.map, "rb").read())
    room = find_room(root, args.room)
    text = open(args.grid, "r", encoding="utf-8-sig").read()
    mapping = parse_mapping(args.map_spec, args.layer, args.solid)
    rows = ascii_to_grid(text, mapping, args.layer)
    cols, row_n = apply_grid(room, args.layer, rows, resize=not args.no_resize)
    _write_back(args, pkg, root, f"已写入 {room.get('name')} 的 {args.layer}: {cols}x{row_n} 格")


def cmd_new_room(args):
    pkg, root = decode_map(open(args.map, "rb").read())
    lv = get_levels(root)
    if args.template:
        base = find_room(root, args.template)
    else:
        if not lv.children:
            raise SystemExit("地图里没有可当模板的房间，用 --template 指定一个")
        base = lv.children[0]
    text = open(args.grid, "r", encoding="utf-8-sig").read()
    mapping = parse_mapping(args.map_spec, "solids", args.solid)
    rows = ascii_to_grid(text, mapping, "solids")
    cols = max((len(r) for r in rows), default=0)
    row_n = len(rows)

    new = copy.deepcopy(base)
    new.attrs["name"] = S(norm_name(args.name))
    new.attrs["width"] = I(cols * 8)
    new.attrs["height"] = I(row_n * 8)
    if args.x is not None:
        new.attrs["x"] = I(args.x)
    else:
        right = max((int(r.get("x", 0)) + int(r.get("width", 0)) for r in lv.children), default=0)
        new.attrs["x"] = I(right + 64)
    if args.y is not None:
        new.attrs["y"] = I(args.y)
    # 新房间只保留图层骨架，别把模板房间的实体/装饰抄过来
    for c in list(new.children):
        if c.name in ("entities", "triggers", "bgdecals", "fgdecals"):
            c.children = []
        elif c.name.endswith("tiles"):
            c.children = []
    for nm in ("solids", "bg", "fgtiles", "bgtiles", "objtiles", "entities", "triggers", "bgdecals", "fgdecals"):
        get_or_make_child(new, nm)
    # solids 写入点阵，bg 默认全空；也可用 --bg 给第二张点阵
    apply_grid(new, "solids", rows, resize=False, quiet=True)
    bg_rows = None
    if args.bg:
        bg_text = open(args.bg, "r", encoding="utf-8-sig").read()
        bg_map = parse_mapping(args.map_spec, "bg", args.bg_solid)
        bg_rows = ascii_to_grid(bg_text, bg_map, "bg")
        apply_grid(new, "bg", bg_rows, resize=False, quiet=True)
    else:
        el = get_or_make_layer(new, "bg")
        el.attrs["innerText"] = S("")
    # 可选：在某个格子放玩家出生点
    if args.player:
        try:
            px, py = [int(v) for v in args.player.replace("x", ",").split(",")]
        except ValueError:
            raise SystemExit("--player 写成 格x,格y，例如 --player 2,20")
        if not (0 <= px < cols and 0 <= py < row_n):
            raise SystemExit(f"--player {px},{py} 超出点阵范围 {cols}x{row_n}")
        ents = get_or_make_child(new, "entities")
        pl = Element("player")
        pl.attrs["id"] = I(args.player_id)
        pl.attrs["x"] = I(px * 8 + 4)
        pl.attrs["y"] = I(py * 8 + 8)
        ents.children.append(pl)
    lv.children.append(new)
    _write_back(args, pkg, root, f"已新建房间 {new.get('name')}: {cols}x{row_n} 格，"
                                 f"x={new.get('x')} y={new.get('y')}")


def _write_back(args, pkg, root, msg):
    out = args.out or args.map
    data = encode_map(pkg, root)
    if os.path.abspath(out) == os.path.abspath(args.map) and not args.no_backup:
        bak = args.map + ".bak"
        if not os.path.exists(bak):
            with open(bak, "wb") as f:
                f.write(open(args.map, "rb").read())
            print(f"  原文件已备份到 {bak}")
    with open(out, "wb") as f:
        f.write(data)
    print(f"{msg} -> {out}")


def main():
    ap = argparse.ArgumentParser(description="把 ASCII 点阵逐格写进 Celeste .bin 地图")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("list", help="列出地图里的房间")
    p.add_argument("map")
    p.set_defaults(func=cmd_list)

    p = sub.add_parser("export", help="把房间的 solids/bg 导出为 ASCII")
    p.add_argument("map")
    p.add_argument("room")
    p.add_argument("out", help="输出文本文件，'-' 表示打到屏幕")
    p.add_argument("--layer", choices=LAYERS, default="solids")
    p.add_argument("--pretty", action="store_true", help="把空写成 .，把 solid 字符写成 #")
    p.add_argument("--solid", default=DEFAULT_SOLID, help="--pretty 时把哪个地形字符写成 #（默认 3=雪地）")
    p.set_defaults(func=cmd_export)

    p = sub.add_parser("import", help="把 ASCII 点阵写进已有房间（默认自动改房间宽高）")
    p.add_argument("map")
    p.add_argument("room")
    p.add_argument("grid")
    p.add_argument("--layer", choices=LAYERS, default="solids")
    p.add_argument("--map", dest="map_spec", default="", help="额外图例 符号=地形字符，如 '#=3,^=4'")
    p.add_argument("--solid", default=DEFAULT_SOLID, help="# 对应的地形字符（默认 3=雪地）")
    p.add_argument("--no-resize", action="store_true", help="不许改房间宽高（点阵必须放得下）")
    p.add_argument("-o", "--out", help="输出文件（默认原地改，并留 .bak 备份）")
    p.set_defaults(func=cmd_import)

    p = sub.add_parser("new-room", help="克隆一个模板房间当新房间并写入点阵")
    p.add_argument("map")
    p.add_argument("name", help="新房间名（自动加 lvl_ 前缀）")
    p.add_argument("grid")
    p.add_argument("--template", help="从哪个房间克隆结构（默认第一个房间）")
    p.add_argument("--x", type=int, help="房间左上角 X（像素）")
    p.add_argument("--y", type=int, help="房间左上角 Y（像素）")
    p.add_argument("--map", dest="map_spec", default="", help="额外图例 符号=地形字符")
    p.add_argument("--solid", default=DEFAULT_SOLID)
    p.add_argument("--bg", help="背景层 bg 的点阵文件（可选）")
    p.add_argument("--bg-solid", default=DEFAULT_BG, help="bg 点阵里 # 对应的背景地形字符（默认 b=bgSnow）")
    p.add_argument("--player", help="在 格x,格y 放一个 player 出生点（可选）")
    p.add_argument("--player-id", type=int, default=0)
    p.add_argument("-o", "--out", help="输出文件（默认原地改，并留 .bak 备份）")
    p.add_argument("--no-backup", action="store_true")
    p.set_defaults(func=cmd_new_room)

    args = ap.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
