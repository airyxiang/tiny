# Tiny for macOS

Tiny is the Swift version of the DevBox clipboard panel. Its executable is
`Tiny` and its bundle identifier is `com.airyxiang.tiny`. The Swift module
and test target retain the names `DevBox` and `DevBoxTests`.

## Source layout

Start with [DevBoxApp.swift](Sources/DevBox/App/DevBoxApp.swift) for application startup
and [MainView.swift](Sources/DevBox/App/MainView.swift) for the panel layout.
The folders below belong to the same DevBox target.

| Folder | What belongs here |
| --- | --- |
| [App](Sources/DevBox/App/) | Startup, main layout, shared state and its feature extensions |
| [Features](Sources/DevBox/Features/) | Views, state and logic used by a single feature |
| [Models](Sources/DevBox/Models/) | Data types shared across features |
| [Persistence](Sources/DevBox/Persistence/) | SQLite access and storage adapters |
| [Platform](Sources/DevBox/Platform/) | macOS windows, global shortcuts, clipboard monitoring and external apps |
| [Services](Sources/DevBox/Services/) | OCR, translation and encryption compatibility |
| [Shared](Sources/DevBox/Shared/) | Reusable views, styles and utility functions |

For example, [LanguageTools](Sources/DevBox/Features/LanguageTools/) contains the
translation and OCR panel and its model. Its database adapter lives in
[Persistence](Sources/DevBox/Persistence/DatabaseImageTextStore.swift).
Find the corresponding tests in [Features/LanguageTools](Tests/DevBoxTests/Features/LanguageTools/).

## Build

```sh
cd swift
swift test
./build_app.sh
open Tiny.app
```

The build script signs `Tiny.app` with Apple Development and verifies the signature.
Set `TINY_SIGN_IDENTITY` to a specific signing identity if needed. CI explicitly uses
`TINY_SIGN_IDENTITY=-` for ad-hoc build checks. Use a consistent signing identity
for personal builds. Set `TINY_BUILD_DIR` to stage a build outside this directory.
The script generates `Tiny.icns` from the upper-right dog in [tiny_logo.png](Resources/tiny_logo.png).
The menu bar uses the same artwork at 20 pt. The script does not install the app.

## Running build and local data

Open About Tiny in the macOS menu bar to check the running bundle path.
Settings shows the same version, packaging time and Git revision. The build
script marks uncommitted Swift directory changes with `+dirty`. A direct
SwiftPM run falls back to the executable modification time.

Startup removes OCR entries without a matching history or favorite image.
Deleting the last reference also removes its OCR result. Old backups retain
their original contents. External editing sends the text to an untitled
SubEthaEdit document via Apple events. Allow Automation when prompted.
Tiny creates no editor file. SubEthaEdit can still autosave documents.

## Encrypted database

Tiny requires macOS 15 or later and embeds SQLCipher 4.22.0. It uses
`~/Library/Application Support/Tiny/tiny.db`. The 256-bit database key lives
in the `com.airyxiang.tiny` Keychain service under `database-key-v1`.
The database protects images, OCR, settings and MFA account metadata. Each
MFA seed has a separate local login Keychain entry under `com.airyxiang.tiny.mfa`.
Migration verifies each seed and code before clearing the original seed fields
in one transaction. Older rollback copies can still contain seeds.

Tiny requires device-owner authentication to open a five-minute MFA session.
Manual lock, sleep, screen lock and user switching end the session. The app
reads a seed on demand and caches only the current one-time code. This is an
application-level gate, separate from the login Keychain's access controls.

Quit the previous app before upgrading. On first launch, Tiny reads the six
tables from `~/Library/Application Support/DevBox/devbox.db` in one read-only
snapshot. It decrypts old Fernet fields, checks the encrypted staging database,
compares the row counts and logical contents, keeps an encrypted
`migration-backup.db` in the Tiny directory and publishes `tiny.db`.
The signed executable accepts `--migrate-and-verify` for the same operation
without starting clipboard monitoring. Running it again checks the current
database. Explicit database paths and data directories skip legacy import.

The original database and legacy keys stay in place for rollback. Protect these
files separately because they retain the old storage format. Older apps still
write there. Changes made in either version after migration do not synchronize.
Before any rollback, quit Tiny and preserve the current encrypted database and
its matching key backup. The migration snapshot only contains data from cutover.

## Database key recovery

1. Open Settings → Security → Database key and backup → Back up key.
   The default version 2 export contains the database key. Select Include MFA
   secrets for a version 3 export containing the key and MFA seeds. Tiny uses
   local Keychain entries without iCloud sync. A legacy version 1 export only
   covers old field encryption.
2. Enter and confirm a unique passphrase (12+ characters, up to 1024 UTF-8
   bytes). Choose Save new backup, select a new `.tinykey` file and complete
   macOS authentication. Keep the passphrase separate.
3. Quit Tiny from the menu bar. Copy `~/Library/Application Support/Tiny/tiny.db`
   to protected storage. If a WAL or rollback journal remains, preserve the
   whole set together and check for another writer before relying on a
   single-file copy. Never discard the journals manually. Label the database
   and key backups as a pair and store them separately. Refresh the database
   regularly and both files after MFA changes.
4. On a new Mac, restore the database to the same directory **before first
   launch**. Preserve any existing database first. If the key is missing,
   enter the backup passphrase, choose the matching file and authenticate.
   Tiny verifies the key against the database before installation and refuses
   to overwrite a different key.
5. MFA recovery requires matching account IDs. If they differ, deselect MFA
   at startup to recover the database alone. With Tiny open, use Restore key
   in the same settings panel, enter the passphrase and choose a matching
   version 3 backup to recover seeds. A version 2 file cannot restore seeds.
6. Check history, images, favorites, settings and MFA codes before retiring
   any previous copy. A key file alone contains no clipboard data.

Run `swift test --filter MFASecurityTests` for an offline restore drill with
synthetic data and isolated key stores. It also covers wrong passwords,
damaged backups, conflicting keys and stale account lists.
