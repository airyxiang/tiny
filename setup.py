from setuptools import setup

setup(
    app=['main.py'],
    options={
        'py2app': {
            'plist': 'Info.plist',
        }
    },
    setup_requires=['py2app'],
)