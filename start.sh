#!/bin/bash
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
source "$DIR/venv/bin/activate"
export PYTHONPATH="$DIR:$PYTHONPATH"
python3 "$DIR/main.py"
