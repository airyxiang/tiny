import os
import platform
import subprocess
import sys
from pathlib import Path

from setuptools import setup

SOURCE_DIR = Path(__file__).resolve().parent / "src"
sys.path.insert(0, str(SOURCE_DIR))
APP = ['src/main.py']
# Include the database file if it exists
DATA_FILES = []
if os.path.exists('../devbox.db'):
    DATA_FILES.append(('', ['../devbox.db']))


def build_translation_helper():
    if sys.platform != "darwin":
        return None

    source = Path("native/translation_helper.swift")
    if not source.is_file():
        raise RuntimeError("Missing Apple Translation helper source")

    architecture = platform.machine()
    if architecture not in {"arm64", "x86_64"}:
        raise RuntimeError(f"Unsupported Mac architecture: {architecture}")

    output_dir = Path("build/native")
    output_dir.mkdir(parents=True, exist_ok=True)
    output = output_dir / "devbox-translation-helper"
    subprocess.run(
        [
            "xcrun",
            "swiftc",
            "-module-cache-path",
            str(output_dir / "swift-module-cache"),
            "-parse-as-library",
            "-target",
            f"{architecture}-apple-macos15.0",
            str(source),
            "-o",
            str(output),
        ],
        check=True,
    )
    return output


translation_helper = build_translation_helper()
if translation_helper is not None:
    DATA_FILES.append(("native", [str(translation_helper)]))

OPTIONS = {
    'argv_emulation': False,
    'packages': [
        'PyQt6',
        # 'Cocoa',  # 添加这一行
        'pyotp',
        'pynput',
        'cryptography',
        'keyring',
        'Vision',
    ],
    'includes': [
        'sqlite3',
        'json',
        'datetime',
        'platform',
        'time',
        'os',
        'sys',
    ],
    'excludes': [
        'test', 
        'tkinter',
        'setuptools._vendor',
        'pkg_resources._vendor',
        'distutils',
    ],
    'strip': True,
    'optimize': 2,
    'iconfile': '../assets/images/logo.png',
    'plist': {
        'CFBundleName': 'DevBox',
        'CFBundleDisplayName': 'DevBox',
        'CFBundleGetInfoString': "Command Clipboard Manager",
        'CFBundleIdentifier': "com.airyxiang",
        'CFBundleVersion': "1.0.0",
        'CFBundleShortVersionString': "1.0.0",
        'NSHighResolutionCapable': True,
        'NSAppSleepDisabled': True,
        'LSBackgroundOnly': False,
        'LSMinimumSystemVersion': '15.0',
        'NSAppleEventsUsageDescription': '需要使用快捷键来显示应用窗口',
        'NSAccessibilityUsageDescription': '需要辅助功能权限来支持全局快捷键',
    }
}

setup(
    app=APP,
    data_files=DATA_FILES,
    options={'py2app': OPTIONS},
)
