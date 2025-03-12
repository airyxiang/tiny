from setuptools import setup
import os

APP = ['main.py']
# Include the database file if it exists
DATA_FILES = []
if os.path.exists('command.db'):
    DATA_FILES.append(('', ['command.db']))

OPTIONS = {
    'argv_emulation': False,
    'packages': [
        'PyQt6', 
        'keyboard', 
        'pyotp',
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
    # 'iconfile': 'icon.icns',  # 如果有图标文件的话
    'plist': {
        'CFBundleName': 'Command',
        'CFBundleDisplayName': 'Command',
        'CFBundleGetInfoString': "Command Clipboard Manager",
        'CFBundleIdentifier': "com.lanyu.command",
        'CFBundleVersion': "1.0.0",
        'CFBundleShortVersionString': "1.0.0",
        'NSHighResolutionCapable': True,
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
    setup_requires=['py2app'],
)