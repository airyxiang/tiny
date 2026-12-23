# Tiny

**Tiny is a cute little pup that fetches things right back from your clipboard and helps manage your macOS developer tools panel.**

Currently, the **Swift** version is actively maintained. For build and testing instructions, please refer to the [Swift Guide](#swift-guide). The legacy Python version is kept strictly for historical reference, and its data does **not** sync with Tiny.

---

## Build & Runtime Info

Click the **Tiny** icon in the macOS menu bar and select **About Tiny** to view the current executable path.

You can also find the following details in **Settings**:
- Version number
- Build timestamp
- Git short hash

> **Note:** If the `Swift` directory contains uncommitted changes at build time, the version info will display a `+dirty` suffix.

---

## Exporting Keys & Backing Up Data

### 1. Back Up Encryption Keys
1. Open **Settings → Security → Database Key & Backup → Back Up Key** (设置 → 安全 → 数据库密钥与备份 → 备份密钥).
2. If you need to keep generating 2FA codes after switching Macs, check **Include MFA keys**. By default, only the database key is exported.
3. Enter and confirm a standalone backup password (at least **12 characters**).
4. Click **Save New Backup…**, choose a new file location, and complete system authentication.
5. Store your password and the `.tinykey` file **separately**.

> **Important:** Tiny uses the local macOS Keychain and does **not** sync keys via iCloud.

### 2. Back Up the Database
1. Quit Tiny completely from the macOS menu bar.
2. In Finder, press `⇧⌘G` and navigate to:
   ```text
   ~/Library/Application Support/Tiny/

## Documentation

- [Architecture and source layout](docs/architecture.md)
- [Features and build requirements](docs/requirements.md)
- [Python development guide](docs/development-guide.md)
- [Design plans](docs/plans/)
