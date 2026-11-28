"""Adapter for the bundled Apple Translation Swift helper."""

import hashlib
import json
import os
import platform
import subprocess
import sys
import tempfile
import threading
import time
from dataclasses import dataclass
from pathlib import Path


class TranslationUnavailableError(RuntimeError):
    """Raised when the native translation helper cannot be prepared."""


@dataclass(frozen=True)
class TranslationResult:
    status: str
    text: str
    error: str


class AppleTranslationService:
    _build_lock = threading.Lock()

    def __init__(self, helper_path: Path | None = None):
        self._explicit_helper_path = helper_path

    def translate(
        self,
        *,
        text: str,
        source_language: str,
        target_language: str,
        request_id: int,
        cancel_event: threading.Event,
        timeout_seconds: float = 180.0,
    ) -> TranslationResult:
        helper = self._resolve_helper()
        request = {
            "requestId": request_id,
            "operation": "translate",
            "sourceLanguage": source_language,
            "targetLanguage": target_language,
            "text": text,
        }
        process = subprocess.Popen(
            [str(helper)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        assert process.stdin is not None
        process.stdin.write(json.dumps(request, ensure_ascii=False).encode("utf-8"))
        process.stdin.close()

        started_at = time.monotonic()
        while process.poll() is None:
            if cancel_event.wait(0.05):
                process.terminate()
                try:
                    process.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    process.kill()
                return TranslationResult("cancelled", "", "")
            if time.monotonic() - started_at > timeout_seconds:
                process.terminate()
                raise TimeoutError("Apple Translation timed out")

        assert process.stdout is not None
        assert process.stderr is not None
        stdout = process.stdout.read().decode("utf-8", errors="replace").strip()
        stderr = process.stderr.read().decode("utf-8", errors="replace").strip()
        if not stdout:
            raise RuntimeError(stderr or "Apple Translation returned no response")

        try:
            payload = json.loads(stdout.splitlines()[-1])
        except json.JSONDecodeError as exc:
            raise RuntimeError("Apple Translation returned invalid JSON") from exc
        if payload.get("requestId") != request_id:
            raise RuntimeError("Apple Translation returned a mismatched request id")

        return TranslationResult(
            status=str(payload.get("status") or "error"),
            text=str(payload.get("text") or ""),
            error=str(payload.get("error") or stderr or ""),
        )

    def _resolve_helper(self) -> Path:
        if self._explicit_helper_path is not None:
            if self._explicit_helper_path.is_file():
                return self._explicit_helper_path
            raise TranslationUnavailableError(
                f"Translation helper not found: {self._explicit_helper_path}"
            )

        configured = os.environ.get("CLIP_PANEL_TRANSLATION_HELPER")
        if configured:
            helper = Path(configured).expanduser()
            if helper.is_file():
                return helper
            raise TranslationUnavailableError(
                f"Translation helper not found: {helper}"
            )

        if getattr(sys, "frozen", False):
            helper = (
                Path(sys.executable).resolve().parents[1]
                / "Resources"
                / "native"
                / "devbox-translation-helper"
            )
            if helper.is_file():
                return helper
            raise TranslationUnavailableError(
                "The bundled Apple Translation helper is missing"
            )

        return self._build_development_helper()

    @staticmethod
    def _build_development_helper() -> Path:
        source = (
            Path(__file__).resolve().parents[2]
            / "native"
            / "translation_helper.swift"
        )
        if not source.is_file():
            raise TranslationUnavailableError(
                "Apple Translation helper source is missing"
            )

        with AppleTranslationService._build_lock:
            source_digest = hashlib.sha256(source.read_bytes()).hexdigest()[:12]
            output_dir = Path(tempfile.gettempdir()) / "devbox-native"
            output_dir.mkdir(parents=True, exist_ok=True)
            output = output_dir / f"devbox-translation-helper-{source_digest}"
            if output.is_file():
                return output

            architecture = platform.machine()
            if architecture not in {"arm64", "x86_64"}:
                raise TranslationUnavailableError(
                    f"Unsupported Mac architecture: {architecture}"
                )
            module_cache = output_dir / "swift-module-cache"
            command = [
                "xcrun",
                "swiftc",
                "-module-cache-path",
                str(module_cache),
                "-parse-as-library",
                "-target",
                f"{architecture}-apple-macos15.0",
                str(source),
                "-o",
                str(output),
            ]
            try:
                subprocess.run(
                    command,
                    check=True,
                    capture_output=True,
                    text=True,
                )
            except (OSError, subprocess.CalledProcessError) as exc:
                detail = getattr(exc, "stderr", "") or str(exc)
                raise TranslationUnavailableError(
                    f"Failed to build Apple Translation helper: {detail.strip()}"
                ) from exc
            return output
