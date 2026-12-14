# Clip Panel 工程概览

> 本文基于 2026-07-25 的工作区代码静态盘点，描述的是当前实际实现，而不是规划中的能力。

## 1. 产品定位

Clip Panel 是一个以剪贴板为入口的个人桌面效率工具，应用名在打包配置中为 `DevBox`。它的核心价值不是单纯保存复制历史，而是让复制过的文本、图片、文件和链接可以被快速召回、检索、转换、比较、收藏和再次粘贴。

项目当前明显偏向 macOS 和开发者个人工作流：

- 常驻后台，使用全局快捷键唤起。
- 以剪贴板历史作为主工作区。
- 集成 JSON 美化、进制/编码/时间戳/链地址转换。
- 集成文本差异比较、2FA 验证码和公网 IP 查询。

因此，更准确的定位是：

> 一个本地优先、键盘优先、以剪贴板内容为上下文的个人工作台。

工程范围仅包括 Clip Panel 桌面应用及其运行、打包所需代码。仓库中的
`shell/`、`remote/` 和 `alias.ini` 是同仓存放的个人常用命令，不属于
Clip Panel 工程，也不纳入本文的功能、架构和产品路线。

## 2. 当前能力

### 2.1 剪贴板记录

- 监听文本、图片、远程 URL 和本地文件路径。
- 默认保留最近 100 条，可在设置中调整为 10～1000 条。
- 相同内容再次出现时更新时间并移到前面，避免重复记录。
- 超出上限时优先删除最旧的未置顶记录。
- 支持文本、图片、对象/文件、链接类型过滤。
- 支持卡片视图、列表视图和精简模式。
- 支持按内容、标签和内容类型搜索。
- 支持置顶记录。

图片会以 Base64 或自定义 `rawrgba:` 格式保存在 SQLite 中；文件记录保存的是本地路径，不复制文件本身。

### 2.2 快速召回与粘贴

- 默认全局唤起快捷键为 `Ctrl+Alt+Cmd+I`，可以在设置中修改。
- 应用隐藏后仍继续监听剪贴板。
- 普通模式下：
  - 选中历史项会在下方工具区展示内容。
  - 双击历史项会复制并把该项提升到较新的位置。
  - 在列表中按 Enter 会复制该项、隐藏窗口并模拟系统粘贴。
- 精简模式下：
  - 只保留搜索和单列历史列表。
  - 单击复制所选内容并保持窗口打开。
  - 在搜索框或列表中按 Enter 会粘贴到上一个应用并隐藏窗口。
  - Shift+Enter 只复制并保持窗口打开，Esc 直接隐藏窗口。
- `Ctrl+F` 聚焦搜索框，搜索框内可以用上下方向键进入列表。

### 2.3 收藏与比较

- 可以把历史项拖入 Favorites 区域，并添加最长 20 个字符的标签。
- 收藏项支持搜索、改名、取消收藏和双击复制。
- 把一个历史项拖到另一个历史项上，可以打开文本差异窗口。
- 差异比较支持文本、URL 和文件路径类内容，包含行内差异高亮。

当前“置顶”和“收藏”是两套不同机制：

- 置顶仍属于历史记录，受主列表管理。
- 收藏会把内容复制到独立的 `favorite_items` 表中。

### 2.4 内容检查与转换

选中内容后，下方工具区可以：

- 编辑、复制、清空文本。
- 切换自动换行。
- 对完整或夹杂在普通文本中的 JSON 片段进行容错美化。
- 在二进制、八进制、十进制、十六进制和字节序列之间展示转换结果。
- 在 EVM、Tron Base58Check 和 Tron Hex 地址之间转换。
- 展示 ASCII 编码、ASCII 文本、Unicode 转义和 Unicode 文本。
- 在 Unix 时间戳和 UTC 时间之间转换。
- 展示图片预览。
- 展示本地文件图标、路径和文件大小。

这些转换目前以“自动识别并展示”为主，结果字段没有统一的快捷复制操作。

### 2.5 敏感内容提醒

设置中可以维护不区分大小写的敏感关键词，并配置：

- 设置窗口默认只显示关键词数量，点击“编辑”后才展示具体内容。
- 命中后是否从候选列表隐藏。
- 是否显示屏幕角落悬浮提醒。
- 提醒显示在哪个角落。
- 点击提醒后清空当前系统剪贴板。

