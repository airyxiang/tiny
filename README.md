# Clipboard manage tool

A lightweight clipboard management tool that supports text and image management, search, and topping functions.

## Features

- Automatically save the last unique 100 clipboard records
- Support text and image content
- support searching topping and tagging

## Requirements

- Python 3.8+
- PyQt6

## Setup

Clear cache first

```
rm build dist
```

Build mac app

```
python setup.py py2app     
```

Run app in a dev mode

```chatinput
./dev_start.sh 
```