from setuptools import setup, find_packages

setup(
    name="clipboard-manager",
    version="0.1",
    packages=find_packages(),
    install_requires=[
        'PyQt6>=6.4.0',
    ],
    entry_points={
        'console_scripts': [
            'clipboard-manager=core.main:main',
        ],
    },
)