这项功能的目标是演示或共享屏幕时避免敏感内容出现在界面上，不是阻止记录。
命中内容仍按普通剪贴板记录写入数据库，但会从候选列表、搜索结果、精简模式
和详情/转换面板隐藏；收藏中的敏感内容也不会在点击后进入详情面板。悬浮提醒
用于提示当前剪贴板命中了规则，用户可以选择点击后清空系统剪贴板。

### 2.6 2FA

- 可以手动添加 Issuer、Secret 和名称。
- 展开后显示基于 TOTP 的 6 位验证码。
- 每秒显示剩余有效时间，并在 30 秒窗口切换时刷新。
- 双击验证码可以复制。
- 面板默认折叠并标记为“已遮蔽”。

2FA Secret 当前以明文存储在应用 SQLite 数据库中。

### 2.7 标题栏工具

- 窗口关闭、最小化、最大化和置顶。
- 调节窗口透明度，默认 80%。
- 展示当前 Unix 时间戳，点击可复制。
- 按需查询公网 IPv4 和所在国家：
  - 先请求 `api4.ipify.org`。
  - 再请求 `ipwho.is` 获取国家信息。

公网 IP 不会在启动时自动查询，只有点击后才发起网络请求。

## 3. 技术结构

### 3.1 技术栈

- Python 桌面应用。
- PyQt6 负责窗口、剪贴板、拖拽、系统托盘和网络请求。
- SQLite 负责本地持久化。
- `pynput` 负责全局快捷键和模拟粘贴。
- `pyotp` 负责 TOTP 验证码。
- `py2app` 负责 macOS 应用打包。

### 3.2 启动链路

```text
main.py
  ├─ 初始化日志和崩溃记录
  ├─ 创建 QApplication
  ├─ 创建唯一的 DB 实例
  ├─ 创建 Repository 与 Service 容器
  │    ├─ SettingsService
  │    ├─ SensitiveContentService
  │    ├─ ClipboardHistoryService
  │    └─ MFAService
  ├─ 创建 ClipboardManager
  │    ├─ 监听 Qt clipboard.dataChanged
  │    ├─ 每 500 ms 轮询剪贴板签名
  │    └─ 把规范化后的内容交给 Service 层
  ├─ 创建 ClipboardGUI
  │    ├─ 历史列表 / 收藏 / 搜索
  │    ├─ 内容转换工具区
  │    ├─ 2FA
  │    └─ 自定义标题栏
  ├─ 创建系统托盘
  └─ 注册全局快捷键及 30 秒存活检查
```

剪贴板同时使用 Qt 变更信号和轮询签名，是为了提高 macOS 后台场景下的捕获可靠性。图片读取还包含延迟处理和最多 4 次重试。

### 3.3 主要目录

```text
clip-pannel/python/
├── src/
│   ├── main.py                         应用入口
│   ├── app/
│   │   └── constants/                  内容类型、设置键和默认值
│   ├── configuration/
│   │   └── hotkey.py                   默认快捷键
│   ├── core/
│   │   ├── clipboard/
│   │   │   ├── manager.py              Qt 剪贴板采集适配器
│   │   │   └── image_payload.py        图片序列化与反序列化
│   │   ├── database/
│   │   │   ├── db.py                   SQLite 表结构和 CRUD
│   │   │   └── models.py               ClipboardItem、TwoFactorSecret
│   │   ├── repositories/
│   │   │   ├── contracts.py            Service 层依赖的持久化契约
│   │   │   └── sqlite.py               SQLite Repository 适配器
│   │   ├── services/
│   │   │   ├── container.py            统一依赖组装
│   │   │   ├── history.py              历史、去重、裁剪和收藏规则
│   │   │   ├── settings.py             类型化设置访问
│   │   │   ├── sensitive.py            敏感内容判断与加密策略
│   │   │   └── mfa.py                  2FA 业务服务
│   │   ├── hotkey.py                   全局快捷键
│   │   ├── json_pretty.py              容错 JSON 美化
│   │   └── logging_utils.py            日志与崩溃处理
│   └── ui/
│       ├── main_window.py              主窗口组合
│       ├── main_window_*.py            布局、视图、交互等 mixin
│       ├── calculator.py               内容检查与转换
│       ├── diff_dialog.py              文本差异窗口
│       ├── list_widgets.py             列表、拖拽、绘制
│       ├── favorites_list.py           收藏区
│       ├── sensitive_indicator.py      敏感内容悬浮提示
│       ├── title.py                    自定义标题栏
│       └── styles.py                   Qt 样式
├── setup.py                        py2app 打包配置
└── requirements.txt                Python 依赖
```

