# Clip Panel 开发与运行指南

> 当前项目主要面向 macOS。本指南以 Python 3.11 和源码运行方式为准。

本指南只覆盖 Clip Panel 桌面应用。仓库中的 `shell/`、`remote/` 和
`alias.ini` 是同仓存放的个人常用命令，不属于工程运行依赖或开发范围。

## 1. 环境要求

- macOS。
- Python 3.11。
- 可用的 `pip` 和 `venv`。
- 构建 `.app` 时需要 Xcode Command Line Tools。
- 全局快捷键和自动粘贴需要授予辅助功能权限。

Python 依赖定义在 `requirements.txt`：

- `PyQt6`
- `pyotp`
- `pynput`
- `py2app`
- `modulegraph`
- 相关 setuptools 依赖

## 2. 本地安装

在仓库根目录执行以下命令。后续命令均从 `python/` 目录执行。

```bash
python3.11 -m venv .venv
source .venv/bin/activate
cd python
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
```

仓库中可能已经存在 `.venv`，但不应假设它的 Python 版本和依赖状态正确。

## 3. 开发模式启动

```bash
source ../.venv/bin/activate
python src/main.py
```

`python/start.sh` 只负责打开已安装到 `/Applications/DevBox.app` 的应用。

## 4. 首次运行权限

应用启动后如全局快捷键注册失败，在 macOS 中检查：

```text
系统设置
  → 隐私与安全性
  → 辅助功能
```

如果快捷键或模拟粘贴仍不工作，再检查“输入监控”权限。修改权限后通常需要完全退出并重新启动应用。

应用读取剪贴板是核心能力；打包时的 `Info.plist` 中包含剪贴板用途说明。

## 5. 常用交互

| 操作 | 行为 |
| --- | --- |
| `Ctrl+Alt+Cmd+I` | 默认显示/隐藏应用 |
| `Ctrl+F` | 聚焦当前搜索框 |
| 搜索框 `↓` / `↑` | 进入列表首项/末项 |
| 普通模式列表 Enter | 粘贴到上一个应用并隐藏窗口 |
| 普通模式列表 Shift+Enter | 只复制并保持窗口打开；可在设置中启用纯文本复制 |
| 普通模式双击 | 复制记录并更新其最近使用时间 |
| 精简模式单击 | 快速复制，窗口保持打开 |
| 精简模式 Enter | 粘贴到上一个应用并隐藏窗口 |
| 精简模式 Shift+Enter | 只复制，窗口保持打开 |
| 精简模式 Esc | 直接隐藏窗口 |
| 拖到 Favorites | 创建带标签的收藏 |
| 历史项拖到另一历史项 | 打开文本差异比较 |
| 双击收藏 | 复制收藏内容 |
| 点击标题栏时间戳 | 复制当前 Unix 时间戳 |
| 点击公网 IP | 按需查询公网 IPv4 和国家 |

快捷键、最大历史数和敏感关键词可以通过标题栏设置按钮修改。敏感词正文默认
收起，设置窗口只显示已配置数量；点击“编辑”后才会展示具体内容。

## 6. 开发数据隔离

开发或测试时建议显式指定独立数据库，避免读写日常使用的数据：

```bash
export CLIP_PANEL_DATA_DIR=/tmp/clip-panel-dev
python src/main.py
```

或者直接指定数据库：

```bash
export CLIP_PANEL_DB_PATH=/tmp/clip-panel-dev/devbox.db
python src/main.py
```

不要使用生产中的个人数据库做自动化测试，因为其中可能包含剪贴板历史和 2FA Secret。

## 7. 数据库与迁移

SQLite 表会在 `DB()` 初始化时通过 `CREATE TABLE IF NOT EXISTS` 自动创建。目前没有正式的 schema migration 机制。

默认 macOS 数据库：

```text
~/Library/Application Support/clip-panel/devbox.db
```

查看表结构时建议先复制一份数据库，并在副本上操作。应用运行时不要直接修改数据库。

当前数据表：

- `clipboard_items`
- `favorite_items`
- `two_factor_secrets`
- `app_settings`

新增或调整字段时，需要同时考虑：

- 新安装的建表逻辑。
- 已有用户数据库的兼容升级。
- `ClipboardItem` / `TwoFactorSecret` 数据模型。
- 查询、插入和更新 SQL。
- 打包应用的数据迁移行为。

## 8. 日志与问题定位

macOS 日志位于：

```text
~/Library/Logs/clip-panel/clip-panel.log
~/Library/Logs/clip-panel/clip-panel.fault.log
```

