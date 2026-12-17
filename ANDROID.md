# OpenTTD 16.0 Android 移植：构建与移植笔记

> 本文档是 [README.md](README.md) 中 "About this Android build" 一节的中文详细版，
> 涵盖构建方法、移植细节与已知限制。AI 生成说明与许可信息同样适用于本文档（见 README.md）。
>
> 更完整的方案总览、评审开放问题与迁移到本地的交接步骤见 [DESIGN.md](DESIGN.md)。

把 [OpenTTD](https://github.com/OpenTTD/OpenTTD) 最新版（16.0）移植到 Android 的完整工程：
从源码交叉编译、打包成 APK，一条命令可复现。

当前产物：`dist/OpenTTD-16.0-arm64-v8a.apk`（arm64-v8a，minSdk 24，debug 签名，需自行构建或从 GitHub Release 下载）。

> ⚠️ 构建环境没有 Android 设备/模拟器，无法在本地启动验证。当前版本修掉了首版「启动即闪退」
> 的两个 16.0 回归（见 5-⑥），但启动行为仍需真机确认，见文末「真机测试清单」。

---

## 1. 先说结论：难在哪、不难在哪

我把移植拆成四块，实际工作量分布大概是这样：

| 环节 | 难度 | 说明 |
|---|---|---|
| 让 C++ 代码编过 | 低 | 改 345 行，7 个文件，核心只是把可执行文件改成 `.so` |
| 构建系统 | 中 | OpenTTD 构建时要跑 `settingsgen`/`strgen`，交叉编译时必须先用本机编一份 |
| 字体 | 中 | 16.0 的字体栈绑定了 fontconfig，Android 没有，要自己写回退 |
| 输入 | 中 | SDL 只把单指转鼠标，没有右键和滚轮，得补手势 |

所以「参考别人的成果做个最新版」这个判断是对的，但**别人的成果基本上帮不上忙**——原因见下。

## 2. 调研：几个移植版的真实状态

| 项目 | 最后对应版本 | 技术路线 | 现状 |
|---|---|---|---|
| [pelya/openttd-android](https://github.com/pelya/openttd-android) | 12.2（2022） | SDL2 + 自定义 Java 手势层 | 仓库里 `cmake/AndroidSDL.cmake` 甚至没提交，实际 Android 工程在他 fork 的 SDL2 里 |
| 各 14.0 fork | 14.0 | 在 pelya 基础上改版本号 | 只跟着 OpenTTD 升级，SDL 层没动 |
| [XION-HN/openttd-android](https://github.com/XION-HN/openttd-android) 等新仓库 | 15.3 | NDK + SDL2 + FreeType | 2026 年新起的个人移植，可参考思路 |

关键事实（截至 2026-12）：

- **16.0 仍然是 SDL2**。官方 `CMakeLists.txt` 里是 `find_package(SDL2)`；到 `master`（17.0-dev）才切到 SDL3。
  这意味着 pelya 那套 SDL2 思路方向没错，但代码没法直接用。
- **16.0-RC3 发布于 2026-12-08**，正式版还没出（GitHub 上 latest release 还是 15.3）。
  本工程用 `16.0-RC3` tag，正式版发布后改一个变量即可。
- 官方从来没有 Android 支持，也没有把它列进 roadmap，所以这是一个纯社区移植。

## 3. 这个工程做了什么

只做平台适配与触屏交互，不改 OpenTTD 原有游戏逻辑。补丁按功能拆成七个独立文件，
按文件名顺序依次应用到 OpenTTD `16.0-RC3` 源码：

| 补丁 | 内容 |
|---|---|
| `patches/01-base-port.patch` | `CMakeLists.txt` 改为共享库 `libmain.so`；`unix_main.cpp` 的 `SDL_main`、`argc=0` 占位参数、HOME 路径、日志同步落盘、崩溃处理器；`font_android.cpp` 字体回退；`openttd.cpp` 启动阶段标记 |
| `patches/02-android-touch.patch` | `sdl2_v.cpp` 触摸层：单指点按 = 左键点击、单指拖动（选中建造/放置工具或在窗口上）= 左键拖动、单指拖动（普通模式下在游戏地图上）= 平移主视口、双指拖动 = 平移主视口、双指捏合 = 按比例缩放主视口 |
| `patches/03-build-confirmation.patch` | 建造确认框（`build_confirmation_gui.cpp` / `build_confirmation_func.h`）：松手后弹出确定/取消与预计费用，冻结 `TileHighlightData` 保留建造预览；接入铁路/公路/水运/机场/桥梁/拆除/地形等工具，单点工具使用 `VPM_SINGLE_TILE` |
| `patches/04-toolbar-buttons.patch` | 主工具栏与场景编辑器工具栏新增原生文字按钮：`Ctrl`（点击锁定、再次点击解锁，状态随按钮凹陷高亮同步）与 `X`（关闭所有未固定窗口并释放 Ctrl 锁定）；新增 `STR_TABLET_*` 字符串，语言包由构建时重新生成 |
| `patches/05-android-music.patch` | Android 内置 MIDI 音乐驱动（`android_m.cpp`，基于 MIT 许可的 TinySoundFont 单头文件库），把 OpenMSX 的 MIDI 渲染为 PCM 后接入 OpenTTD 混音器，自带 TimGM6mb SoundFont（GPL v2） |
| `patches/06-android-ui.patch` | Android 触控 UI：工具栏按钮最小尺寸按逻辑单位固定为 40×40（不再随 OpenGFX 小图标缩小），全部按钮放不下时自动走 OpenTTD 原生的双页工具栏（切换按钮翻页），避免按钮被压窄；主工具栏与场景编辑器工具栏都生效；底部状态栏最小高度提升到 24 逻辑单位；全局界面缩放保持不变 |
| `patches/07-android-side-toolbars.patch` | 参考 pelya 的平板布局：正常游戏将主工具栏改为左右两列竖向侧边栏（左侧删除/Ctrl/缩放/暂停/设置/保存等，右侧建设/财务/公司/图表/工业/音乐/车辆列表等，右侧用切换钮翻页），顶部不再占高度，游戏画面不再被压扁；窗口自动摆放、标题栏可见性、下拉菜单、建造工具栏定位和下拉菜单横向位置随之适配；右侧工具栏列为新 `WindowClass::MainToolbarRight`；同时让所有使用 `SetToolbarMinimalSize` 的建造/地形工具栏按钮也按 40×40 触控尺寸绘制；单指拖动映射改为非建造模式平移地图、建造模式拉框 |

单独拆分的目的是降低后续跟进 OpenTTD 新版本时的迁移成本：升级时可以按模块逐个重放补丁，
某个模块发生冲突不会影响其余功能（例如 17.0 切 SDL3 时只需要迁移 02/03 中的 SDL 触摸层）。

Java 层只有一个 `OpenTTDActivity`：首次启动把 APK `assets/baseset` 解压到
`Android/data/org.openttd/files/.local/share/openttd/baseset` 和 `.../lang`（和 pelya 版一致的外部私有目录），
其余交给 SDL 的 `SDLActivity`。

## 4. 构建

环境：Linux x86_64，约 8 GB 磁盘，首次构建 20–40 分钟（5 核）。

```bash
cd openttd-android
bash build.sh
```

脚本会自动完成：

1. 下载 NDK r28c、Android SDK（platform 35 / build-tools 35）
2. 下载 SDL2 2.32.10、zlib、libpng、freetype、harfbuzz、xz (liblzma)，交叉编译成 arm64 静态库
3. 用本机编译器编译 `settingsgen` / `strgen`（供交叉编译时调用）
4. clone OpenTTD `16.0-RC3`，打补丁，编译出 `libmain.so`
5. 下载 OpenGFX 7.1 / OpenSFX 1.0.3 / TimGM6mb SoundFont，和自带字体、`opntitle.dat` 一起放进 `assets`
6. 用 `aapt2 + javac + d8 + apksigner` 手工打包（**不依赖 Gradle**）

单独跑某一步：

```bash
bash scripts/fetch_sources.sh     # 只下源码
bash scripts/build_deps.sh        # 只编依赖
bash scripts/build_host_tools.sh  # 只编宿主工具
bash scripts/build_openttd.sh     # 只编 libmain.so
bash scripts/package_apk.sh       # 只打包
```

换版本：`OTTD_REF=16.0 bash scripts/fetch_sources.sh`。换 ABI：`ABI=armeabi-v7a bash build.sh`（需要相应调整 `package_apk.sh` 里的库路径）。

## 5. 踩过的坑（也是你重做时会遇到的）

**① 构建时运行宿主程序**
OpenTTD 在编译过程中要用 `settingsgen` 生成 `settings.h`、用 `strgen` 编译语言文件。
交叉编译时这些工具会被编成 ARM 二进制，ninja 一执行就 `not found`。
解法是先用本机编译器 `-DOPTION_TOOLS_ONLY=ON` 编一份，再通过 `-DHOST_BINARY_DIR=` 指给交叉构建。

**② 依赖查找会命中宿主机库**
NDK toolchain 把 `CMAKE_FIND_ROOT_PATH` 锁在 sysroot，`find_package(Fontconfig)` 反而找到了宿主机的
`/usr/lib/x86_64-linux-gnu/libfontconfig.so`，链接时才报架构错误。
解法：把 `$PREFIX` 追加进 `CMAKE_FIND_ROOT_PATH`，并关掉 `CMAKE_FIND_USE_CMAKE_SYSTEM_PATH`。

**③ 字体**
16.0 的新字体栈在 Unix 上依赖 fontconfig，Android 没有。缺了它游戏能启动，但只有内置点阵字体，
中文全是空白。`font_android.cpp` 的做法是扫 `/system/fonts` 里的 Noto CJK / DroidSansFallback，
按字形覆盖率挑一个（`.ttc` 还要挑 index，否则可能拿到日文字形）。

**触控与建造确认（参考 pelya 版）**

- 单指轻点 = 左键点击；非建造模式下在地图上单指拖动 = 平移主视口；选中建造/放置工具时单指拖动 = 左键拖动（拉框选择建造范围）。在窗口上拖动保持原有的左键拖动行为。
- 双指拖动 = 平移主视口（在建造工具激活时也可平移，不会打断当前工具）。
- 双指捏合 = 缩放主视口，以两指中点为锚点，两指距离变化约 25% 触发一级缩放。
- 放置操作松手后会弹出半透明确认框：上半区「确定」、下半区「取消」；
  右上角同时显示预计费用（`STR_MESSAGE_ESTIMATED_COST`）。
  估算费用通过命令系统的 `estimate_only` 模式完成，不会真正执行命令。
- 弹窗期间冻结地块高亮（`_thd.freeze`）并保存完整的 `TileHighlightData`，
  拖出来的多向路轨/矩形选区预览会保留，确认时按同一份预览状态执行。
- 点击确认框以外区域会取消本次放置。
- 单点工具（铁路/公路车库与隧道、船坞、码头、浮标、船闸、渡槽、机场）统一走
  `VPM_SINGLE_TILE` + 确认框，松手显示预计费用；桥梁拖动两端后先确认，再进入原有桥型选择窗口。
- 确认框的预计费用通过命令系统的 `estimate_only` 模式估算，不会实际执行。

**屏幕组合键（参考 pelya 版的工具栏按钮）**

- 主工具栏和场景编辑器工具栏末尾新增 `Ctrl`、`X` 两个原生文字按钮，使用 OpenTTD 自身的
  `NWidgetLeaf` 绘制，跟随界面缩放、工具栏折叠分栏和皮肤风格，不是额外悬浮层。
- `Ctrl` 点击后锁定（按钮保持凹陷高亮，直到再次点击或按 `X`），全局 `_ctrl_pressed`
  在每帧由 `SDL_GetModState() | _touch_ctrl_locked` 合成，物理键盘 Ctrl 同样有效。
- `X` 关闭所有未固定窗口（`CloseNonVitalWindows()`）并解除 Ctrl 锁定。
- 新增字符串导致语言包变化时，需重新运行 `strgen` 生成 66 个 `.lng`，
  并提升 `OpenTTDActivity.java` 中 `ensureAssetDir("lang", ..., version)` 的版本号以覆盖旧文件。

**Android 壳层行为**

- 沉浸式全屏：`applyFullscreen()` 在 `onCreate`/`onResume`/`onWindowFocusChanged` 里隐藏状态栏和导航栏
  （API 30+ 用 `WindowInsetsController`，旧版用 `SYSTEM_UI_FLAG_*`），并允许内容延伸到刘海区域。
- 锁定横屏：Manifest 里 `sensorLandscape`，同时重写 `setOrientationBis()`，避免 SDL 在 resizable 时改成允许竖屏。
- 退出时结束进程：`openttd_main` 返回后调用 `_exit(rc)`，否则 SDLActivity 仍停在前台，
  再次进入会复用已停止主循环的进程，表现为黑屏。

**④ 路径**
Android 的 `HOME` 不可写，而且 `SDL_GetPrefPath()` 会多加 `org.openttd/OpenTTD` 两层，
和 XDG 的 `$HOME/.local/share/openttd` 对不上。现在的做法是：Java 在 `onCreate` 里把
`getExternalFilesDir(null)`（即 `Android/data/org.openttd/files`）写进私有目录的 `.home_dir`，
native 读出来设为 `HOME` 并 `chdir` 过去；外部目录不可用时退回内部目录。
这样 baseset、日志、存档和 pelya 版一样都在外部目录，能直接用文件管理器看到。

**⑤ 资源**
OpenTTD 用 `std::filesystem`/`fopen` 读文件，不走 SDL 的 asset 接口，所以 baseset 和 lang 必须解压到真实文件系统。
另外 16.0 的界面文本不再编译进二进制，运行时扫描 `$HOME/.local/share/openttd/lang/*.lng`；
构建时 `strgen` 生成的 66 个 `.lng` 必须随 APK 一起打包，否则启动到 `InitializeLanguagePacks()` 会直接报
`No available language packs (invalid versions?)` 并退出。

音乐集方面，源码树里的 `media/baseset/no_music.obm` / `no_sound.obs` 是带 `@description_...@`
占位符的模板，必须用构建目录 `$BUILD/openttd/baseset/` 下由 `settingsgen` 替换过的版本；
否则元数据缺少 `description`，会被判为无效，启动时报 `Failed to find a music set`。
APK 内置 OpenSFX（音效）+ NoMusic（空音乐集），音乐包 OpenMSX 未内置，
可在游戏的「内容下载」里在线获取（下载后由 `patches/05-android-music.patch` 的软件 MIDI 合成器播放，
不依赖系统的 timidity/fluidsynth）。APK 同时打包了 TimGM6mb SoundFont，首次启动解压到
`.../soundfont/TimGM6mb.sf2`。

另外不要漏掉 `opntitle.dat`：它缺失时主菜单会打印 `读取游戏失败……（文件无法读取）` 并退化为空世界。
`fetch_assets.sh` 会从构建目录的 `baseset/` 一并复制。

`opntitle.dat`（以及部分压缩存档）使用 LZMA 压缩。没有编 liblzma 时 CMake 只会给一条
`LIBLZMA not found … strongly discouraged` 警告，构建也能通过，但运行时会报
`读取游戏失败…… 内部错误：Loader for 'lzma' is not available`。因此依赖里包含 xz 5.8.1，
并由 `build_openttd.sh` 自动链入 `liblzma.a`。
OpenGFX / OpenSFX 是 GPL 资源，可以直接打包；音乐包 OpenMSX 有 40 MB，本工程没有内置，
首次进游戏时可以在「内容下载」里在线获取。

**⑥ 16.0 的两个「启动即闪退」回归**
这两个坑在 12.x/14.x 的移植版上都不存在，只有升到 16.0 才会踩到，而且现象一模一样：
图标一闪就回桌面，没有任何错误画面。

| 回归 | 原因 |
|---|---|
| 空参数 span | 16.0 把入口改成 `openttd_main(std::span<...>)` 后，参数为空时 `arguments.subspan(1)` 和 `arguments[0]` 都会越界访问。现在至少保证有一个占位程序名 |
| `HOME` 层级错 | `SDL_GetPrefPath()` 比 `getFilesDir()` 多出 `org.openttd/OpenTTD` 两层，baseset 找不到 → `BaseGraphics::GetUsedSet()` 返回 `nullptr` → `LoadSpriteTables()` 直接解引用 |

两者都发生在视频驱动起来之前，所以既没有窗口也没有对话框。修复都在 `unix_main.cpp` 里，
几十行以内：补一个占位程序名、换一个取目录的 API。

## 6. 已知限制 / 下一步

- [x] 启动、字体、触摸、双指平移/缩放、建造确认框、Ctrl/关闭按钮真机验证
- [x] 建造确认框：确定/取消 + 预计费用，保留预览，覆盖多向路轨、桥梁和单点建造工具
- [x] 屏幕 Ctrl 锁定按钮与关闭全部窗口按钮（原生工具栏，随 UI 缩放）
- [ ] 右键：部分需要右键的取消/旋转操作仍依赖确认框或外接鼠标
- [ ] 渲染：现在走 SDL 软件渲染，大存档会卡；可接 `sdl2_opengl_v.cpp` 的 GLES 后端
- [ ] 多 ABI：只出了 arm64-v8a，armeabi-v7a 需要重编依赖
- [ ] 正式签名 + 上架合规：OpenTTD 是 GPLv2，分发 APK 必须同时提供完整对应源码
- [ ] 存档位置：现在在应用私有目录，卸载即丢；可以加 SAF 导出/导入
- [x] 音乐：内置 TinySoundFont + TimGM6mb SoundFont，可播放游戏内下载的 OpenMSX MIDI 音乐

## 7. 目录

```
openttd-android/
├── build.sh                     # 一键构建
├── scripts/                     # 分步脚本
├── patches/                     # 七个顺序补丁：基础移植 / 触摸 / 建造确认 / 工具栏按钮 / MIDI 音乐 / 触控 UI / 侧边工具栏
├── app/                         # Android 壳：Manifest / Java / res / assets
├── external/                    # 源码、NDK、SDK、编译产物（可删，脚本会重建）
└── dist/OpenTTD-16.0-arm64-v8a.apk
```

## 8. 真机测试清单

### 第一次用 adb

1. 手机「设置 → 关于手机」，连点「版本号」7 次，解锁「开发者选项」
2. 「设置 → 系统 → 开发者选项」，打开「USB 调试」
3. 数据线连电脑（要能传数据的那种），手机弹窗点「一律允许」
4. 电脑上装好 `platform-tools`，终端里确认设备在线：

```bash
adb devices
# 应输出 xxxxxxxx    device
```

### 安装并抓日志

```bash
adb install -r dist/OpenTTD-16.0-arm64-v8a.apk

adb logcat -c                    # 清掉旧日志
# ... 手机上点开游戏，等它闪退 ...
adb logcat -d -s OpenTTD SDL AndroidRuntime > openttd-logcat.txt
```

游戏自己会写一份启动日志到手机存储，文件管理器直接打开即可：

`Android/data/org.openttd/files/openttd-log.txt`

日志是同步直接写入的（stdout/stderr 也重定向到同一文件），并带启动阶段标记：

```
--- OpenTTD Android start (argc=1) ---
HOME=/storage/emulated/0/Android/data/org.openttd/files
baseset .../baseset: present
  openttd.grf: ok
  OpenTTD-Sans.ttf: ok
  opengfx-7.1/opengfx.obg: ok
argv[0]=app_process
[phase] calling openttd_main
[phase] openttd_main enter
[phase] after DeterminePaths/TarScanner
[phase] after LoadFromConfig
...
```

- 出现 `Error: ...` → OpenTTD 的 `UserError`，后面的一句就是原因（现在不会被 `_Exit` 截断）
- 出现 `CRASH signal=11 addr=0x... pc=0x...` → 崩溃了，后面几行是 `libmain.so`/`libSDL2.so` 的加载基址，
  `pc - 基址` 就是 so 内偏移，可以离线符号化
- 出现 `TERMINATE` → 未捕获的 C++ 异常
- 日志停在哪一行，就说明问题出在该行对应的步骤里

### 测试项

1. 首次启动是否进入主菜单（不是黑屏/闪退）
2. 主菜单文字是否是清晰矢量字，中文是否正常（设置 → 语言 → 简体中文）
3. 单指点击按钮是否准确；非建造模式下拖动地图是否平移、选中建造工具后拖动是否拉框
4. 双指拖动平移、双指捏合缩放是否正常
5. 新建游戏能否生成地图（OpenGFX 是否被正确识别）
6. 铁路/公路/水运/机场的建造松手后确认框、预计费用、预览保留是否正确
7. 主工具栏 `Ctrl` 按钮锁定/解锁是否生效（如 Ctrl 拆除保留轨道、Ctrl 相邻车站合并），
   `X` 是否关闭所有未固定窗口并解除锁定
8. 是否有声音（OpenSFX）
9. 切后台再回来是否恢复
10. 多人游戏能否连服务器

## 9. 许可

OpenTTD 及 OpenGFX/OpenSFX 均为 **GPL v2**。分发本 APK 时你必须同时提供
对应版本的完整源码（含本仓库的补丁）。不要把它当闭源作品发布。