主窗口通过把多个 mixin 的方法绑定到 `ClipboardGUI` 上拆分文件。运行时依赖遵循
`UI → Service → Repository → Model`：`ClipboardManager` 只承担 Qt
剪贴板适配与信号转发，历史、设置、敏感规则和 MFA 进入独立 Service；Repository
隔离现有 SQLite 实现。所有组件由 `main.py` 注入并共享一个 `DB` 实例。

目录树有意省略了不属于 Clip Panel 工程范围的个人命令文件。

## 4. 数据与运行时文件

### 4.1 SQLite 位置

默认数据库文件名为 `devbox.db`。

| 平台 | 默认位置 |
| --- | --- |
| macOS | `~/Library/Application Support/clip-panel/devbox.db` |
| Windows | `%APPDATA%/clip-panel/devbox.db` |
| Linux | `$XDG_STATE_HOME/clip-panel/devbox.db`，未设置时为 `~/.local/state/clip-panel/devbox.db` |

支持两个环境变量：

- `CLIP_PANEL_DATA_DIR`：覆盖数据目录。
- `CLIP_PANEL_DB_PATH`：直接指定数据库文件。

如果新位置没有数据库，代码会尝试从历史 `instance/devbox.db` 位置复制旧数据。

### 4.2 数据表

| 表 | 用途 |
| --- | --- |
| `clipboard_items` | 剪贴板历史、内容类型、时间、标签和置顶状态 |
| `favorite_items` | 独立复制的收藏内容 |
| `two_factor_secrets` | 2FA 名称、Issuer 和明文 Secret |
| `app_settings` | 快捷键、最大记录数和敏感内容设置 |

### 4.3 日志

macOS 默认日志目录：

```text
~/Library/Logs/clip-panel/
├── clip-panel.log
└── clip-panel.fault.log
```

普通日志采用 5 MB 轮转，保留 3 份备份。应用还安装了 Python、线程、不可抛出异常和 Qt 消息处理器。

## 5. 当前边界与风险

### 5.1 平台边界

- 虽然部分路径逻辑兼容 Windows/Linux，但打包、权限提示、快捷键处理和窗口行为均明显以 macOS 为主。
- 系统托盘图标使用主题图标，在 macOS 打包环境中可能没有预期图标。
- 全局快捷键和模拟粘贴需要 macOS 辅助功能权限，部分环境还可能需要输入监控权限。

### 5.2 数据与隐私

- 剪贴板历史、图片和 2FA Secret 均未加密。
- 敏感词功能有意保留记录，只负责展示保护；需要确保所有非主动展示入口都一致遵守隐藏规则。
- 图片以文本形式写入 SQLite，容易使数据库快速膨胀。
- 没有应用内的数据导出、备份、恢复和彻底清理功能。

### 5.3 工程维护

- 当前已有基于临时 SQLite 数据库和离屏 Qt 的自动化测试，覆盖纯函数、数据库兼容、
  历史去重与裁剪、类型化设置、敏感展示保护及关键窗口交互。
- README 写的是 Python 3.8+，但当前工程规则要求 Python 3.11，版本口径不一致。
- Python 开发入口是 `python/src/main.py`。
- `requirements.txt` 同时包含运行依赖和打包依赖，没有开发依赖分组或锁文件。
- 多处 UI 文案中英混用，应用名也在 Clip Panel、Clipboard、DevBox、Command 之间不统一。

## 6. 一句话结论

工程已经形成了一个能实际服务个人开发工作的剪贴板工作台，核心链路完整，且在后台捕获、快速召回和内容转换上有明显积累；下一阶段最值得投入的是保证敏感内容在演示时不会从任何非主动入口意外展示，再把现有转换与操作收敛成更快、更一致的键盘工作流。
