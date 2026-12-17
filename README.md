# Tiny

Tiny 是一只可爱的小狗，帮你管理 macOS 剪贴板和开发工具面板。当前维护 Swift 版，构建和测试见 [Swift 指南](swift/README.md)。旧版 Python 仅保留作历史参考，数据不会与 Tiny 同步。

在 macOS 菜单栏点击 Tiny 图标，选择「关于 Tiny」查看运行路径。设置页也显示版本、打包时间和 Git 短哈希。打包时 Swift 目录有未提交的修改会显示 `+dirty`。

## 导出密钥和备份数据

1. 打开「设置 → 安全 → 数据库密钥与备份 → 备份密钥」。需要换机后继续生成验证码时，勾选「包含 MFA 密钥」。默认只导出数据库密钥。
2. 输入并确认独立的备份密码（至少 12 个字符），点击「保存新备份…」，选择新文件并完成系统验证。将密码与 `.tinykey` 分开保管。Tiny 使用本机钥匙串，不通过 iCloud 同步密钥。
3. 从菜单栏退出 Tiny，在 Finder 按 ⇧⌘G 前往 `~/Library/Application Support/Tiny/`，复制 `tiny.db` 到受保护的备份位置。若仍有日志文件，先确认应用已正常关闭，参考 [离线备份说明](swift/README.md#database-key-recovery)。
4. 给数据库和密钥备份标注同一日期，分开存放。数据变化后更新数据库副本，增删 MFA 账户或更换密钥后重新备份两者。`.tinykey` 不包含历史、图片或收藏。

## 恢复

- **新 Mac** 先将备份的 `tiny.db` 放入上述目录，再首次启动 Tiny。缺少密钥时按提示输入密码、选择配套的 `.tinykey` 并完成系统验证。若目标已有数据库或不同密钥，先保留现场，避免覆盖。
- **已有数据库能打开** 在同一设置页选「恢复密钥」，输入密码，点击「选择备份并恢复…」。恢复 MFA 需要含密钥且账户标识匹配的备份。账户列表不匹配时，可在启动恢复时取消 MFA，仅恢复数据库密钥。
- **核验** 检查历史、图片、收藏、设置和 MFA 验证码。确认无误前保留原备份。若本机钥匙串已丢失，仅凭数据库无法找回密钥，仅凭普通密钥备份也无法恢复 MFA。

## Documentation

- [Architecture and source layout](docs/architecture.md)
- [Features and build requirements](docs/requirements.md)
- [Python development guide](docs/development-guide.md)
- [Design plans](docs/plans/)
