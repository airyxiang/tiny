import os

from setuptools import setup

APP = ['main.py']
# Include the database file if it exists
DATA_FILES = []
if os.path.exists('devbox.db'):
    DATA_FILES.append(('', ['devbox.db']))

OPTIONS = {
    'argv_emulation': False,
    'packages': [
        'PyQt6',
        # 'Cocoa',  # 添加这一行
        'pyotp',
        'pynput',
        'cryptography',
        'keyring',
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
    'iconfile': 'logo.png',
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
        'LSMinimumSystemVersion': '10.10',
        'NSAppleEventsUsageDescription': '需要使用快捷键来显示应用窗口',
        'NSAccessibilityUsageDescription': '需要辅助功能权限来支持全局快捷键',
    }
}

setup(
    app=APP,
    data_files=DATA_FILES,
    options={'py2app': OPTIONS},
)