常见问题排查：

### 全局快捷键无效

1. 查看普通日志中的 `Failed to register global hotkey`。
2. 检查辅助功能和输入监控权限。
3. 确认快捷键没有被系统或其他应用占用。
4. 在设置中恢复默认快捷键后重试。

应用每 30 秒检查一次监听线程，如果线程退出会尝试重新注册。

### 后台漏记剪贴板

1. 检查应用是否仍在运行，而不是只隐藏了窗口。
2. 查看 `clip-panel.log` 中的剪贴板异常。
3. 分别验证纯文本、文件和图片。
4. 图片读取存在延迟和重试，测试时不要只观察复制后的瞬间。

### 图片无法恢复

历史图片可能是普通 Base64 编码，也可能是 `rawrgba:` 自定义格式。解码失败时日志中会出现图片 payload 相关信息。

### 数据库位置不符合预期

检查是否设置了：

```text
CLIP_PANEL_DATA_DIR
CLIP_PANEL_DB_PATH
```

如果都没有设置，应用会使用平台默认目录，并可能从旧的 `instance/devbox.db` 迁移。

## 9. 测试现状

当前仓库已有可执行的 pytest 测试。测试使用临时 SQLite 数据库、mock/stub
外部依赖，并通过 `QT_QPA_PLATFORM=offscreen` 验证关键 Qt 交互，不应连接或读取
日常使用的个人数据库。

安装开发依赖并运行：

```bash
python -m pip install -r requirements-dev.txt
QT_QPA_PLATFORM=offscreen pytest
```

当前自动化范围包括：

- JSON、文本清理和加解密纯函数。
- SQLite CRUD、旧库迁移、图片 payload 和敏感内容落盘。
- 历史去重、排序、上限裁剪和置顶保护。
- Repository/Service 注入、类型化设置和 MFA 生命周期。
- 敏感内容详情保护及精简模式键盘交互。

以下依赖真实系统剪贴板和 macOS 权限的链路仍需手工验证：

1. 文本、图片、文件、URL 均能被捕获和恢复。
2. 重复内容不会新增副本，且顺序正确更新。
3. 超过最大记录数时，置顶项不会被优先清理。
4. 普通模式和精简模式的搜索、复制、粘贴一致。
5. 收藏新增、改名、搜索和删除正常。
6. 文本拖拽比较正常，图片比较会被拒绝并给出提示。
7. JSON、进制、时间戳、编码和地址转换正常。
8. 敏感词命中后记录仍正常落盘，但不会出现在候选列表或详情/转换面板，悬浮提示行为符合设置。
9. 2FA 在 30 秒边界正确刷新。
10. 隐藏窗口后仍能捕获剪贴板，全局快捷键可以再次唤起。

后续优先补充的自动化测试范围：

- `src/ui/calculator.py` 中 Base58Check、地址和编码转换的纯函数测试。
- `src/core/clipboard/image_payload.py` 的图片编解码测试。
- `ClipboardManager` 使用假的 clipboard 测试 MIME 识别、图片重试和轮询签名。

## 10. macOS 打包

激活虚拟环境后执行：

```bash
python setup.py py2app
```

预期产物位于：

```text
dist/DevBox.app
```

本地安装：

```bash
cp -R dist/DevBox.app /Applications/
```

然后可以运行：

```bash
./start.sh
```

当前打包配置：

- Bundle Name：`DevBox`
- Bundle Identifier：`com.airyxiang`
- Version：`1.0.0`
- 图标：`../assets/images/logo.png`
- 最低 macOS 版本：`10.10`

发布前需人工确认：

- 应用能够在一台没有源码和虚拟环境的机器上启动。
- PyQt6、pynput、pyotp 和图片处理代码均已被正确打包。
- 全局快捷键权限提示正确。
- 数据库和日志写入用户目录，而不是 `.app` 包内部。
- 签名、公证和版本号符合实际发布方式。

## 11. 变更约束

修改核心行为时应保持以下边界：

- 剪贴板内容只在入口处识别和规范化，后续流程使用一致的内容类型。
- 不要为了让测试通过而修改生产行为。
- 数据库变更必须兼容已有个人数据，不能只考虑新库。
- 外部网络和系统输入依赖应在测试中使用 stub 或 mock。
- 不要在日志中写入完整剪贴板内容、2FA Secret 或其他凭据。
- 新增工具优先围绕“消费当前剪贴板并把结果写回剪贴板”的闭环，避免主界面退化成无边界的工具集合。
