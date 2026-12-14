"""Local screenshot text extraction using Apple's Vision framework."""

from dataclasses import dataclass


class OCRUnavailableError(RuntimeError):
    """Raised when the local Vision text-recognition API is unavailable."""


@dataclass(frozen=True)
class OCRResult:
    text: str
    engine: str
    engine_version: str


class AppleVisionOCRService:
    ENGINE = "apple-vision"
    ENGINE_VERSION = "recognize-text-revision-3"

    def recognize_png(self, png_bytes: bytes) -> OCRResult:
        if not png_bytes:
            raise ValueError("OCR requires non-empty PNG data")

        try:
            import Foundation
            import Vision
        except ImportError as exc:
            raise OCRUnavailableError(
                "Apple Vision Python bindings are not installed"
            ) from exc

        request = Vision.VNRecognizeTextRequest.alloc().init()
        request.setRecognitionLevel_(
            Vision.VNRequestTextRecognitionLevelAccurate
        )
        request.setRecognitionLanguages_(["zh-Hans", "en-US"])
        request.setUsesLanguageCorrection_(True)

        revision = getattr(Vision, "VNRecognizeTextRequestRevision3", None)
        if revision is not None:
            request.setRevision_(revision)
        if hasattr(request, "setAutomaticallyDetectsLanguage_"):
            request.setAutomaticallyDetectsLanguage_(True)

        data = Foundation.NSData.alloc().initWithBytes_length_(
            png_bytes,
            len(png_bytes),
        )
        handler = Vision.VNImageRequestHandler.alloc().initWithData_options_(
            data,
            {},
        )
        outcome = handler.performRequests_error_([request], None)
        if isinstance(outcome, tuple):
            success, error = outcome
        else:
            success, error = outcome, None
        if not success:
            message = str(error) if error is not None else "Vision OCR failed"
            raise RuntimeError(message)

        lines = []
        for observation in request.results() or []:
            candidates = observation.topCandidates_(1)
            if not candidates:
                continue
            text = str(candidates[0].string()).strip()
            if not text:
                continue
            box = observation.boundingBox()
            lines.append((-(box.origin.y + box.size.height), box.origin.x, text))

        lines.sort(key=lambda entry: (entry[0], entry[1]))
        return OCRResult(
            text="\n".join(entry[2] for entry in lines),
            engine=self.ENGINE,
            engine_version=self.ENGINE_VERSION,
        )
