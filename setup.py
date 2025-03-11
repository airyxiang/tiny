from setuptools import setup

APP = ['main.py']
DATA_FILES = []
OPTIONS = {
    'argv_emulation': False,  # 修改为 False
    'packages': ['PyQt6', 'keyboard', 'pyotp'],
    'excludes': ['typing_extensions'],
    'plist': {
        'CFBundleName': 'Command',
        'CFBundleDisplayName': 'Command',
        'CFBundleGetInfoString': "Command Clipboard Manager",
        'CFBundleIdentifier': "com.lanyu.command",
        'CFBundleVersion': "1.0.0",
        'CFBundleShortVersionString': "1.0.0",
        'NSHighResolutionCapable': True,
        'LSBackgroundOnly': False,  # 添加这行，允许显示GUI
        'LSMinimumSystemVersion': '10.10',  # 添加最低系统要求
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