# Aves for macOS 项目交接文档（HANDOFF）

> **用途**：供下一位 AI 助手（如 Gemini 任务模式）或开发者**零上下文损耗**直接接手继续开发、优化、打包与发布。  
> **最后更新**：2026-12-25 · 当前 Git HEAD：`caeec71`（`main` 分支）· 最新 Release：`v1.15.14-macos.3`

---

## 1. 项目概览与核心目标

- **目标**：将开源 Android Flutter 相册 [`deckerst/aves`](https://github.com/deckerst/aves) 完整移植并重构为**原生 Apple macOS 26「照片」风格**的桌面端图片管理软件，核心使用场景为高效管理本地二次元高清插画库（1,200+ 张 4K PNG/JPG/WebP/动图/视频）。
- **视觉与交互标杆**：深度对标 macOS 26 原生「照片（Photos）」应用（58pt 统一标题栏、38pt 毛玻璃胶囊按钮、36pt 圆形玻璃按钮、242pt 可拖宽/可收起侧边栏、300pt 右侧信息栏、无廉价彩色图标的原生排版设置页、120fps GPU 零闪烁动效）。
- **核心原则**：彻底桌面化，绝不保留安卓手机端交互习惯（禁止多层设置跳转、禁止长按选图、禁止未选中照片上的圆圈角标、禁止安卓 `AlertDialog`）。

---

## 2. 环境与路径信息

| 项目 | 路径 / 值 |
| --- | --- |
| **代码仓库目录** | `/Users/fufu/Desktop/other/日常/aves-macos` |
| **唯一成品 App 路径** | `/Users/fufu/Desktop/other/日常/Aves.app` |
| **GitHub 仓库** | `https://github.com/ruiRun0916/aves-macos`（默认分支 `main`，HEAD `caeec71`） |
| **最新 Release** | `https://github.com/ruiRun0916/aves-macos/releases/tag/v1.15.14-macos.3` |
| **用户实测图库** | `/Users/fufu/Resilio Sync/PxEz`（约 1,234 张图，含子文件夹 `1.横屏图片`、`pinterest `【注意尾部有空格！】、`Skeb🪄🐈_⬛`【含 Emoji】） |
| **SSD 缩略图缓存** | `~/Library/Caches/aves_thumbs_v3/`（上限 512 MB 自动 LRU 清理，当前约 55 MB / 1,500+ 张） |
| **Flutter / Xcode** | `Flutter 3.50.1 (stable)` · `Xcode 27.3 (27C47)` · Apple Silicon (`arm64`) |

---

## 3. 绝对不可违反的红线（历史踩坑总结）

1. **全机只能保留 1 个 `Aves.app`**：
   - 每次 `flutter build macos --release` 拷贝成品到 `/Users/fufu/Desktop/other/日常/Aves.app` 后，**必须**用 `lsregister -u` 注销并删除 `build/macos/Build/Products`，并保持 `build/.metadata_never_index` 存在，最后用 `mdfind "kMDItemFSName == '*Aves*.app'c"` 确认只返回 `/Users/fufu/Desktop/other/日常/Aves.app`。否则 Spotlight 会出现两个 `Aves.app`。
2. **严格只扫描用户选定的文件夹**：
   - 绝不自动扫描桌面/下载/系统图片目录。
   - 严禁对文件夹路径调用 `.trim()`，必须原样保留类似 `pinterest ` 的末尾空格和 Emoji 目录名。
3. **缩放严禁闪烁或重建网格**：
   - `MacosGridTransitionLayer`（`lib/widgets/desktop/macos_zoom_morph.dart`）必须始终保持**恒定组件树拓扑**（禁止静止态与动画态切换不同父节点），底层 `liveGrid` 必须全程保持 **100% 不透明**，`inScale` 与 `outScale` 全程 `>= 1.0` 满幅铺满，且内外层均带 `MacosPalette.canvasBg` 纯色底（防止透明间隙/章节标题重影）。
   - `ThumbnailImage`（`lib/widgets/common/thumbnail/image.dart`）跨 190pt/320pt 档位缩放时，先同步 0ms 从 `entry.cachedThumbnails` 复用内存旧图顶上，再后台无感升级清晰度；不要在 `initState()` 中直接触发 `setState()`。
4. **移动图片绝不能折叠侧边栏二级子相簿**：
   - `DesktopSidebar` 使用黑名单 `static final Set<String> _manuallyCollapsedFolders`，默认所有层级子相簿全部展开。
   - 拖拽移入相簿时只能调用 `source.updateAfterMove(...)` 原地更新，**严禁**调用会清空 SQLite DB 的 `onFoldersChanged()`。
5. **窗口拖动与图片拖拽不能冲突**：
   - `MainFlutterWindow.swift` 中必须保持 `self.isMovableByWindowBackground = false`；窗口拖动仅通过空白标题栏区域的 `MacosWindowDragArea` 调用 `aves/macos_window` 通道的 `performDrag` 实现。
6. **工程语法特性**：
   - 本仓库使用 `package:material_ui/material_ui.dart` 以及 Dart 3.14+ 新特性（如 `class const Foo(...)` 主构造函数、`.mosaic` 枚举简写），修改原版文件时保持原有风格一致。

---

## 4. 核心代码架构与文件地图

### 4.1 macOS 原生层（`macos/Runner/`）
- `macos/Runner/MainFlutterWindow.swift`：
  - 统一透明标题栏（`fullSizeContentView` + `titleVisibility = .hidden`）、最小窗口 `820×540`、窗口位置尺寸自动记忆（`AvesMainWindowFrame`）。
  - `aves/macos_window` 通道：`startDragging`、`toggleZoom`。
  - `aves/macos_thumbnails` 通道 + **`MacosThumbnailEngine`**：8 核 Apple Silicon 并发 `CGImageSourceCreateThumbnailAtIndex` / `AVAssetImageGenerator` 硬件缩略图引擎；支持 **PNG 透明通道检测**（透明立绘/贴纸存 PNG 防黑底，不透明图存硬件 JPEG 0.86）；持久化 SSD 缓存（512 MB LRU 自动清理）+ `prefetchBatch` 后台预热 + `getCacheStats` 统计。
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/`：基于官方 `aves_logo.svg` 重绘的 7 档苹果圆角矩形 macOS 应用图标（`16` ~ `1024`）。
- `macos/Runner/Base.lproj/MainMenu.xib`：原生菜单模板（已将 `APP_NAME` 全部替换为 `Aves`）。

### 4.2 macOS 桌面服务层（`lib/services/macos/`）
- `macos_folder_manager.dart`：持久化用户选定目录 + macOS 内核 **FSEvents** 零空载功耗目录监听（2.2s 防抖、忽略 `.!sync` 等同步临时文件、内部操作调用 `suppressWatcherBriefly()` 静默防重扫）。
- `macos_media_fetch_service.dart`：对接 Swift 8 核硬件缩略图引擎，按 2 档 Retina 尺寸量化（`<=190 -> 384px`，`>190 -> 640px`），提供 `warmDiskCache`、`getDiskCacheStats`。
- `macos_media_edit_service.dart`：移动、复制、重命名、移入 `~/.Trash` 系统废纸篓，操作前自动静默 FSEvents 监听。
- `macos_media_store_service.dart`：32 并发批扫描目录，提取尺寸/时间戳/MIME。
- `macos_metadata_service.dart` / `macos_image_header.dart` / `macos_storage_service.dart` / `macos_misc_services.dart`：本地元数据、图片头解析、存储与桌面辅助服务。

### 4.3 桌面端 UI 与交互组件（`lib/widgets/desktop/`）
- `macos_ui.dart`：苹果 macOS 26 调色板 `MacosPalette`（浅色/深色/纯黑）、`MacosGlassCapsule`、`MacosGlassCircleButton`、`MacosSidebarToggleButton`（SF Symbol 风格细线图标）、`MacosWindowDragArea`、`showMacosContextMenu`（毛玻璃右键菜单）、`showMacosPromptDialog`（毛玻璃输入框弹窗）、`showMacosToast`、`MacosSegmentedControl`、`MacosSplitResizer`。
- `desktop_sidebar.dart`：242pt 持久侧边栏，支持原地切换筛选（`CollectionLens.replaceFilters`）、默认全展开相簿树、实景圆角相簿封面、实时计数监听 `source.eventBus`、拖入相簿/收藏/废纸篓高亮与新建/重命名/删除空相簿。
- `desktop_top_bar.dart`：58pt 毛玻璃顶栏（返回/前进、双行标题统计、缩放滑块胶囊、瀑布流/方格/列表+排序+更多胶囊、信息/收藏/旋转/移动/删除上下文操作胶囊、展开式搜索框）+ 底部悬浮多选工具条 `DesktopMultiSelectBar`（选中 ≥2 项时滑出）。
- `desktop_inspector.dart`：300pt 右侧信息栏（单选预览+快捷操作+元数据+标签+可复制路径；多选四宫格摘要+总大小统计）。
- `macos_drag_controller.dart`：原生感左键拖拽引擎，拖过侧边栏边界线（`sidebarRightEdge`）自动从原瓦片尺寸丝滑缩小至 `56×56`，移回网格区自动恢复原尺寸；按住 `Option` 切换绿色 `+` 复制徽章。
- `macos_viewer_chrome.dart`：58pt 悬浮毛玻璃大图顶栏（避让红绿灯的返回胶囊、序号、居中标题与尺寸信息、缩放胶囊、收藏/旋转/移动/信息/访达/废纸篓胶囊）、左右悬浮切图箭头、60pt 底部自动居中缩略图胶片条、与右侧信息栏 220ms 同步滑移。
- `macos_zoom_morph.dart`：零闪烁 120fps GPU 缩放/视图切换/布局切换过渡层。

### 4.4 核心改造过的原版 Aves 文件
- `lib/widgets/home/home_page.dart`：macOS 内存 `imageCache` 提升至 `5000 张 / 768 MiB`。
- `lib/widgets/collection/collection_page.dart`：持久桌面壳、侧边栏拖宽与拖到最左自动收起、历史前进/后退栈（`⌘[`/`⌘]`）、统一 `HardwareKeyboard` 快捷键控制器、原生中文 `PlatformMenuBar`、FSEvents 增量刷新。
- `lib/widgets/collection/collection_grid.dart` & `lib/widgets/common/tile_extent_controller.dart`：缩放锚点保持（锚定当前选中或视口首图）、`scrollCacheExtent: 1400.0`、`stepColumnCount` 单次重排+GPU 过渡。
- `lib/widgets/collection/grid/tile.dart`：0ms 单击即选、双击/`Space`/`Enter` 开大图、`⌘+单击`多选、`⇧+单击`范围选、右键菜单、悬停微光与按压缩放反馈。
- `lib/widgets/common/grid/scaling.dart`：macOS 触控板双指捏合直通零闪烁列数缩放（禁用安卓灰块遮罩）。
- `lib/widgets/common/grid/overlay.dart` / `lib/widgets/common/thumbnail/overlay.dart` / `lib/widgets/common/grid/header.dart`：3px Apple Blue 选中框、隐藏 macOS 端安卓右下角全屏箭头、分组标题带张数统计。
- `lib/widgets/common/thumbnail/image.dart` & `lib/model/entry/extensions/images.dart`：单次解码架构、跨档位内存预填防闪灰、异步图 140ms 淡入。
- `lib/widgets/viewer/entry_viewer_stack.dart` / `entry_vertical_pager.dart` / `visual/entry_page_view.dart` / `controls/controller.dart`：邻图全分辨率内存预解码、长按方向键高速连续翻图、`⌘+`/`⌘-`/`⌘0`/`⌘1`/`⌘+滚轮` 平滑缩放、`Home`/`End`/`⇧R`/`⌘I`、放大时防滚轮误切图、已清除重复的深色 Material 箭头。
- `lib/widgets/settings/settings_desktop_page.dart`：纯文字导航侧栏 + 6 个平铺原生设置面板（文件夹与图库、外观与显示含 4 张主题预览卡、网格与缩略图、大图查看器、隐私与回收站含实时 SSD 缓存统计、快捷键一览）。

### 4.5 自动化与视觉回归测试
- `test/macos_drag_test.dart`：拖拽抬起、目标高亮、落盘移动测试。
- `test/macos_refactor_test.dart`：共 8 项回归测试（原位切换、移动后二级菜单保持展开、跨边栏缩放拖拽、浅色/深色全屏渲染、`820×540` 最小窗口无溢出压测、**像素级缩放零闪白+零重建断言**、查看器缩放胶囊、毛玻璃弹窗）。

---

## 5. 开发、构建与发布命令速查

### 5.1 静态检查与自动化测试（每次改动必跑）
```bash
cd "/Users/fufu/Desktop/other/日常/aves-macos" && \
flutter analyze --no-fatal-infos --no-fatal-warnings lib/ && \
flutter test test/macos_drag_test.dart test/macos_refactor_test.dart
```

### 5.2 快速增量热编（仅改了 `lib/` Dart 代码，未改 `macos/` Swift/资源，约 1 分 15 秒）
```bash
cd "/Users/fufu/Desktop/other/日常/aves-macos" && \
flutter assemble -dTargetPlatform=darwin -dDarwinArchs=arm64 -dBuildMode=release -dTargetFile=lib/main.dart --output=/tmp/aves_local_out release_macos_bundle_flutter_assets && \
(pkill -9 -f "[A]ves.app/Contents/MacOS/Aves" 2>/dev/null || true) && \
rm -rf "/Users/fufu/Desktop/other/日常/Aves.app/Contents/Frameworks/App.framework" && \
ditto "/tmp/aves_local_out/App.framework" "/Users/fufu/Desktop/other/日常/Aves.app/Contents/Frameworks/App.framework" && \
rm -rf "/tmp/aves_local_out" && \
xattr -cr "/Users/fufu/Desktop/other/日常/Aves.app" && \
codesign --force --deep --sign - "/Users/fufu/Desktop/other/日常/Aves.app" && \
(nohup "/Users/fufu/Desktop/other/日常/Aves.app/Contents/MacOS/Aves" > /tmp/aves_verify.log 2>&1 &)
```

### 5.3 完整 Release 编译（改了 `macos/` Swift、图标、Info.plist、XIB 时必跑，约 1 分 40 秒）
```bash
cd "/Users/fufu/Desktop/other/日常/aves-macos" && \
flutter build macos --release && \
(pkill -9 -f "[A]ves.app/Contents/MacOS/Aves" 2>/dev/null || true) && \
rm -rf "/Users/fufu/Desktop/other/日常/Aves.app" && \
ditto "build/macos/Build/Products/Release/Aves.app" "/Users/fufu/Desktop/other/日常/Aves.app" && \
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister" && \
("$LSREG" -u "$(pwd)/build/macos/Build/Products/Release/Aves.app" 2>/dev/null || true) && \
("$LSREG" -u "$(pwd)/build/macos/Build/Products/Debug/Aves.app" 2>/dev/null || true) && \
rm -rf build/macos/Build/Products && \
touch build/.metadata_never_index && \
xattr -cr "/Users/fufu/Desktop/other/日常/Aves.app" && \
codesign --force --deep --sign - "/Users/fufu/Desktop/other/日常/Aves.app" && \
"$LSREG" -f "/Users/fufu/Desktop/other/日常/Aves.app" && \
(nohup "/Users/fufu/Desktop/other/日常/Aves.app/Contents/MacOS/Aves" > /tmp/aves_verify.log 2>&1 &)
```

### 5.4 实机健康核验
```bash
pgrep -fl "[A]ves.app/Contents/MacOS/Aves" && \
echo "FLUTTER_ERR_COUNT=$(grep -c 'FLUTTER_ERR' /tmp/aves_verify.log || true)" && \
codesign --verify --deep --strict "/Users/fufu/Desktop/other/日常/Aves.app" && \
mdfind "kMDItemFSName == '*Aves*.app'c"
```

### 5.5 推送 GitHub 与发布新 Release
```bash
cd "/Users/fufu/Desktop/other/日常/aves-macos" && \
git push origin main && \
ditto -c -k --sequesterRsrc --keepParent "/Users/fufu/Desktop/other/日常/Aves.app" /tmp/Aves-macOS.zip && \
gh release create v1.15.14-macos.4 /tmp/Aves-macOS.zip --title "Aves for macOS v1.15.14-macos.4" --notes "..." && \
rm -f /tmp/Aves-macOS.zip
```

---

## 6. 后续可继续推进的优化 Backlog（按推荐优先级）

> 当前版本已是可日常使用的完整成品，以下为进阶打磨方向（或优先处理用户新反馈的问题）：

1. **查看器与网格剩余安卓弹窗彻底原生化**：
   - 将移动/复制相簿选择器、批量重命名、编辑标签、星级评分、删除确认弹窗逐步替换为与 `showMacosPromptDialog` 同风格的 macOS 毛玻璃弹窗。
2. **网格空地框选（Marquee Box Select）与剪贴板图片复制（`⌘C`）**：
   - 支持从空白处拖出蓝色半透明框选矩形批量选择（与图片上左键拖拽不冲突）；支持按 `⌘C` 直接将原图位图复制到 macOS 剪贴板以便直接粘贴到微信/QQ/浏览器。
3. **大图查看器进阶体验**：
   - 在大图右上角缩放胶囊旁显示实时缩放百分比徽章（如 `150%`，点击重置 100%/适应窗口）。
   - 视频播放器（`media_kit_video`）在 macOS 下的控制条样式统一为毛玻璃风格，支持空格播放/暂停与方向键快进/快退。
4. **访达右键「打开方式」与拖入外部图片**：
   - 在 `Info.plist` 注册常见图片 MIME/UTI（PNG/JPG/WebP/GIF/HEIC），支持在 Finder 中双击图片用 Aves 打开，以及把外部图片拖进 Aves 窗口直接导入当前相簿。
5. **侧边栏标签与智能筛选增强**：
   - 在侧边栏新增「标签」分组（方便按画师/角色标签管理二次元插画），并完善顶部搜索框对标签、分辨率、文件名的即时筛选提示。
6. **GitHub 仓库主页 README 更新**：
   - 当前 `README.md` 仍保留原版 Android Aves 说明，可补充 macOS 版截图、功能特性、快捷键一览与 Release 下载说明。

---

## 7. 给 Gemini 任务模式的直接交接指令（可直接复制使用）

```text
请先阅读项目交接文档：/Users/fufu/Desktop/other/日常/aves-macos/HANDOFF.md
里面包含完整的代码架构、环境路径、不可违反的红线（如全机只能保留一个 /Users/fufu/Desktop/other/日常/Aves.app、不能破坏零闪烁缩放与二级菜单常开、不能扫描未授权文件夹）、构建签名命令与后续优化清单。

读完后，请先基于当前最新代码（main 分支）按我的新需求继续开发/优化；每次改动完成后必须：
1. 跑通 flutter analyze 与 flutter test；
2. 编译签名并更新唯一成品 /Users/fufu/Desktop/other/日常/Aves.app（清理 build/macos/Build/Products 防止出现重复应用）；
3. 实机启动确认 0 报错；
4. 提交代码并推送到 GitHub main（必要时更新 Release）。
```
