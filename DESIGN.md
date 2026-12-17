# OpenTTD 16.0 Android 移植：完整技术方案与交接文档

> 更新日期：2026-12-17
> 对应代码：`main` 分支 `184a70f`；上游 `OpenTTD` tag `16.0-RC3`
> 仓库：<https://github.com/Zephyr-Fall/OpenTTD-Android>
> 最新产物：`dist/OpenTTD-16.0-arm64-v8a.apk`（52,205,213 字节，debug 签名）

本文档独立描述整个移植方案，供两类用途：

1. **迁移到本机继续开发**：说明要带走什么、怎么在新机器上重建、怎么改代码和补丁（见第 11 节）。
2. **方案复审**：交给其他 AI 或评审者，重新评估技术路线、风险与演进方向（重点见第 9、10 节）。

> **AI 说明**：本仓库的 Android 适配代码、补丁、构建脚本与文档主要由 AI 编程助手生成和维护；功能真机验证由项目维护者在 Android 设备上完成。AI 生成内容可能存在错误或遗漏，使用、分发或二次开发前请自行审阅代码并确认 GPL v2 合规（详见 `README.md` 顶部声明）。

---

## 1. 目标、范围与当前结论

**目标**：把 OpenTTD 16.0 移植到 Android，交互参考 [pelya/openttd-android](https://github.com/pelya/openttd-android)，保持构建可复现、补丁可与上游同步、许可合规、适合长期维护。

**已实现并真机验证正常的功能**：

- 启动进入主菜单与新建游戏，含简体中文在内的字体显示正常（系统字体回退）
- 全屏沉浸式、锁定横屏、退出时结束进程
- 触控：点击、单指拖动（普通模式平移 / 建造模式拉框）、双指平移、双指捏合缩放
- 建造确认框：确认/取消、预计费用、松手后保留冻结的建造预览；覆盖多向工具、桥梁和单点建造工具
- 原生工具栏按钮 `Ctrl`（点击锁定/再点解锁）与 `X`（关闭未固定窗口并解锁）
- 游戏内下载的 OpenMSX MIDI 音乐可播放（内置软件合成器 + SoundFont）
- 主菜单标题地图 `opntitle.dat` 正常加载（含 LZMA）
- 参考 pelya 的左右竖向侧边工具栏，触控友好的方形按钮、加高的状态栏、放大的建造工具栏
- 启动日志与崩溃转储可写盘，便于 adb 排查

**明确不做 / 未做**：不改游戏玩法逻辑；不实现完整平板化 UI（去掉标题栏、拖动窗口内容区等）；不提供 Shift 按钮；不内置 OpenMSX 音乐包（约 40 MB，游戏内下载）；仅 arm64-v8a；当前为 debug 签名且 `android:debuggable="true"`。

---

## 2. 总体架构

```
APK (org.openttd)
├── assets/
│   ├── baseset/      OpenGFX 7.1、OpenSFX 1.0.3、OpenTTD 自带字体与 grf、opntitle.dat、no_music.obm/no_sound.obs
│   ├── lang/         strgen 生成的 66 个 .lng（16.0 界面文本运行时加载）
│   └── soundfont/    TimGM6mb.sf2（5.7 MB）
├── classes.dex       OpenTTDActivity + SDL2 官方 Java 壳 (org/libsdl/app)
└── lib/arm64-v8a/    libmain.so (OpenTTD 16.0 + 7 个补丁)、libSDL2.so、libc++_shared.so

运行流程：
OpenTTDActivity (Java, 继承 SDLActivity)
  → 选择 HOME 目录、写 .home_dir、按版本解压 assets、全屏、锁横屏
  → SDLActivity 创建 Surface/音频/输入线程并加载 libmain.so
  → OpenTTD 以共享库入口 SDL_main 启动，使用 SDL2 软件渲染与 Android 输入/音频
```

关键事实：

- OpenTTD 16.0 仍是 **SDL2**（`master`/17.0-dev 才切 SDL3）。本工程以 `libmain.so` 共享库方式运行，Java 层只做壳；窗口、输入、音频由 SDL2 的 `SDLActivity` 提供。
- **不依赖 Gradle**：`aapt2` 编译资源 → `javac` 编译 Java → `d8` 生成 dex → `zip` 组装 → `zipalign` → `apksigner` 签名。
- 所有 OpenTTD 改动以 **顺序补丁** 保存在 `patches/`，源码树本身是官方 `16.0-RC3` 浅克隆再打补丁。
- OpenTTD 用普通文件 API 读资源，因此 assets 必须在首次启动（或资源版本变化）时解压到真实文件系统：
  - `HOME` = `Android/data/org.openttd/files`（由 Java 写入内部目录 `.home_dir`，native 读取后 `chdir`）
  - 数据目录 = `$HOME/.local/share/openttd/{baseset,lang,soundfont}`，存档也在这里
- 调试日志同步写入 `$HOME/openttd-log.txt`，带 `[phase]` 阶段标记与 `[music]` 标记。

---

## 3. 关键设计决定

| 决定 | 选择 | 理由 / 代价 |
|---|---|---|
| 上游版本 | `16.0-RC3`（最新为 16.0 系列，仍 SDL2） | pelya 的 1.9 思路可借鉴但代码不能直接用；17.0-dev 切 SDL3，升级时需迁移 SDL 相关补丁 |
| 打包方式 | 无 Gradle 手工打包 | 无额外插件依赖、几秒出包；代价是无 AAR/依赖管理、无 CI 流水线、需自己维护 Manifest 与版本号 |
| 修改组织 | `patches/` 7 个顺序补丁 | 升级上游时可按模块重放、出问题能定位到单个功能；代价是多个补丁改同一文件（`toolbar_gui.cpp`、`sdl2_v.cpp`）时生成/重放有先后依赖 |
| 触摸实现 | 全部在 `src/video/sdl2_v.cpp` 的 C++ 层（SDL 事件之后、OpenTTD 之前） | 直接复用 OpenTTD 鼠标事件、视口滚动/缩放与 UI 命中测试，无需改 Java 手势或注入触摸层；代价是无惯性、无长按/多级手势 |
| 建造确认 | 游戏内原生窗口 `BuildConfirmationWindow` + 命令 `estimate_only` | 预览、费用估算和确认逻辑与游戏一致；代价是替代了桌面版“松手即建/右键取消”习惯，部分右键语义仍受限 |
| Ctrl / X | 原生 `NWidgetLeaf` 文字按钮（`WID_TN_CTRL/DELETE`、`WID_TE_*`） | 跟着 UI 缩放/皮肤/布局走，无悬浮层；代价是需同步工具栏 widget 表与定时器状态 |
| 音乐 | 内置 TinySoundFont（MIT）+ TimGM6mb（GPLv2）驱动 `android_m.cpp` | 不依赖外部 timidity/fluidsynth；代价是 APK 增大约 6 MB、MIDI 音色质量取决于 6 MB 音色库 |
| 界面缩放 | 不改全局 `gui_scale`，只加触控最小尺寸（40×40 逻辑单位、状态栏 24） | 300% 会让 640×480 布局溢出屏幕；触控下限保证 OpenGFX 小图标也能点中；代价是仍需逐个部件适配 |
| 侧边工具栏 | 左/右两列竖向工具栏（`NWidgetVerticalToolbarContainer` + 新 `WindowClass::MainToolbarRight`） | 不再占用顶部高度，游戏画面接近全屏、视觉更平衡（pelya 风格）；代价是窗口避让/下拉/定位都要适配，场景编辑器仍是顶部横栏 |
| 单指拖动 | 普通模式在游戏地图上平移视口，选中建造/放置工具时拉框 | 游玩时拖动视角远比建造常用；代价是基于状态启发的映射，未来若加长按右键/选择手势需重新设计 |

---

## 4. 工程结构与文件职责

```
openttd-android/
├── build.sh                     # 一键构建：fetch → deps → host tools → openttd → assets → apk
├── scripts/
│   ├── env.sh                   # 公共变量：ROOT/EXT/ABI(arm64-v8a)/API(24)/PREFIX/BUILD/NDK/CMAKE_ARGS
│   ├── fetch_sources.sh         # 下载 NDK r28c、cmdline-tools、platform 35/build-tools 35、依赖源码、OpenTTD
│   ├── build_deps.sh            # 交叉编译 zlib/libpng/freetype/harfbuzz/xz(liblzma) 静态库 + SDL2 共享库
│   ├── build_host_tools.sh      # 本机编译 settingsgen/strgen（交叉构建时必须先有宿主可执行文件）
│   ├── build_openttd.sh         # 顺序打补丁（幂等）→ cmake 配置 → ninja 编译 libmain.so
│   ├── fetch_assets.sh          # OpenGFX 7.1/OpenSFX 1.0.3、自带字体/grf、生成版 obm/obs/opntitle、TimGM6mb、lang
│   └── package_apk.sh           # aapt2 + javac + d8 + zip + zipalign + apksigner，生成 dist/*.apk
├── patches/                     # 7 个顺序补丁（见第 5 节）
├── app/
│   ├── AndroidManifest.xml      # 包名 org.openttd，versionCode 1600，minSdk 24 / target 35，sensorLandscape，debuggable
│   ├── res/                     # 图标、字符串、主题（无 layout，界面全部由 SDL 绘制）
│   ├── java/org/openttd/OpenTTDActivity.java   # 唯一的项目 Java 类
│   ├── java/org/libsdl/app/     # SDL2 2.32.10 官方 Java 壳（与 SDL 源码 android-project 一致）
│   └── assets/                  # 生成物，不进 git：baseset(~20M)、lang(~13M)、soundfont(5.7M)
├── external/                    # 不进 git，~2.1G，可重建：src(源码)、sdk(NDK/SDK)、prefix(依赖安装)、build(构建)
├── build/                       # 不进 git：apk 中间产物、debug.keystore
├── dist/                        # 不进 git：APK 与 .idsig
├── README.md                    # 英文，上游官方 README + 顶部 "About this Android build"（含 AI 提示）
├── ANDROID.md                   # 中文构建/移植笔记与踩坑记录
├── THIRD_PARTY.md               # 第三方组件与许可
├── COPYING.md / LICENSE         # GPL v2
└── DESIGN.md                    # 本文档
```

`.gitignore` 忽略：`external/`、`build/`、`app/assets/baseset/`、`app/assets/soundfont/`、`app/assets/lang/`、`*.keystore`、`dist/`。也就是说 **git 仓库只 1.3 MB，仅保存源码、补丁、脚本、Java/资源模板与文档**。

`package_apk.sh` 输出 `dist/OpenTTD-16.0-arm64-v8a.apk`，签名使用 `build/debug.keystore`（首次打包自动生成，密码 `android`）。**这个 keystore 不进 git**：换机器若重新生成，签名会变，已安装的旧 APK 无法覆盖安装（`INSTALL_FAILED_UPDATE_INCOMPATIBLE`），需带原 keystore 或卸载重装（会丢存档）。

---

## 5. 补丁体系与关键实现

补丁按编号顺序应用到 OpenTTD `16.0-RC3`。行数为补丁文件行数（含上下文）。

| 补丁 | 行数 | 涉及文件 | 作用 |
|---|---:|---|---|
| `01-base-port.patch` | 621 | `CMakeLists.txt`、`src/os/unix/{unix_main.cpp,font_android.cpp,font_unix.h,CMakeLists.txt}`、`src/fontcache/freetypefontcache.cpp`、`src/openttd.cpp` | 共享库入口、HOME/日志/崩溃处理器、字体回退、启动阶段打点 |
| `02-android-touch.patch` | 267 | `src/video/sdl2_v.cpp` | 触摸手势状态机、双指平移/捏合缩放 |
| `03-build-confirmation.patch` | 1032 | 新增 `build_confirmation_gui.cpp` / `build_confirmation_func.h`；`viewport.cpp`、`viewport_type.h`、`command.cpp`、`misc_gui.cpp`、`rail_gui.cpp`、`road_gui.cpp`、`dock_gui.cpp`、`airport_gui.cpp`、`bridge_gui.cpp`、`tilehighlight_func.h`、`window_type.h`、`src/CMakeLists.txt`、`sdl2_v.cpp` | 建造确认框、预计费用、冻结预览、单点工具接入 |
| `04-toolbar-buttons.patch` | 451 | `gfx.cpp`、`gfx_func.h`、`sdl2_v.cpp`、`toolbar_gui.cpp`、`widgets/toolbar_widget.h`、`lang/english.txt` | `Ctrl`/`X` 原生工具栏按钮与锁定状态 |
| `05-android-music.patch` | 2505 | `src/music/android_m.{cpp,h}`、`src/music/CMakeLists.txt`、`src/3rdparty/tinysoundfont/{tsf.h,LICENSE}` | 内置软件 MIDI 合成器驱动（含完整 TSF 头文件） |
| `06-android-ui.patch` | 105 | `statusbar_gui.cpp`、`toolbar_gui.cpp` | 工具栏按钮 40×40 触控下限、双页回退、状态栏加高到 24 |
| `07-android-side-toolbars.patch` | 763 | `toolbar_gui.cpp`、`window.cpp`、`window_type.h`、`widget.cpp`、`dropdown.cpp`、`sdl2_v.cpp` | 左右竖向侧边工具栏、窗口避让/定位、下拉限制、建造工具栏放大、单指拖动映射 |

### 01 基础移植

- `CMakeLists.txt`：`add_library(openttd SHARED)`，产物改名 `libmain.so`（`-DBINARY_NAME=main`）。
- `unix_main.cpp`：
  - `main` 改为供 SDL 使用的入口；16.0 的 `openttd_main(span)` 在空参数时 `subspan(1)`/`[0]` 越界，因此至少塞一个占位 `"openttd"`。
  - HOME：读取 `getFilesDir()/.home_dir`（Java 写入的实际外部目录），否则回退 `SDL_AndroidGetInternalStoragePath()`；设置 `HOME` 并 `chdir`，使 XDG 数据目录 `$HOME/.local/share/openttd` 正确。
  - 日志：`SetupLogging` 用 `dup2` 把 stdout/stderr 重定向到 `openttd-log.txt`，并提供同步 `write()` 的 `ALogRaw`/`ALog`/`AndroidLogPhase`，避免 `UserError` 调用 `_Exit(1)` 时异步缓冲丢失。
  - 启动自检输出 `baseset` 文件存在性；崩溃处理器捕获常见信号（含 `SIGTRAP`、`sigaltstack`、`ucontext`），打印 `CRASH signal=... pc=...` 与 so 基址后 `_exit(rc)`。
  - 退出时 `_exit(rc)`，避免 SDLActivity 残留进程导致再次进入黑屏。
- `font_android.cpp`：扫描 `/system/fonts`，按候选字体字形覆盖率选字体，支持 `.ttc` face index，解决 16.0 新字体栈依赖 fontconfig 而 Android 没有的问题；`freetypefontcache.cpp` 与 `font_unix.h` 的条件编译扩展到 `__ANDROID__`。
- `openttd.cpp`：加入 `ANDROID_PHASE` 启动阶段日志。

### 02 安卓触摸

`sdl2_v.cpp` 中定义 `AndroidTouchState` / `AndroidTouchMode{None,Pending,Pressed,Pan,Suppressed}`：

- 单指按下进入 `Pending`；移动超过约 10px 后（由 07 修改）决定行为：若 `_thd.place_mode == HT_NONE` 且起点在 `WindowClass::MainWindow` 上 → `Pan`（平移）；否则模拟左键按下+移动（`Pressed`，用于建造拉框/窗口内拖动）。轻点仍按左键点击。
- 双指：中心移动 → `mw->OnScroll(delta)` 平移主视口；两指距离变化约 25% 触发一级缩放，`AndroidZoomMainViewport` 以两指中点为锚点调用 `ZoomInOrOutToCursorWindow`。
- 滚动/缩放前若确认框显示则先关闭；`Suppressed` 用于双指落下后抑制单指遗留事件。
- 第一版单指拖动直接发左键拖动，07 起改为“普通模式平移 / 建造模式拉框”。

### 03 建造确认框

- 新增 `build_confirmation_gui.cpp` / `build_confirmation_func.h`：
  - `ShowBuildConfirmationWindow()` / `HideBuildConfirmationWindow()` / `ConfirmBuildConfirmationWindow()`；
  - 界面为半透明大按钮（确定/取消），右上角用 `STR_MESSAGE_ESTIMATED_COST` 显示估算费用；
  - 弹出前保存完整 `TileHighlightData` 快照并设 `_thd.freeze = true`，保证多向路轨/矩形选区/桥梁预览保留；确认时按同一状态执行；点击框外取消。
- `command.cpp`：估算分支以 `estimate_only` 执行命令（不真正执行，屏蔽暂停/失败提示）；`misc_gui.cpp` 让 `ShowEstimatedCostOrIncome` 在估算期间走确认框文本。
- 新放置模式 `VPM_SINGLE_TILE` / 新选择过程 `DDSP_SINGLE_TILE`、`DDSP_BUILD_STATION`（`viewport_type.h`、`viewport.cpp`、`tilehighlight_func.h`），覆盖铁路/公路车库与隧道、船坞、码头、浮标、船闸、渡槽、机场等单点工具；松手先弹确认框。
- 接入 `rail_gui.cpp`、`road_gui.cpp`、`dock_gui.cpp`、`airport_gui.cpp`、`bridge_gui.cpp`：多向工具在 `VpHandlePlaceSizingDrag` 松手后弹框；桥梁两端选完后先确认再进原桥型选择窗，选桥期间保持冻结，且确认框不显示费用（价格在桥型列表里）；隧道/渡槽命令使用 `start_tile`。
- 估算期间不调用 `VpStartPreSizing()`，避免提前锁定/消耗状态。

### 04 工具栏按钮（Ctrl / X）

- `widgets/toolbar_widget.h`：主工具栏新增 `WID_TN_CTRL`、`WID_TN_DELETE`；场景编辑器新增 `WID_TE_CTRL`、`WID_TE_DELETE`；`toolbar_gui.cpp` 的 `arrange` 表相应后移两位。
- `gfx.cpp` / `gfx_func.h`：`bool _touch_ctrl_locked`；`toolbar_gui.cpp` 的 `ToolbarCtrlClick` 切换锁定，`ToolbarDeleteClick` 调 `CloseNonVitalWindows()` 并清锁定；工具栏定时器同步按钮 `lowered` 与 `_ctrl_pressed`；`AllocateToolbar()` 重置锁定。
- `sdl2_v.cpp`：每帧 `_ctrl_pressed = !!(SDL_GetModState() & KMOD_CTRL) || _touch_ctrl_locked`，右键模拟判断同样合并该状态。
- `english.txt` 新增 `STR_TABLET_CLOSE(_TOOLTIP)`、`STR_TABLET_CTRL(_TOOLTIP)`；语言包由构建时 `strgen` 重生成，需同步提高 Java 中的 lang 资源版本。

### 05 Android 音乐驱动

- `src/music/android_m.cpp` / `.h`：
  - 使用 TinySoundFont（`tsf.h`，MIT）加载 `<userdir>/soundfont/TimGM6mb.sf2`（`FioFindFullPath(Subdirectory::Base, "soundfont/TimGM6mb.sf2")`，也可由驱动参数 `soundfont` 指定）；
  - 启动时注册 `static FMusicDriver_Android iFMusicDriver_Android;`（**漏掉这行会导致工厂未注册，回退到 `extmidi`**）；驱动优先级 6，高于 `extmidi`；
  - 通过 `MxSetMusicSource(RenderMusicStream)` 把渲染的 16 位立体声 PCM 提供混音器，采样率由 `MxSetMusicSource` 返回值决定，音量/暂停/切歌沿用 OpenTTD 原有逻辑；
  - 解析标准 MIDI（多轨、running status、Meta/SysEx 跳过、Program/PitchWheel/CC/Note On-Off，通道 10 按鼓组选 preset）；
  - 日志输出 `[music] android synthesizer ready`、`[music] playing song`、`[music] soundfont not found` 等。
- 资源侧：`fetch_assets.sh` 下载 Debian `timgm6mb-soundfont_1.3-5_all.deb`（带 SHA256 校验）提取 `TimGM6mb.sf2`；APK 不内置 OpenMSX，用户在游戏内“内容下载”获取后由本驱动播放。
- 依赖侧：xz 5.8.1 编入 `liblzma.a`（`build_deps.sh`），`build_openttd.sh` 配置 OpenTTD 时自动链接；否则 `opntitle.dat` 与 LZMA 存档报 `Loader for 'lzma' is not available`。

### 06 触控 UI

- `toolbar_gui.cpp`：`NWidgetToolbarContainer::SetupSmallestSize` 中，对按钮控件用 `ScaleGUITrad(ANDROID_TOUCH_TOOLBAR_SIZE=40)` 提升 `smallest_x/smallest_y`，使按钮最小为 40×40 逻辑单位（250% 时约 100×100px），不随 OpenGFX 小图标缩小；全部按钮放不下时沿用 OpenTTD 原生双页工具栏（切换按钮翻页）。
- `statusbar_gui.cpp`：状态栏最小高度从 12 提到 24 逻辑单位（`STATUSBAR_MIN_HEIGHT`）。
- **全局 `gui_scale` 不变**，窗口/对话框/字体仍按自动缩放（该机 2800×1272 约 250%），避免 300% 时 640×480 最小布局溢出屏幕。

### 07 侧边工具栏（pelya 风格）

- `toolbar_gui.cpp`：
  - `NWidgetToolbarContainer` 支持 `NWID_VERTICAL`（`NWidgetToolbarContainer(WidgetType = NWID_HORIZONTAL)`），`SetupSmallestSize`/`AssignSizePosition` 按方向分支；竖向时每行高度等于按钮高度，`rows = clamp((_screen.height - ScaleGUITrad(24)) / row_height, 1, 12)`，`smallest_y = rows * row_height`，并令 `_toolbar_width = _screen.width` 保持状态栏全宽。
  - `NWidgetVerticalToolbarContainer` 定义两列按钮排布（`GetButtonArrangement`）：
    - 左列：`DELETE, CTRL, ZOOM_IN, ZOOM_OUT, PAUSE, FAST_FORWARD, SETTINGS, SAVE, SMALL_MAP, TOWNS, SUBSIDIES, STATIONS`
    - 右列上页（`ToolbarMode::Upper`）：`SWITCH_BAR, RAILS, ROADS, TRAMS, WATER, AIR, LANDSCAPE, FINANCES, COMPANIES, GRAPHS, INDUSTRIES, MUSIC_SOUND`
    - 右列下页（`ToolbarMode::Lower`）：`SWITCH_BAR, TRAINS, ROADVEHS, SHIPS, AIRCRAFT, MESSAGES, HELP, MUSIC_SOUND, STORY, GOAL, LEAGUE`
  - `MakeVerticalToolbar(side)` 为每条侧栏创建全部按钮（含 `Ctrl`/`X`），由容器决定当前可见集合；新增 `_toolb_vertical_left_desc`（`WindowClass::MainToolbar`）与 `_toolb_vertical_right_desc`（新 `WindowClass::MainToolbarRight`）；`AllocateToolbar()` 在非场景编辑器模式下创建两个窗口，场景编辑器仍用 `_toolb_scen_desc`。
  - `MainToolbarWindow::FindWindowPlacementAndResize` 竖向模式固定在屏幕左右边缘（右栏 `left = _screen.width - width`），高度由容器计算。
- `window_type.h`：新增 `WindowClass::MainToolbarRight`。
- `window.cpp`：
  - 辅助函数 `IsVerticalToolbarLayout()`（通过主工具栏 `height > width` 判断）、`GetVerticalToolbarLeftMargin()`、`GetVerticalToolbarRightMargin()`、`IsWindowConstrainedBySideToolbars()`（`MainWindow/Statusbar/NetworkChat/MainToolbar/MainToolbarRight/Highscore/Endscreen/Bootstrap` 不受左右边距约束）；
  - `IsVitalWindow`、z-priority、`HideVitalWindows`、`ReInitAllWindows`、`RelocateAllWindows`、`HandleKeypress` 跳过、`PositionMainToolbar`、`GetMainViewTop()`（竖向时返回 0）、`EnsureVisibleCaption`、自动摆放 `IsGoodAutoPlace*` / `GetAutoPlacePosition` 与 `GetToolbarAlignedWindowPosition`（建造/地形工具栏贴靠右侧栏左侧顶部）均适配；
  - `SetWindowDirty` / `InvalidateWindowData` 作用在 `MainToolbar` 时同步右侧栏。
- `dropdown.cpp`：下拉菜单横向位置限制在 `[0, _screen.width - width]`，避免从右侧栏弹出时溢出。
- `widget.cpp`：对所有使用 `SetToolbarMinimalSize` 的控件（铁路/公路/水运/航空/地形/种树等建造工具栏）也应用 40×40 触控尺寸。
- `sdl2_v.cpp`：单指拖动判定改为 `build_mode = (_thd.place_mode != HT_NONE)` 且起点在主窗口上时 `Pan`，否则模拟左键拖动；`Pan` 模式兼容 1 指（普通模式）和 2 指（平移+捏合缩放）。

---

## 6. 用户交互摘要

- **点击**：单指轻点 = 左键点击。
- **单指拖动**：非建造模式下在游戏地图上 = 平移视口；选中建造/放置工具时 = 左键拉框/拖动；起点在窗口上 = 左键拖动窗口内控件。
- **双指**：拖动 = 平移主视口（建造模式也可用）；捏合 = 以中点为锚点缩放，距离变化约 25% 一级。
- **建造确认**：松手后出现确认框，上半区确定、下半区取消，右上角显示预计费用；点框外取消。桥梁先确认再进桥型选择窗。
- **Ctrl 按钮**：点击锁定（按钮凹陷高亮），再次点击或点 `X` 解锁；效果等同按住 Ctrl（拆除保留轨道、相邻站合并等）。
- **X 按钮**：关闭所有非固定/非 vital 窗口并解除 Ctrl 锁定。
- **侧边栏**：左侧 12 个快捷按钮；右侧首行切换按钮在“建设与信息页”“车辆与消息页”之间翻页。
- **界面缩放**：仍用 OpenTTD 自动缩放；不要在设置里调到 300%，否则对话框会超出屏幕。

---

## 7. 踩坑记录（问题 → 根因 → 修复）

| # | 现象 | 根因 | 修复 |
|---|---|---|---|
| 1 | 启动即闪退，无窗口 | 16.0 入口改为 `span`，空参数越界 | `unix_main.cpp` 保证至少有占位程序名 |
| 2 | 找不到 baseset 崩溃 | `SDL_GetPrefPath()` 比实际目录多两层 | Java 写 `.home_dir`，native 读取后设 HOME |
| 3 | `run-as: package not debuggable` | Manifest 未开调试 | 加 `android:debuggable="true"` |
| 4 | 日志 0 字节/停在 baseset | 无调试输出且 `UserError` 在异步 stderr 落盘前 `_Exit(1)` | 同步 `write()` 双写日志 + `[phase]` 阶段标记 |
| 5 | `No available language packs` | 16.0 界面文本改为运行时加载 `.lng`，未打包 | 打包 `strgen` 生成的 66 个 `.lng` |
| 6 | `Failed to find a music set` | 复制了源码树的模板 `no_music.obm/no_sound.obs`（含占位符） | 改用构建目录中由 `settingsgen` 生成的文件 |
| 7 | 退出后再进黑屏 | 主循环结束但进程未退出 | `openttd_main` 返回后 `_exit(rc)` |
| 8 | 状态栏被导航栏遮挡 / 未锁横屏 | 未沉浸式全屏、SDL 在 resizable 下允许竖屏 | Java `applyFullscreen()`、重写 `setOrientationBis()` |
| 9 | 没有缩放 / 预览消失 | 无双指捏合；松手后 `place_mode` 重置覆盖高亮 | 新增 pinch 缩放；完整快照 `TileHighlightData` 并 `freeze` |
| 10 | 车库/隧道等单点工具无确认框、桥梁预览消失 | 这些工具没走拖拽确认路径；桥型选择窗期间未保持冻结 | 新增 `VPM_SINGLE_TILE`/`DDSP_SINGLE_TILE`/`DDSP_BUILD_STATION`，各工具接入；桥梁选型期间保持冻结 |
| 11 | 音乐包下载后无声 | Android 走 `extmidi`，`fork/exec timidity` 失败被静默 | 新增 `android_m.cpp` + TinySoundFont + TimGM6mb，注册工厂优先级高于 extmidi |
| 12 | 新版仍无声（无 `[music]` 日志） | 只有头文件声明，漏掉静态工厂实例 | 补 `static FMusicDriver_Android iFMusicDriver_Android;` |
| 13 | 主菜单报 `Loader for 'lzma' is not available` | 未编 liblzma，CMake 仅警告 | 加入 xz 5.8.1，链接 `liblzma.a` |
| 14 | 300% 缩放对话框挤出屏幕 | 1 逻辑像素 = 3 物理像素，640×480 最小布局装不下 | 保持全局缩放，只加触控最小尺寸与侧边栏 |
| 15 | 工具栏按钮变细长方形、再宽就溢出 | 只加高不加宽；32 按钮平分屏幕宽度 | 40×40 下限 + 原生双页 → 进一步改为左右竖向侧栏 |
| 16 | 侧栏改动后全屏窗口被边距压窄、`_thd` 判定无效 | 状态栏/MainWindow 也被侧栏约束；`_thd.window_class` 不表示建造模式 | `IsWindowConstrainedBySideToolbars()` 白名单；改用 `_thd.place_mode != HT_NONE` |
| 17 | 编译报 `uint` vs `int`、容器构造函数不匹配 | `ScaleGUITrad` 返回 `int`；自定义容器需传 `WidgetType` | 显式类型转换、构造函数参数化 |

---

## 8. 已知限制与风险

**功能/体验**

- 渲染走 SDL2 软件渲染，大存档/高倍缩放可能卡顿；未接 OpenGL ES 后端。
- 无长按右键、滚轮和手势惯性；“右键取消”多用确认框替代，少数右键操作（如旋转建筑、部分工具取消）仍不便。
- 未做 Shift 按钮（避免锁定后绕过建造确认框）；外接键鼠/手柄未专门测试。
- 场景编辑器仍使用 OpenTTD 原生顶部工具栏，与正常游戏的侧栏布局不一致；窗口避让对横竖屏/不同分辨率/折叠屏只覆盖了“锁横屏”的手机场景。
- 字体回退扫描 `/system/fonts`，厂商 ROM 字体命名差异可能导致回退到点阵字或无中文（需真机反馈再调）。
- MIDI 音质/CPU 取决于 TinySoundFont 与 6 MB 音色库；未内置 OpenMSX（约 40 MB，游戏内下载，需要网络）。
- 存档位于应用外部私有目录，卸载即丢；未提供 SAF 导出/导入界面。

**工程/发布**

- 仅编译 `arm64-v8a`；`armeabi-v7a`/`x86_64` 需改 ABI 并重编依赖（`package_apk.sh` 里库路径也需调整）。
- `debuggable=true` + debug 签名，仅适合侧载测试；正式发布需 `debuggable=false`、关闭调试日志或分级、使用自己的 release keystore，并考虑版本号策略。
- 无 CI、无自动化测试；回归依赖真机手测（第 12 节）。
- 多个补丁修改同一文件（`toolbar_gui.cpp`、`sdl2_v.cpp`），升级 OpenTTD 时重放成本会累积；06/07 依赖 04 的按钮 ID 与 06 的触控尺寸逻辑。
- 下载 URL（GitHub/Google/Debian 等）未全部做校验或镜像，长期重建存在外部依赖风险；`TimGM6mb` 有 SHA256 校验，其余源码依赖未固定哈希。
- API 35 / minSdk 24、`extractNativeLibs`、debug 签名在 Android 高版本侧载时可能遇到安装提示（需允许未知来源）；未做 Play 上架合规。

**许可**

- OpenTTD、补丁、OpenGFX、OpenSFX、TimGM6mb 均为 GPL v2；分发 APK 必须同时提供完整对应源码（本仓库 + 指定 tag/commit + 依赖说明）。TinySoundFont 为 MIT。OpenMSX 由用户下载、不随包分发。见 `THIRD_PARTY.md`。

---

## 9. 给评审者的开放问题（重点）

以下问题适合用“全新视角”重新评估；当前实现只是其中一种可行权衡，不是唯一答案。

1. **版本与 SDL 路线**：是否继续跟随 16.0 正式版（SDL2），还是提前规划 17.0/SDL3（上游切 SDL3 后 SDL2 相关补丁 02/03/04/07 中的视频/输入部分必须迁移）？有没有上游新增的 Android 官方或半官方支持可复用？
2. **补丁 vs 分支 vs 上游化**：7 个补丁是否拆得过细/耦合过深？是否应该建立独立 fork 分支（保留上游历史）替代“浅克隆 + 顺序补丁 + 手工生成”？是否值得把部分通用改动（如 Ctrl/X 按钮、触控尺寸）尝试上游化？
3. **UI 方向**：当前“左右侧边栏 + 原生窗口 + 全局 250% 缩放”是否足够？要不要继续 pelya 的完整平板化（去掉标题栏、内容区拖动窗口、更宽滚动条、自动控件尺寸）？代价是回归面扩大到几乎所有窗口。
4. **触控交互**：单指拖动“普通模式平移 / 建造模式拉框”的判定是否直观？是否应引入长按 = 右键、双指点击 = 取消/确认、滚动惯性或可配置手势？确认框是否会干扰高频操作（如大规模铺轨）？
5. **渲染性能**：SDL 软件渲染是否需要改为 OpenGL ES / 纹理缓存 / 降分辨率策略？大存档的瓶颈在哪里，值得投入多少？
6. **构建与发布**：无 Gradle 方案是否继续？是否加 Gradle + GitHub Actions 自动构建/签名/Release？debug 签名与 `debuggable=true` 在分享给他人测试时的安全与升级影响；如何产生正式签名和版本号。
7. **资源与依赖**：把 OpenMSX 直接内置是否利大于弊（+40 MB）？TimGM6mb 音质是否满意，是否换更大 SoundFont 或改用 FluidSynth？依赖是否要 vendor 固定 tarball/哈希或加本地缓存？
8. **数据与系统集成**：存档导出/导入（SAF）、游戏目录迁移、外部存储权限、通知栏/多窗口/悬浮键盘、手柄与鼠标支持，哪些值得做？
9. **测试与维护**：如何降低真机回归成本（模拟器冒烟测试、截图像测试、补丁应用/构建 CI、崩溃符号化脚本）？
10. **合规与署名**：GPL v2 源码提供方式、第三方许可、AI 生成声明、README/文档是否需要更明确的上游归属和修改说明。

---

## 10. 迁移到本地（交接指南）

### 10.1 必须带走的内容

| 内容 | 位置 | 是否在 git | 说明 |
|---|---|---|---|
| 源码/补丁/脚本/文档 | 仓库根目录 | 是（1.3 MB） | `git clone https://github.com/Zephyr-Fall/OpenTTD-Android.git` 即可 |
| 已生成资源 | `app/assets/` | 否（~39 MB） | 可由 `fetch_assets.sh` 重建；直接拷贝可省下载 |
| 本地签名 | `build/debug.keystore` | 否（2.7 KB） | **若要覆盖安装旧版，必须带走**；否则新签名装不上旧包 |
| 构建缓存/依赖 | `external/` | 否（~2.1 GB） | 可重建；带走的收益有限，见 10.2 |
| 最新 APK | `dist/OpenTTD-16.0-arm64-v8a.apk` | 否（~50 MB） | 也可从 GitHub Release 下载 |

> 仓库 `main` 与远端已同步在 `184a70f`；如果本地还没拉取最新补丁/文档，先 `git pull`/clone。

### 10.2 推荐路线：干净重建

要求：Linux x86_64（Ubuntu 24.04 + GCC 13 + CMake 3.28 已验证；WSL2 可用），联网，约 8–15 GB 可用磁盘，首次 20–40 分钟（5 核）。OpenTTD 16.0 要求 C++20，GCC 11（Ubuntu 22.04 默认）可能编不过，建议直接用 Ubuntu 24.04。脚本需要 `bash`、`curl`、`unzip`、`git`、`g++`、`cmake`(≥3.17)、`ninja`、`pkg-config`、JDK（`javac`/`keytool`）、`zip`、`ar`（binutils）。

WSL2 首次准备（管理员 PowerShell）：

```powershell
wsl --install -d Ubuntu-24.04
```

进入 Ubuntu 后安装依赖：

```bash
sudo apt update
sudo apt install -y git curl unzip zip build-essential cmake ninja-build pkg-config openjdk-17-jdk-headless
```

建议把仓库放在 WSL 的 Linux 文件系统（如 `~/projects/OpenTTD-Android`）而不是 `/mnt/c/...`，编译 IO 和权限都更稳。`adb` 可在 Windows 侧使用，安装/推送 APK 时用 `\\wsl.localhost\Ubuntu\home\<user>\projects\OpenTTD-Android\dist\...` 路径访问；或在 WSL 内配置 wireless adb / usbipd。

```bash
git clone https://github.com/Zephyr-Fall/OpenTTD-Android.git
cd OpenTTD-Android
# 若想保留旧版可覆盖安装，把云电脑上的 build/debug.keystore 拷到同路径：
#   scp .../openttd-android/build/debug.keystore build/debug.keystore
bash build.sh
```

`build.sh` 会依次执行：

1. `fetch_sources.sh`：下载 NDK r28c、Android cmdline-tools、platform 35 / build-tools 35、SDL2 2.32.10、zlib 1.3.1、libpng 1.6.47、freetype 2.13.3、harfbuzz 10.1.0、xz 5.8.1，`git clone --depth 1 --branch 16.0-RC3` OpenTTD。
2. `build_deps.sh`：交叉编译依赖到 `external/prefix/arm64-v8a`（liblzma 为静态库，SDL2 为共享库）。
3. `build_host_tools.sh`：本机编译 `settingsgen` / `strgen`。
4. `build_openttd.sh`：检测并顺序应用 `patches/*.patch`，cmake 配置并编译 `libmain.so`。
5. `fetch_assets.sh`：下载 OpenGFX/OpenSFX/TimGM6mb，复制生成版 `no_music.obm`、`no_sound.obs`、`opntitle.dat`、字体与 `.lng`。
6. `package_apk.sh`：打包签名，输出 `dist/OpenTTD-16.0-arm64-v8a.apk`。

**关于带着 `external/` 一起迁移**：`external/` 约 2.1 GB（其中 NDK/SDK 626 MB、源码 449 MB、构建 989 MB、prefix 62 MB），且 CMake 缓存里记录了原路径 `/workspace/openttd-android`。如果本地目录路径不同，直接在旧缓存上构建会找不到路径或重新配置失败。更稳妥的做法是只带走 `external/src`（避免重新下载源码）并把其余交给脚本，或直接删掉 `external/` 重新跑 `build.sh`。只有保持完全相同的绝对路径并接受缓存失效风险时才建议整体拷贝。macOS 不适用当前脚本（NDK/SDK 为 Linux 版，脚本调用 Linux 宿主工具链）；需用 Linux 物理机/虚拟机/WSL2 或自行改脚本。

### 10.3 增量开发常用命令

```bash
# 只改 C++（external/src/openttd 已有补丁）时：
bash scripts/build_openttd.sh
bash scripts/package_apk.sh

# 只改 Java / Manifest / res / assets 时（libmain.so 已存在）：
bash scripts/package_apk.sh

# 安装并抓日志
adb install -r dist/OpenTTD-16.0-arm64-v8a.apk
adb logcat -c && adb logcat -d -s OpenTTD SDL AndroidRuntime
# 游戏内日志：Android/data/org.openttd/files/openttd-log.txt
```

**换上游版本**：删除 `external/src/openttd`（以及 `external/build/arm64-v8a/openttd`），用 `OTTD_REF=16.0 bash scripts/fetch_sources.sh`，确认所有补丁能应用后再编译；冲突时按补丁顺序用 `git apply`/三方对比逐个更新。

### 10.4 修改代码后如何更新补丁（很重要）

`external/src/openttd` 是浅克隆的 OpenTTD 源码，**当前工作树 = 官方 16.0-RC3 + 01..07 全部补丁改动（未提交）**。补丁文件是相对“每个补丁应用前的基线树”生成的，所以不能简单把 `git diff` 整体写回某一个补丁文件。

维护规则与流程：

1. 在 `external/src/openttd` 里正常改代码、编译、真机验证。
2. 确认改动属于哪个补丁（按功能定位；若改动横跨两个功能，应拆分或放回对应补丁）。
3. 用干净基线重建该补丁：在临时目录从官方 16.0-RC3 开始完整重放前置补丁，再覆盖当前文件，`git diff` 生成新补丁。以更新 `07` 为例（涉及 6 个文件）：

```bash
# 1) 准备“07 之前”的基线树：官方 16.0-RC3 + patches/01..06
rm -rf /tmp/patchgen && mkdir -p /tmp/patchgen && cd /tmp/patchgen
git -C /workspace/openttd-android/external/src/openttd archive HEAD | tar x
git init -q && git config user.email a@b && git config user.name a
git add -A && git commit -qm "upstream 16.0-RC3"
for p in /workspace/openttd-android/patches/0[1-6]-*.patch; do git apply "$p"; done
git add -A && git commit -qm "before 07"

# 2) 用当前工作树（16.0-RC3 + 已应用的全部补丁）覆盖该补丁涉及的文件
cd /workspace/openttd-android/external/src/openttd
for f in src/dropdown.cpp src/toolbar_gui.cpp src/video/sdl2_v.cpp \
         src/widget.cpp src/window.cpp src/window_type.h; do
  cp "$f" "/tmp/patchgen/$f"
done

# 3) 生成新补丁并校验
cd /tmp/patchgen && git diff > /workspace/openttd-android/patches/07-android-side-toolbars.patch
cd /workspace/openttd-android/external/src/openttd && \
  git apply --reverse --check /workspace/openttd-android/patches/07-android-side-toolbars.patch
```

如果改动涉及更早编号的补丁（例如同时改了 `02` 的触摸逻辑与 `07` 的映射），从编号最小的受影响补丁开始依次按上述流程重新生成，每生成一个都要先确认它能干净应用到对应基线。`03` 新增的文件若产生修改，同样按该补丁的完整改动集重新导出。

4. 校验反向应用：`git -C external/src/openttd apply --reverse --check patches/07-android-side-toolbars.patch`。
5. 更新 `ANDROID.md` 补丁表（若新增/合并补丁）、提交并推送。

**`build_openttd.sh` 的幂等逻辑**：它只对“编号最大的补丁”做 `apply --reverse --check`，成功则认为补丁已全部应用并跳过。如果手工改过补丁或部分应用，请先确保源码树状态已知（`git checkout -- .` 回到官方 16.0-RC3，再运行脚本按顺序应用），否则可能误判。

### 10.5 推送与发布

- 远端：`https://github.com/Zephyr-Fall/OpenTTD-Android.git`（默认分支 `main`）。推送使用你自己的 GitHub 凭据（SSH key 或 fine-grained PAT，`Contents: Read and write`）；不要把令牌写进仓库或 `.git/config`（远程地址保持普通 URL）。
- Release 维护：标签 `v16.0-rc3-android` 指向 `main` 最新提交；替换附件 `OpenTTD-16.0-arm64-v8a.apk` 并更新说明（可网页操作，或用 `gh release upload` / GitHub API）。
- 每次改资源（baseset/lang/soundfont）时，同步提升 `OpenTTDActivity.java` 中对应 `ensureAssetDir(..., version)` 的版本号（当前 baseset=3、lang=3、soundfont=1），否则覆盖安装后不会重新解压新资源。
- 提交前检查 `git status` 不应包含 `external/`、`build/`、`dist/`、`app/assets/`、`*.keystore`。`README.md` 顶部英文 AI 声明保留。

---

## 11. 应用与打包关键参数

| 项 | 值 |
|---|---|
| 包名 / Activity | `org.openttd` / `org.openttd.OpenTTDActivity` |
| versionCode / versionName | `1600` / `16.0`（Manifest 与 `package_apk.sh` 的 `aapt2 link --version-*` 两处，需同步修改） |
| minSdk / targetSdk | 24 / 35 |
| ABI | `arm64-v8a`（`scripts/env.sh: ABI`） |
| STL | `c++_shared`，打包 `libc++_shared.so` |
| 原生库 | `libmain.so`（strip 后）、`libSDL2.so`（strip 后） |
| 构建工具链 | NDK r28c、CMake 3.28.3、Ninja 1.11.1、JDK 20（javac/keytool）、build-tools 35.0.0 |
| 签名 | `build/debug.keystore`（默认口令 `android`），不在 git |
| 权限 | INTERNET、ACCESS_NETWORK_STATE、VIBRATE |
| 屏幕 | `sensorLandscape`，沉浸式全屏，`LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES`（API 28+） |
| 资源版本号 | baseset 3 / lang 3 / soundfont 1（`OpenTTDActivity.ensureAssetDir`） |

---

## 12. 真机测试清单

1. 覆盖安装后启动进入主菜单，无闪退；日志无 `Error:`/`CRASH`。
2. 主菜单可见标题地图（非空世界）；切换简体中文，文字清晰。
3. 左右侧栏按钮可点，右侧翻页与第二页按钮可用，下拉菜单完整显示在屏幕内。
4. 普通模式单指拖动平移地图；选中建造工具后单指拖动拉框；轻点仍为点击；双指平移/捏合缩放正常。
5. 铁路/公路/水运/机场多向与单点工具、桥梁均弹出确认框，显示预计费用且预览保留；取消/确定行为正确。
6. 开启 `Ctrl` 后执行需 Ctrl 的操作（拆轨保留、相邻站合并等），`X` 关闭未固定窗口并解锁。
7. 铁路/公路/地形等建造工具栏按钮为方形触控尺寸。
8. OpenMSX 音乐包播放有声，日志出现 `[music] android synthesizer ready` / `[music] playing song`。
9. 场景编辑器工具栏保持顶部横栏且可用。
10. 切后台回前台恢复、退出再进不黑屏；新建游戏、保存/读取正常。

---

## 13. 第三方组件与许可

| 组件 | 版本/来源 | 许可 | 备注 |
|---|---|---|---|
| OpenTTD | tag `16.0-RC3` | GPL v2 | 本仓库补丁为其衍生作品，分发时须提供完整对应源码 |
| OpenGFX / OpenSFX | 7.1 / 1.0.3（cdn.openttd.org） | GPL v2 | 随 APK 打包 |
| TimGM6mb SoundFont | Debian `timgm6mb-soundfont 1.3-5` | GPL v2 | 随 APK 打包；`fetch_assets.sh` 校验 SHA256 |
| TinySoundFont | `tsf.h` + `LICENSE`（`patches/05` 内置） | MIT | 软件 MIDI 合成 |
| SDL2 | 2.32.10 | zlib | 共享库 + 官方 Java 壳 |
| zlib / libpng / freetype / harfbuzz / xz(liblzma) | 1.3.1 / 1.6.47 / 2.13.3 / 10.1.0 / 5.8.1 | 各自开源许可 | 静态链接（SDL2 为动态） |
| OpenMSX | 用户游戏内下载 | GPL v2 | 不随包分发 |

详见 `THIRD_PARTY.md`、`COPYING.md`、`LICENSE`。发布 APK 时请保留 `README.md` 中“代码由 AI 辅助生成、真机验证由维护者完成、分发需合规”的声明。

---

## 14. 快速索引

- 触摸状态机与手势：`patches/02-android-touch.patch`、`patches/07-android-side-toolbars.patch` 中的 `src/video/sdl2_v.cpp`
- 确认框与估算：`src/build_confirmation_gui.cpp`、`build_confirmation_func.h`、`command.cpp` 的 `estimate_only`
- Ctrl/X：`toolbar_gui.cpp` 的 `ToolbarCtrlClick` / `ToolbarDeleteClick`，`_touch_ctrl_locked`（`gfx.cpp`）
- 音乐：`src/music/android_m.cpp`（`RenderMusicStream`、`FMusicDriver_Android`）
- 侧栏布局：`toolbar_gui.cpp` 的 `NWidgetVerticalToolbarContainer`、`GetButtonArrangement`、`MakeVerticalToolbar`
- 窗口避让：`window.cpp` 的 `IsVerticalToolbarLayout`、`IsWindowConstrainedBySideToolbars`、`GetToolbarAlignedWindowPosition`
- 构建入口：`build.sh` → `scripts/*.sh`；环境变量：`scripts/env.sh`
- 真机日志：`Android/data/org.openttd/files/openttd-log.txt`
