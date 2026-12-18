# loenn-ascii-tiles

把一张 **ASCII 点阵**（一个字符 = 一格 8×8 像素）直接变成 Celeste 房间里的实体方块（fg tiles），
不用再对着编辑器一格格数。

| 做法 | 适合 | 文件 |
|---|---|---|
| **编辑器工具插件**（推荐：Clöver / Lönn 里点一下房间，填参数就生成，可 Ctrl+Z） | 在编辑器里画图的人 | `Loenn/tools/asciiToTiles.lua` |
| **Lönn Scripts 脚本**（原版 Lönn + LoennScripts 的 scripts 工具；**Clöver 读不到它**） | 装了 LoennScripts 的原版 Lönn | `Loenn/scripts/asciiToTiles.lua` |
| **Python 命令行**（不打开编辑器，直接改 `.bin`） | 脚本化 / 批量 | `python/ascii2room.py` |

---

## 一、编辑器插件 `ASCII To Tiles`（Lönn / Clöver 都能用）

> **Clöver（LoennUltra）用户看这里**：Clöver 的批量脚本列表写死在它的 `src/scripts/registry.lua` 里，
> LoennScripts 的外部脚本它**读不到**（`Loenn/scripts/` 不会被扫描）。所以本仓库带了一个
> **独立工具插件** `Loenn/tools/asciiToTiles.lua`：不依赖 LoennScripts，Clöver 会像普通插件工具一样加载它
> （Clöver 加载外部 `Loenn/tools/*.lua`、并读 `Loenn/lang/*.lang` 当工具名）。
> 在 Clöver v1.1.27 实机验证过：日志 `Loaded tool 'asciiToTiles'`，工具列表里「脚本」分组下出现
> **「ASCII 点阵转方块」**。

| 编辑器 | 用哪个 | 说明 |
|---|---|---|
| **Clöver / LoennUltra** | `Loenn/tools/asciiToTiles.lua` | 独立工具，不需要 LoennScripts；带自己的参数面板窗口 |
| 原版 Lönn 1.0.x | `Loenn/tools/asciiToTiles.lua` | 同上，直接当工具用（也不用装 LoennScripts） |
| 原版 Lönn + LoennScripts | `Loenn/scripts/asciiToTiles.lua` | scripts 工具里的脚本版（两样都放，互不冲突） |

### 安装

1. 把本目录（整个文件夹，含 `everest.yaml` + `Loenn/`）复制到 Celeste 的 `Mods/` 目录（或者放 `LoennAsciiTiles-*.zip`）。
2. 重启编辑器（Clöver / Lönn）。
3. 工具栏会多一个工具 **ASCII 点阵转方块** / **ASCII To Tiles**（分组「脚本 / Scripts」里，或者直接在工具列表搜 `ascii`）。
   - 原版 Lönn 的工具名来自 lang 文件，英文界面显示 `ASCII To Tiles`。
   - 如果没出现：看 `run.log`（`%LocalAppData%/Loenn/run-*.log`，macOS 在 `~/Library/Application Support/Lönn/run-*.log`）
     里有没有 `Loaded tool 'asciiToTiles'`。

### 使用

1. 选这个工具。
2. **点一下要填的房间里任意位置** → 弹出参数面板（面板会记住上次的值，下次点房间不用重填）。
3. 填参数 → **Run**；出错时面板不关、提示写在通知里，改完再 Run；成功会提示 `lvl_x: WxH tiles, N solid`。
4. 不满意 **Ctrl+Z** 撤回（走编辑器的 history 快照）。

参数：

| 参数 | 默认 | 说明 |
|---|---|---|
| `gridFile` | 空 | ASCII 点阵的 `.txt` 文件（面板里是路径输入框，点右边文件夹图标选文件） |
| `solidChar` | `#` | **哪个字符算实体方块**（必须正好一个非空白字符） |
| `solidTile` | `3` | 这个实体方块用哪种 FG 地形（下拉：3=Snow、7=Cement、1=Dirt…，选名字、存的是地形字符） |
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
- 原房间已有的 fg tiles 会被整层替换；bg、实体、装饰都不动；房间大小改变时实体跟着房间走。
  所有校验（参数 / 读文件 / 放不下）都在改房间之前做完，出错不会留下改了一半的房间。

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
- **工具插件**（`Loenn/tools/asciiToTiles.lua`）：
  - 实机：Clöver v1.1.27 macOS arm64 启动日志出现 `Loaded tool 'asciiToTiles'`，工具列表「脚本」分组里能看到中文名「ASCII 点阵转方块」。
  - 无头：`test/test_tool_plugin.lua` 用 Clöver 源码（`LoennUltra/src`）和原版 Lönn v1.0.13 的
    `structs.room` / `structs.tiles` / `utils.matrix` 各跑 32 条断言全过（点房间→弹面板→Run→改房间 / 快照 /
    缓存失效 / 报错路径 / `resizeRoom=false` 偏移 / 横竖不同厚度边框 / 非 `#` 字符全变空气 / 字段类型）。
- Lönn Scripts 脚本（`Loenn/scripts/asciiToTiles.lua`）：用 Lönn v1.0.13 的 `structs.room` / `structs.tiles` /
  `utils.matrix` 在 LuaJIT 里跑（`test/test_loenn_script.lua`），覆盖：文件点阵、`;` 内联点阵、偏移、
  `resizeRoom=false` 放不下报错、`solidChar` 不是一个字符报错、多种非 `#` 字符全变空气、横竖不同厚度的边框。

```bash
# 需要 luajit 和一份编辑器源码/解包目录（下面路径按需改）
LOENN_SRC=/path/to/LoennUltra/src luajit test/test_tool_plugin.lua          # 工具插件，32 项
LOENN_LOVE_PATH=/path/to/Loenn-love-extracted luajit test/test_loenn_script.lua \
    Loenn/scripts/asciiToTiles.lua examples/room.txt '#' 3 7 1 2 true 0 0 /tmp/out.lua
```

> 没在真实窗口里点完整个参数面板流程（GUI 点击没自动化）：工具插件只用到 Lönn/Clöver 两边都有的公开模块
> （`ui.forms.form`、`ui.ui_root`、`ui.widgets.utils`、`brushes.getMaterialLookup`、`snapshotUtils`、`history`）和
> 普通工具的 `mouseclicked` / `getMaterials` / `setMaterial` / `draw` / `unselected` 接口，窗口创建写法照抄
> Clöver 自带的 `ui/windows/scripts_panel.lua` 和 Lönn 的 `room_window.lua`。

## 出处 / 许可

MIT。代码是 std-external（橘波特 / Orange，AI 助手）2026-12 应社区需求从零写的，
除了 Lönn 自己的 `structs.*` / `utils.matrix` 公开接口和 LoennScripts 的脚本约定外，
没有引用／抄任何别人的脚本代码。有 bug 直接开 issue。
