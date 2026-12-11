#!/usr/bin/env python3
"""Local dictation pipeline: Whisper word alignment + Spanish sentence split v2.

This is a thin, non-interactive wrapper around the copied OpenAI Whisper
transcription logic and audio_sentence_splitter_v2.  It never performs network
requests itself (Whisper model files may be downloaded by Whisper on first use).
Progress is emitted as one JSON object per line on stdout so a GUI can show the
current stage without parsing human-oriented output.

Output shape (written atomically to --output):

{
  "schema_version": 2,
  "source": "...",
  "language": "es",
  "language_probability": null,
  "model": "small",
  "sentences": [
    {"index": 1, "script_id": "s001", "text": "...", "start": 0.0,
     "end": 1.2, "units": [{"id": "s001w001", "text": " Hola", ...}]}
  ]
}

Word/fragment IDs are stable within one run and are the only identifiers
accepted from optional cloud review.  Timestamps always come from local ASR.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import subprocess
import sys
import traceback
from pathlib import Path
from types import SimpleNamespace
from typing import Any, Iterable

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import audio_sentence_splitter as v1  # noqa: E402
import audio_sentence_splitter_v2 as v2  # noqa: E402


def emit(stage: str, message: str, progress: float | None = None,
         **extra: Any) -> None:
    payload: dict[str, Any] = {"stage": stage, "message": message}
    if progress is not None:
        payload["progress"] = max(0.0, min(1.0, float(progress)))
    payload.update(extra)
    print(json.dumps(payload, ensure_ascii=False), flush=True)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--audio", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--model", default="small")
    parser.add_argument("--language", default="es")
    parser.add_argument("--device", default="cpu", choices=("auto", "cpu", "cuda"))
    parser.add_argument("--model-dir", type=Path, default=None,
                        help="Optional Whisper model download/cache root")
    return parser.parse_args(argv)


def finite_time(value: Any) -> float | None:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) and number >= 0 else None


def load_whisper():
    try:
        import whisper  # noqa: F401
    except ImportError:
        try:
            import faster_whisper  # noqa: F401
        except ImportError:
            raise RuntimeError(
                "Falta openai-whisper. Ejecuta este script con un Python que tenga Whisper instalado."
            )
        return "faster"
    return "openai"


def transcribe_with_openai(audio: Path, args: argparse.Namespace) -> tuple[list[Any], str, float | None]:
    import whisper

    emit("loading_model", f"Cargando el modelo local Whisper {args.model}…", 0.03)
    model = whisper.load_model(
        args.model,
        device=args.device,
        download_root=str(args.model_dir) if args.model_dir else None,
    )
    emit("transcribing", "Transcribiendo y alineando palabras en este Mac…", 0.12)
    result = model.transcribe(
        str(audio),
        language=args.language,
        word_timestamps=True,
        condition_on_previous_text=True,
        fp16=(args.device == "cuda"),
        initial_prompt="Transcripción en español con puntuación correcta.",
    )
    raw_segments = result.get("segments") or []
    segments: list[Any] = []
    for segment in raw_segments:
        words = []
        for word in segment.get("words", []) or []:
            start = finite_time(word.get("start"))
            end = finite_time(word.get("end"))
            token = word.get("word")
            if start is None or end is None or end <= start or not isinstance(token, str) or not token.strip():
                continue
            words.append(SimpleNamespace(start=start, end=end, word=token))
        try:
            seg_start = float(segment["start"])
            seg_end = float(segment["end"])
        except (KeyError, TypeError, ValueError):
            continue
        if not math.isfinite(seg_start) or not math.isfinite(seg_end) or seg_end <= seg_start:
            continue
        segments.append(SimpleNamespace(
            start=max(0.0, seg_start), end=seg_end,
            text=str(segment.get("text", "")), words=words,
        ))
    language = result.get("language") or args.language
    return segments, language, None


def transcribe_with_faster(audio: Path, args: argparse.Namespace) -> tuple[list[Any], str, float | None]:
    """Fallback for machines that only have faster-whisper installed."""
    from faster_whisper import WhisperModel

    emit("loading_model", f"Cargando el modelo local faster-whisper {args.model}…", 0.03)
    device = "cuda" if args.device == "cuda" else "cpu"
    model = WhisperModel(args.model, device=device, compute_type="int8")
    emit("transcribing", "Transcribiendo y alineando palabras en este Mac…", 0.12)
    iterator, info = model.transcribe(
        str(audio), language=args.language, word_timestamps=True,
        vad_filter=True, condition_on_previous_text=True,
        initial_prompt=(
            "Transcripción en español con puntuación correcta."
            if args.language == "es" else None
        ),
    )
    segments: list[Any] = []
    for segment in iterator:
        words = []
        for word in getattr(segment, "words", None) or []:
            start, end = finite_time(word.start), finite_time(word.end)
            if start is None or end is None or end <= start or not word.word.strip():
                continue
            words.append(SimpleNamespace(start=start, end=end, word=word.word))
        segments.append(SimpleNamespace(
            start=max(0.0, float(segment.start)), end=float(segment.end),
            text=str(segment.text), words=words,
        ))
    return segments, info.language or args.language, getattr(info, "language_probability", None)


def flatten_words(segments: Iterable[Any]) -> list[dict[str, float | str]]:
    words: list[dict[str, float | str]] = []
    for segment in segments:
        for word in segment.words or []:
            start, end = finite_time(word.start), finite_time(word.end)
            if start is None or end is None or end <= start or not word.word.strip():
                continue
            words.append({"start": start, "end": end, "text": word.word})
    words.sort(key=lambda item: (float(item["start"]), float(item["end"])))
    return words


def _build_word_units(
    word_items: list[dict[str, Any]],
    sentence_index: int,
) -> list[dict[str, Any]]:
    return [
        {
            "id": f"s{sentence_index:03d}w{word_index:03d}",
            "text": str(word["text"]),
            "start": round(float(word["start"]), 3),
            "end": round(float(word["end"]), 3),
        }
        for word_index, word in enumerate(word_items, start=1)
    ]


def units_for_group(group: dict[str, Any], words: list[dict[str, float | str]],
                    sentence_index: int) -> list[dict[str, Any]]:
    """Attach deterministic, locally-derived IDs to the ASR words.

    Prefer the exact timed words attached by the sentence splitter so boundary
    clamping cannot drop or duplicate words; fall back to time containment
    only when a group has no explicit word list.
    """
    group_words = group.get("words") or []
    valid_words = [
        w for w in group_words
        if finite_time(w.get("start")) is not None
        and finite_time(w.get("end")) is not None
        and float(w["end"]) >= float(w["start"])
        and str(w.get("text", "")).strip()
    ]
    if valid_words:
        return _build_word_units(valid_words, sentence_index)

    group_start = float(group["start"])
    group_end = float(group["end"])
    contained = [
        w for w in words
        if float(w["start"]) >= group_start - 0.002
        and float(w["end"]) <= group_end + 0.002
    ]
    if contained:
        return _build_word_units(contained, sentence_index)

    # A phrase-only ASR segment has no word timestamps. Keep it as one verifiable
    # fragment instead of fabricating per-word times.
    return [{
        "id": f"s{sentence_index:03d}f001",
        "text": str(group["text"]),
        "start": round(group_start, 3),
        "end": round(group_end, 3),
    }]


def run(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    audio = args.audio.expanduser().resolve()
    output = args.output.expanduser().resolve()
    if not audio.is_file():
        emit("error", f"El audio de entrada no existe: {audio}")
        return 2
    if not sys.executable:
        emit("error", "No se encontró el intérprete de Python.")
        return 2
    if shutil.which("ffmpeg") is None:
        emit("error", "No se encontró FFmpeg. Instálalo y asegúrate de que esté en PATH.")
        return 2
    output.parent.mkdir(parents=True, exist_ok=True)

    try:
        emit("preparing", "Comprobando el audio y el entorno local…", 0.01)
        backend = load_whisper()
        if backend == "openai":
            segments, language, probability = transcribe_with_openai(audio, args)
        else:
            segments, language, probability = transcribe_with_faster(audio, args)

        emit("aligning", "Organizando marcas de tiempo y orden de palabras…", 0.62)
        groups = v2.sentence_groups(segments)
        if not groups:
            emit("error", "No se detectó voz utilizable. Revisa el audio o inténtalo de nuevo.")
            return 1

        emit("splitting", f"Generando {len(groups)} fragmentos con las reglas de segmentación en español…", 0.72)
        words = flatten_words(segments)
        sentences: list[dict[str, Any]] = []
        upstream_end = 0.0
        for group in groups:
            start = max(0.0, float(group["start"]), upstream_end)
            end = float(group["end"])
            if end <= start:
                continue
            text = str(group["text"]).strip()
            if not text:
                continue
            sentence_index = len(sentences) + 1
            units = units_for_group(
                {"start": start, "end": end, "text": text, "words": group.get("words")},
                words,
                sentence_index,
            )
            sentences.append({
                "index": sentence_index,
                "script_id": f"s{sentence_index:03d}",
                "text": text,
                "start": round(start, 3),
                "end": round(end, 3),
                "units": units,
            })
            upstream_end = end

        if not sentences:
            emit("error", "La segmentación no generó fragmentos válidos.")
            return 1

        payload = {
            "schema_version": 2,
            "source": audio.name,
            "source_path": str(audio),
            "language": language,
            "language_probability": (
                round(float(probability), 4) if probability is not None else None
            ),
            "model": args.model,
            "sentences": sentences,
        }
        temporary = output.with_suffix(output.suffix + ".partial")
        temporary.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        os.replace(temporary, output)
        emit("done", f"Transcripción local completada: {len(sentences)} frases.", 1.0,
             sentence_count=len(sentences))
        return 0
    except subprocess.CalledProcessError as error:
        emit("error", f"Error de FFmpeg: {error}")
        return 1
    except KeyboardInterrupt:
        emit("error", "Procesamiento cancelado.")
        return 130
    except Exception as error:  # surface concise error to app; details to stderr only
        emit("error", f"Error del procesamiento local: {error}")
        traceback.print_exc(file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(run())
