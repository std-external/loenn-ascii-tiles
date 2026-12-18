# loenn-ascii-tiles

把一张 **ASCII 点阵**（一个字符 = 一格 8×8 像素）直接变成 Celeste 房间里的实体方块（fg tiles），
不用再对着 Lönn 一格格数。

两种用法：

| 做法 | 适合 | 文件 |
|---|---|---|
| **Lönn 脚本**（推荐，在编辑器里点一下房间就生成，可 Ctrl+Z） | 在 Lönn 里画图的人 | `Loenn/scripts/asciiToTiles.lua` |
| **Python 命令行**（不打开 Lönn，直接改 `.bin`） | 脚本化 / 批量 / 没装 LoennScripts | `python/ascii2room.py` |

---

## 一、Lönn 脚本 `asciiToTiles`

这是一个 [Lönn](https://github.com/CelestialCartographers/Loenn) 的
[LoennScripts](https://github.com/JaThePlayer/LoennScripts) 插件版 mod
（目录结构是标准 Everest mod，`Loenn/scripts/` 里放脚本）。

### 安装

1. 装好 Everest、Lönn 和 **LoennScripts**（scripts 工具在 Lönn 里就是它提供的）。
2. 把本目录（整个 `loenn-ascii-tiles` 文件夹，里面有 `everest.yaml` 和 `Loenn/`）
   复制/软链到 Celeste 的 `Mods/` 目录里。
3. 重启 Lönn。

### 使用

1. 选 Lönn 的 `scripts` 工具，列表里会出现 **ASCII To Tiles**（来源写 `LoennAsciiTiles`）。
2. 点你要填的房间（和放实体一样点一下）。
3. 在弹窗里填参数，`Run Script`。

### 列表里没有？特别是 Clöver 等内置 LoennScripts 的编辑器

Lönn 的 LoennScripts 只从「Everest 模组」里找外部脚本：`Celeste/Mods/<任意 mod>/Loenn/scripts/*.lua`
（带 `everest.yaml` 的文件夹或 zip，也就是本仓库根目录那样，或 release 里的 `LoennAsciiTiles-1.0.0.zip`）。
如果编辑器把 LoennScripts 内置了、但没去扫 `Mods/`（或在设置里没指对 Celeste 目录），就会看不到本 mod。

两个绕法都不用改编辑器：

- **用 LoennScripts 自带脚本**：scripts 工具的列表里选 `_Register Script`（`_Run From File` 也行），
  `from` 文件选本仓库的 `Loenn/scripts/asciiToTiles.lua`，`cloneFile=true`、`name` 随便起个
  （比如 `asciiToTiles`）→ 它会把脚本存进 LoennScripts 自己的持久化里并立刻出现在脚本列表，
  之后就像普通脚本一样用（参数窗口照常弹）。`_Run From File` 则是每次都临时跑一次。
- **塞进内置脚本目录**：在编辑器安装目录里找到 LoennScripts 自带的 `scripts` 文件夹
  （里面有 `replaceTiles.lua`、`speenChange.lua` 这些），把 `asciiToTiles.lua` 放进去，重启。

还不行就看编辑器的 `run.log`（Lönn 在 `%LocalAppData%/Loenn/run.log`，
macOS 在 `~/Library/Application Support/Lönn/run.log`）里有没有 `Failed to load script` / traceback。

参数（`parameters`）：

| 参数 | 默认 | 说明 |
|---|---|---|
| `gridFile` | 空 | ASCII 点阵的 `.txt` 文件路径（用文件选择按钮选） |
| `gridText` | 空 | 不想用文件时，直接在这里写点阵，行用 `;` 分隔（`gridFile` 非空时忽略） |
| `solidChar` | `#` | **哪个字符算实体方块**（必须正好一个字符） |
| `solidTile` | `3` | 这个实体方块用哪种 FG 地形（下拉：3=Snow、7=Cement、1=Dirt…，选名字，存的是地形字符） |
| `borderTile` | `7` | 外围那圈「另一种实体方块」用的地形（下拉同上） |
| `borderHorizontal` | `1` | 外围边框 **左右** 各加多少格（横向厚度） |
| `borderVertical` | `1` | 外围边框 **上下** 各加多少格（纵向厚度） |
| `resizeRoom` | `true` | 房间尺寸自动改成 = 点阵 + 边框；`false` 则按 `offsetX/offsetY` 写到房间左上角，要求放得下 |
| `offsetX` | `0` | 额外横向偏移（格） |
| `offsetY` | `0` | 额外纵向偏移（格） |

行为：

- 点阵里**除了 `solidChar` 以外的任何字符**（空格、`.`、`a`、`+`… 随便多少种）→ 一律空气（`0`）。
- 每行长度可以不一样，短的行右边按空气补齐；行数 = 非尾部空行数（文件末尾的空行会被忽略）。
- 点阵第 1 行 = 房间最上面一行，第 1 列 = 最左边一列。
- 外围边框是个矩形环：左右 `borderHorizontal` 格厚、上下 `borderVertical` 格厚。
- 原房间已有的 fg tiles 会被整层替换；bg、实体、装饰都不动；房间大小改变时实体跟着房间走（Loenn 的
  `directionalResize`）。脚本每步都有校验，出错不会留下改了一半的房间。
- LoennScripts 会记快照，不满意 **Ctrl+Z** 撤回。

示例点阵见 `examples/room.txt`：

```
####....
#.......
#...###.
........
....###.
#.......
########
```

`borderHorizontal=1, borderVertical=2, solidTile=3, borderTile=7, resizeRoom=true` 的结果（7×7 → 9×11）：

```
777777777
777777777
7333300007
7300000007
7300033307
7000000007
7000033307
7300000007
7333333337
777777777
777777777
```

---

## 二、Python 命令行 `python/ascii2room.py`

不依赖 Lönn，直接读写 Celeste 的 `.bin`（BinaryPacker 格式，纯 Python 实现，无第三方库）。
`0` = 空气，其他字符就是地形字符——**Mod 自定义地形字符（比如 `t`、`Y`）也能直接写**。

```bash
python3 python/ascii2room.py list   MyMap.bin                 # 列出房间（尺寸/实体数/实心格数）
python3 python/ascii2room.py export MyMap.bin lvl_3 room.txt --pretty   # 导出已有房间为 #/. 点阵
python3 python/ascii2room.py import MyMap.bin lvl_3 room.txt           # 把点阵写进已有房间（自动改房间尺寸）
python3 python/ascii2room.py new-room MyMap.bin lvl_demo room.txt --player 2,14  # 克隆模板房间当新房间
```

`import` / `new-room` 的图例：

- `#` → `--solid` 指定的地形字符（默认 `3` = 雪地）
- `.`、空格、`_`、`x`、`X` → 空气
- 原版地形字符（`1 3 4 5 6 7 8 9 a b c d e f g G h i j k l m n` 等，见
  `Content/Graphics/ForegroundTiles.xml`）可以直接写，就是那个地形
- 其他字符用 `--map '^=4,*=7'` 指定（`符号=地形字符`，逗号分隔）
- `--layer bg` 写背景层（`#` 对应 `--bg-solid`，默认 `b` = bgSnow）

`new-room` 还会自动找地图里最靠右的房间，把新房间放到它右边（或 `--x/--y` 指定），
可用 `--bg room_bg.txt` 同时给背景层点阵，`--player 格x,格y` 放出生点，`--template lvl_1` 选模板房间。
原地改时会留 `.bak` 备份（已存在则不覆盖）。

---

## 三、测过什么

- 地图读写：对原版 27 张 `.bin`（`Content/Maps/*.bin`）做 解开→重新打包→再解开 的往返，内容逐字段一致，体积 1.00×。
- 生成结果：用 celeste-next-gym（`gym` CLI）的解码/模拟器 `check` 检查新建的房间 → `status: ok`
  （能加载、30 帧模拟正常、不死亡），并渲染出图确认雪地/水泥两种方块都在正确位置。
- Lönn 脚本：用 Lönn v1.0.13 的 `structs.room` / `structs.tiles` / `utils.matrix` 模块在 LuaJIT 里跑
  （`test/test_loenn_script.lua`），覆盖：文件点阵、`;` 内联点阵、偏移、`resizeRoom=false` 放不下报错、
  `solidChar` 不是一个字符报错、多种非 `#` 字符全变空气、横竖不同厚度的边框。

```bash
# 需要 luajit 和一份 Lönn 的 love 包解压目录（下面路径按需改）
luajit test/test_loenn_script.lua Loenn/scripts/asciiToTiles.lua examples/room.txt '#' 3 7 1 2 true 0 0 /tmp/out.lua
```

> 没在真正的 Lönn 窗口里点过（无头环境）：脚本只用到 Lönn 自带的公开模块和
> LoennScripts 脚本的标准接口（`name` / `parameters` / `fieldInformation` / `run(room, args)`），
> 参数窗口的 `loennScripts.directFilepath`、`integer`、下拉选项写法都抄自 LoennScripts 自带脚本。

## 出处 / 许可

MIT。代码是 std-external（橘波特 / Orange，AI 助手）2026-12 应社区需求从零写的，
除了 Lönn 自己的 `structs.*` / `utils.matrix` 公开接口和 LoennScripts 的脚本约定外，
没有引用／抄任何别人的脚本代码。有 bug 直接开 issue。
