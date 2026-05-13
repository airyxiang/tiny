from __future__ import annotations

import faulthandler
import logging
import logging.handlers
import os
import sys
import threading
import tempfile
from dataclasses import dataclass
from typing import IO, Optional


@dataclass(frozen=True)
class AppPaths:
    instance_dir: str
    log_path: str
    fault_log_path: str


def _get_user_writable_dir(app_name: str) -> str:
    home = os.path.expanduser("~")
    if sys.platform == "darwin":
        return os.path.join(home, "Library", "Logs", app_name)
    if sys.platform.startswith("win"):
        base = os.environ.get("APPDATA") or home
        return os.path.join(base, app_name, "logs")
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local", "state")
    return os.path.join(base, app_name)


def get_app_paths(app_name: str = "clip-panel") -> AppPaths:
    instance_dir = _get_user_writable_dir(app_name)
    try:
        os.makedirs(instance_dir, exist_ok=True)
    except OSError:
        instance_dir = os.path.join(tempfile.gettempdir(), app_name)
        os.makedirs(instance_dir, exist_ok=True)

    return AppPaths(
        instance_dir=instance_dir,
        log_path=os.path.join(instance_dir, f"{app_name}.log"),
        fault_log_path=os.path.join(instance_dir, f"{app_name}.fault.log"),
    )


def _build_rotating_file_handler(log_path: str) -> logging.Handler:
    handler = logging.handlers.RotatingFileHandler(
        log_path,
        maxBytes=5 * 1024 * 1024,
        backupCount=3,
        encoding="utf-8",
    )
    formatter = logging.Formatter(
        fmt="%(asctime)s %(levelname)s %(name)s: %(message)s",
        datefmt="%Y-%m-%d %H:%M:%S",
    )
    handler.setFormatter(formatter)
    return handler


def configure_logging(log_path: str, level: int = logging.INFO) -> None:
    root = logging.getLogger()
    root.setLevel(level)

    try:
        file_handler = _build_rotating_file_handler(log_path)
    except OSError:
        file_handler = None
    stream_handler = logging.StreamHandler()
    if file_handler is not None:
        stream_handler.setFormatter(file_handler.formatter)

    root.handlers.clear()
    if file_handler is not None:
        root.addHandler(file_handler)
    root.addHandler(stream_handler)


def install_crash_handlers(fault_log_path: str) -> Optional[IO[str]]:
    fault_file: Optional[IO[str]] = None
    candidate_paths = [
        fault_log_path,
        os.path.join(tempfile.gettempdir(), os.path.basename(fault_log_path)),
    ]
    for candidate in candidate_paths:
        try:
            parent_dir = os.path.dirname(candidate)
            if parent_dir:
                os.makedirs(parent_dir, exist_ok=True)
            fault_file = open(candidate, "a", encoding="utf-8")
            break
        except OSError:
            continue

    try:
        if fault_file is not None:
            faulthandler.enable(file=fault_file, all_threads=True)
        else:
            faulthandler.enable(all_threads=True)
    except OSError:
        pass

    def excepthook(exc_type, exc, traceback) -> None:
        logging.critical(
            "Unhandled exception",
            exc_info=(exc_type, exc, traceback),
        )

    sys.excepthook = excepthook

    def threading_excepthook(args: threading.ExceptHookArgs) -> None:
        logging.critical(
            "Unhandled exception in thread %s",
            args.thread.name,
            exc_info=(args.exc_type, args.exc_value, args.exc_traceback),
        )

    threading.excepthook = threading_excepthook

    def unraisablehook(args) -> None:
        logging.critical(
            "Unraisable exception",
            exc_info=(args.exc_type, args.exc_value, args.exc_traceback),
        )

    sys.unraisablehook = unraisablehook
    return fault_file


def install_qt_message_handler() -> None:
    try:
        from PyQt6.QtCore import QtMsgType, qInstallMessageHandler
    except Exception:
        return

    def handler(msg_type, context, message) -> None:
        try:
            category = getattr(context, "category", "") if context is not None else ""
            location = ""
            if context is not None and getattr(context, "file", None) and getattr(
                context, "line", None
            ):
                location = f"{context.file}:{context.line}"

            prefix = "Qt"
            if category:
                prefix = f"{prefix}({category})"
            if location:
                prefix = f"{prefix} {location}"

            text = f"{prefix}: {message}"

            msg_enum = getattr(QtMsgType, "QtMsgType", QtMsgType)
            fatal = getattr(msg_enum, "QtFatalMsg", None)
            critical = getattr(msg_enum, "QtCriticalMsg", None)
            warning = getattr(msg_enum, "QtWarningMsg", None)

            if fatal is not None and msg_type == fatal:
                logging.critical(text)
            elif critical is not None and msg_type == critical:
                logging.error(text)
            elif warning is not None and msg_type == warning:
                logging.warning(text)
            else:
                logging.info(text)
        except Exception:
            # Never raise inside Qt's message handler.
            logging.exception("Qt message handler failed")

    qInstallMessageHandler(handler)
