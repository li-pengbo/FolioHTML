# 简阅 HTML (FolioHTML)

一款简洁、优雅、与原生 iOS 设计语言深度对齐的本地 HTML 阅读器，基于 **SwiftUI (iOS 17+)** 与 **WebKit (`WKWebView`)** 构建，零第三方依赖。

---

## 核心特性

### 1. 极致流畅的本地 HTML 打开体验
- **WebKit 进程预热 (`WebViewPrewarmer`)**：应用启动即在后台预热 `WKProcessPool` 并预编译原生 `WKContentRuleList` 规则字节码，消除首次打开 HTML 时的冷启动白屏延迟。
- **零内存拷贝文件流加载 (`loadFileURL`)**：直接通过 `WKWebView.loadFileURL(_:allowingReadAccessTo:)` 流式渲染本地文档，即使是数十 MB 的 SingleFile 单文件归档网页或长篇技术手册也能保持 60/120Hz 顺滑滚动。
- **完整支持本地相对路径资源与文件夹导入**：
  - 支持 `.html`、`.htm`、`.xhtml`、`.webarchive` 单文件批量导入；
  - 自动识别并一并导入同目录下的 `<文件名>_files` 配套资源目录；
  - 支持直接导入整个 **HTML 文件夹**（保留本地图片、CSS 样式表以及多章节 `.html` 之间的相对跳转与边缘手势返回）。
- **离线极速模式（拦截失效外链）**：通过原生 WebKit 内容拦截器默认阻断离线状态下无法访问的远程追踪脚本或失效 CDN，避免保存的网页卡在加载阶段（可在 `Aa` 外观面板一键切换允许加载网络资源）。
- **智能中文编码识别与乱码修复 (`CharsetDetector`)**：自动检测 `UTF-8`、`UTF-16`、`GB18030 / GBK / GB2312`、`Big5`、`Shift-JIS` 等编码；遇到非 UTF-8 旧版中文网页时自动在同目录生成 UTF-8 规范化缓存副本，既彻底告别乱码又完整保留相对图片路径。

### 2. 原生 iOS 美学与沉浸式交互
- **文库视图 (`LibraryView`)**：
  - 原生 `NavigationStack` 大标题、下拉搜索栏（检索标题、文件名与正文摘要）、**列表 / 卡片网格**双视图切换；
  - 支持左滑/右滑快捷操作（置顶、重命名、删除）、长按上下文菜单、阅读进度徽章以及从系统**「文件」App / 隔空投送 / 微信 / Safari「用其他应用打开」**直接导入阅读，同时支持拖放（Drag & Drop）与「文件」App 应用目录共享。
- **沉浸式阅读器 (`ReaderView`)**：
  - **自动隐藏毛玻璃工具栏**：向下阅读自动收起顶栏与底栏并隐藏状态栏，向上轻滚或轻点正文空白处优雅唤出。
  - **零白屏闪烁四款主题**：内置**跟随系统**、**纯白 (`#FFFFFF`)**、**羊皮纸 (`#F7F1E5`)**、**静夜 (`#141416`)**，SwiftUI 背景与 `WKWebView` 容器底色像素级同步。
  - **原版排版 / 优雅阅读双模式 (`Aa`)**：既可 100% 忠实呈现原始网页排版（可选自动注入移动端视口与图片防横向溢出），也可一键切换至媲美 Apple Books 的舒适行距、版心宽度与**无衬线（系统/苹方）/ 衬线（宋体/New York）**字体，字号支持 `75%–200%` 无刷新实时缩放。
  - **智能目录 (`H1`–`H4`)、页内高亮查找、进度自动记忆、PDF 导出与 AirPrint 打印**。

---

## 项目架构

```text
FolioHTML/
├── FolioHTML.xcodeproj/            # 原生 Xcode 15/16+ 工程（零外部第三方依赖，开箱即编译）
├── project.yml                     # XcodeGen 工程描述文件（可选重新生成工程）
├── Packages/
│   └── HTMLReaderCore/             # 独立核心引擎 Swift Package（跨平台可测试）
│       ├── Sources/HTMLReaderCore/
│       │   ├── CharsetDetector.swift       # BOM / Meta 编码探测与 GB18030/Big5/UTF-16 转码
│       │   ├── HTMLMetadataExtractor.swift # 极速标题、正文摘要、Viewport 与静态目录提取
│       │   ├── ReaderStyleEngine.swift     # 主题样式 CSS、实时排版 JS 桥接与离线拦截规则
│       │   ├── ReadingPreferences.swift    # 阅读外观与排版偏好模型
│       │   ├── DocumentRecord.swift        # 沙盒容器升级安全的相对路径文档记录模型
│       │   └── LibraryStore.swift          # 文件与文件夹导入、索引持久化与示例指南初始化
│       └── Tests/HTMLReaderCoreTests/      # 核心模块完整单元测试
└── FolioHTML/                      # iOS 17+ 原生应用层（iPhone & iPad 通用）
    ├── App/                        # 应用入口、外部文件打开处理与 @Observable 状态协调
    ├── Services/                   # WebKit 进程预热、颜色工具、PDF 导出与 AirPrint 打印
    ├── Views/Library/              # 文库列表/网格、搜索、导入菜单与手势交互
    ├── Views/Reader/               # WKWebView 零泄漏桥接、外观面板、目录抽屉与页内查找栏
    └── Resources/                  # Info.plist 文档类型关联、中英双语 String Catalog 与图标资源
```

---

## 编译与运行指南

### 环境要求
- **macOS 14 Sonoma** 或更高版本
- **Xcode 15.3 / Xcode 16.0** 或更高版本
- **目标系统**：iOS 17.0+（支持 iPhone 与 iPad）

### 在真机或模拟器上运行
1. 克隆本仓库：
   ```bash
   git clone https://github.com/li-pengbo/FolioHTML.git
   cd FolioHTML
   ```
2. 直接双击打开 `FolioHTML.xcodeproj`（无需执行 `pod install` 或安装任何第三方库）。
3. 如需安装到个人 iPhone / iPad 真机：
   - 在 Xcode 左侧选中 **FolioHTML** 工程 -> **Targets: FolioHTML** -> **Signing & Capabilities**；
   - 勾选 **Automatically manage signing**，选择你的 Apple ID 个人团队（Personal Team），按需修改 `Bundle Identifier`（例如 `com.yourname.foliohtml`）；
   - 连接设备并按下 `⌘R` 即可直接运行。

### 命令行运行单元测试与模拟器构建
```bash
# 1. 运行核心解析与存储引擎单元测试
swift test --package-path Packages/HTMLReaderCore

# 2. 命令行构建 iOS 模拟器版本
xcodebuild \
  -project FolioHTML.xcodeproj \
  -scheme FolioHTML \
  -configuration Release \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```
