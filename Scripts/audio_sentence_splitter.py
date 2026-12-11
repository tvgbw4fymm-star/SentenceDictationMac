#!/usr/bin/env python3
"""Transcribe an audio file and export one audio clip per sentence."""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from types import SimpleNamespace
from pathlib import Path
from typing import Any


END_MARKS = (".", "?", "!", "。", "？", "！", "…")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Transcribe audio locally and split it into sentence clips."
    )
    parser.add_argument("audio", type=Path, help="Input audio or video file")
    parser.add_argument("-o", "--output", type=Path, help="Output directory")
    parser.add_argument(
        "--model", default="small", help="faster-whisper model (default: small)"
    )
    parser.add_argument(
        "--language", help="Language code, e.g. es, en, zh; auto-detect if omitted"
    )
    parser.add_argument(
        "--device", choices=("auto", "cpu", "cuda"), default="auto"
    )
    parser.add_argument(
        "--compute-type", default="int8", help="faster-whisper compute type"
    )
    parser.add_argument(
        "--padding", type=float, default=0.12,
        help="Seconds added around each sentence clip (default: 0.12)",
    )
    return parser.parse_args()


def is_sentence_end(text: str) -> bool:
    return bool(text.rstrip().endswith(END_MARKS))


def sentence_groups(segments: Any) -> list[dict[str, Any]]:
    """Group timed words by punctuation, retaining segment times as a fallback."""
    groups: list[dict[str, Any]] = []
    words: list[Any] = []
    fallback_start: float | None = None
    fallback_end: float | None = None

    def flush() -> None:
        nonlocal words, fallback_start, fallback_end
        if words:
            text = "".join(word.word for word in words).strip()
            start, end = float(words[0].start), float(words[-1].end)
        else:
            text, start, end = "", fallback_start, fallback_end
        if text and start is not None and end is not None and end > start:
            groups.append({"text": text, "start": start, "end": end})
        words, fallback_start, fallback_end = [], None, None

    for segment in segments:
        fallback_start = segment.start if fallback_start is None else fallback_start
        fallback_end = segment.end
        if segment.words:
            for word in segment.words:
                words.append(word)
                if is_sentence_end(word.word):
                    flush()
        else:
            # Some models may not return word timestamps. Keep their timed phrase
            # as one clip rather than inventing false sentence boundaries.
            if fallback_start is not None and fallback_end is not None:
                text = segment.text.strip()
                if text:
                    groups.append({"text": text, "start": fallback_start, "end": fallback_end})
            fallback_start = fallback_end = None

    flush()
    return groups


def export_clip(source: Path, target: Path, start: float, end: float, padding: float) -> None:
    clip_start = max(0.0, start - padding)
    clip_end = max(clip_start + 0.05, end + padding)
    command = [
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
        "-ss", f"{clip_start:.3f}", "-i", str(source),
        "-t", f"{clip_end - clip_start:.3f}", "-vn",
        "-ac", "1", "-ar", "24000", str(target),
    ]
    subprocess.run(command, check=True, capture_output=True, text=True)


def main() -> int:
    args = parse_args()
    source = args.audio.expanduser().resolve()
    if not source.is_file():
        print(f"Input file not found: {source}", file=sys.stderr)
        return 2
    if shutil.which("ffmpeg") is None:
        print("ffmpeg is required. Install it and retry.", file=sys.stderr)
        return 2

    output = (args.output or source.with_name(f"{source.stem}_sentences")).expanduser()
    output.mkdir(parents=True, exist_ok=True)

    device = args.device
    if device == "auto":
        device = "cuda" if shutil.which("nvidia-smi") else "cpu"

    try:
        from faster_whisper import WhisperModel
    except ImportError:
        WhisperModel = None

    if WhisperModel is not None:
        print(f"Loading faster-whisper {args.model} model on {device}…")
        model = WhisperModel(args.model, device=device, compute_type=args.compute_type)
        print("Transcribing and aligning words…")
        segments, info = model.transcribe(
            str(source), language=args.language, word_timestamps=True,
            vad_filter=True, condition_on_previous_text=True,
        )
        segments = list(segments)
        groups = sentence_groups(segments)
        language = info.language
        language_probability = info.language_probability
    else:
        try:
            import whisper
        except ImportError:
            print("Missing dependency. Install faster-whisper or openai-whisper.", file=sys.stderr)
            return 2
        print(f"Loading Whisper {args.model} model on {device}…")
        model = whisper.load_model(args.model, device=device)
        print("Transcribing and aligning words…")
        result = model.transcribe(
            str(source), language=args.language, word_timestamps=True,
            condition_on_previous_text=True,
            fp16=(device == "cuda"),
        )
        whisper_segments = []
        for segment in result["segments"]:
            words = [SimpleNamespace(**word) for word in segment.get("words", [])]
            whisper_segments.append(SimpleNamespace(
                start=segment["start"], end=segment["end"],
                text=segment["text"], words=words,
            ))
        groups = sentence_groups(whisper_segments)
        language = result.get("language", "unknown")
        language_probability = None
    if not groups:
        print("No speech was detected.", file=sys.stderr)
        return 1

    records = []
    for index, group in enumerate(groups, start=1):
        filename = f"sentence_{index:03d}.wav"
        try:
            export_clip(source, output / filename, group["start"], group["end"], args.padding)
        except subprocess.CalledProcessError as error:
            details = error.stderr.strip() if error.stderr else str(error)
            print(f"ffmpeg could not export {filename}: {details}", file=sys.stderr)
            return 1
        records.append({
            "index": index,
            "text": group["text"],
            "start": round(group["start"], 3),
            "end": round(group["end"], 3),
            "audio": filename,
        })

    payload = {
        "source": source.name,
        "language": language,
        "language_probability": round(language_probability, 4) if language_probability is not None else None,
        "sentences": records,
    }
    (output / "sentences.json").write_text(
        json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    (output / "transcript.txt").write_text(
        "\n".join(item["text"] for item in records) + "\n", encoding="utf-8"
    )
    print(f"Done: {len(records)} clips saved to {output.resolve()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
