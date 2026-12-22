"""Headless command-line entry point for local file transcription."""
import argparse
from pathlib import Path
import sys
from time import perf_counter

from .app import application_version
from .file_outputs import FORMATS, output_targets, write_outputs


def positive_int(value):
    number = int(value)
    if number < 1:
        raise argparse.ArgumentTypeError("beam size must be a positive integer")
    return number


def parser():
    root = argparse.ArgumentParser(prog="whisperdesk", description="Transcribe audio files locally with WhisperDesk.")
    root.add_argument("--version", action="version", version=f"WhisperDesk {application_version()}")
    transcribe = root.add_subparsers(dest="command", required=True).add_parser(
        "transcribe", help="Transcribe an audio file", description="Transcribe an audio file with word timestamps.")
    transcribe.add_argument("audio", type=Path, help="Input audio file")
    transcribe.add_argument("--language", default="auto", type=str.lower, help="Whisper language code, e.g. en (default: auto)")
    transcribe.add_argument("--device", choices=("auto", "cuda", "cpu"), default="auto",
                            help="Inference device (default: auto, follows setup preference)")
    transcribe.add_argument("--beam-size", type=positive_int, default=3, help="Decoder beam size (default: 3)")
    transcribe.add_argument("--output-format", choices=(*FORMATS, "all"), default="json", help="Output format (default: json)")
    transcribe.add_argument("--output-dir", type=Path, help="Destination directory (default: beside the input file)")
    return root


def report(message):
    print(message, file=sys.stderr, flush=True)


def transcribe(args, started):
    def elapsed():
        return f"{perf_counter() - started:.1f}s elapsed"

    try:
        if not args.audio.is_file():
            raise ValueError(f"Input is not a readable audio file: {args.audio}")
        targets = output_targets(args.audio, args.output_dir or args.audio.parent, args.output_format)
    except (OSError, ValueError) as exc:
        report(f"Error: {exc}")
        return 3

    from .config import Config
    from .engine import WhisperEngine
    from .installation import SetupRepairRequired

    language = None if args.language == "auto" else args.language
    engine = WhisperEngine(Config(device=args.device, language=language))
    report(f"Decoding {args.audio.name} ...")
    try:
        audio = engine.decode_file(args.audio)
        if not audio.size:
            raise ValueError("The file contains no decodable audio samples.")
    except Exception as exc:
        report(f"Could not decode {args.audio.name}. Check that the file contains supported, readable audio. {exc}")
        return 3

    report(f"Loading Whisper Large-v3 Turbo ({elapsed()}) ...")
    try:
        device, notice = engine.load()
        if notice:
            report(notice)
        report(f"Transcribing on {device.upper()} ({elapsed()}) ...")
        segments, info = engine.transcribe_file_audio(audio, beam_size=args.beam_size)
        result = dict(schema_version=1, source=args.audio.name, model=engine.config.model,
                      language=info.language if info.duration_after_vad or language else None,
                      device=device, duration=float(info.duration),
                      text="", segments=[], words=[])
        last_report = started
        for segment in segments:
            end = float(segment.end)
            result["segments"].append(dict(start=float(segment.start), end=end, text=segment.text))
            result["words"].extend(dict(start=float(word.start), end=float(word.end), word=word.word,
                                        probability=float(word.probability)) for word in segment.words or ())
            if perf_counter() - last_report >= 2:
                report(f"Processed through {end:.1f}/{info.duration:.1f}s of audio ({elapsed()})")
                last_report = perf_counter()
        result["text"] = "".join(segment["text"] for segment in result["segments"]).strip()
    except SetupRepairRequired as exc:
        report(str(exc))
        return 4
    except ValueError as exc:
        report(f"Transcription failed: {exc}")
        return 4
    except Exception as exc:
        hint = "Try --device cpu or repair the GPU libraries with the installer." if engine.device == "cuda" else "Check available memory and run the installer to repair missing model files."
        report(f"Transcription failed: {exc}. {hint}")
        return 4

    try:
        write_outputs(targets, result)
    except (OSError, ValueError) as exc:
        report(f"Could not write the transcript. Check the output directory, permissions and free disk space. {exc}")
        return 3
    report(f"Finished {info.duration:.1f}s of audio on {device.upper()} ({elapsed()}).")
    for path in targets.values():
        print(path)
    return 0


def main(argv=None):
    if argv is None:
        for stream in (sys.stdout, sys.stderr):
            if hasattr(stream, "reconfigure") and not stream.isatty():
                stream.reconfigure(encoding="utf-8", errors="backslashreplace")
    started = perf_counter()
    try:
        return transcribe(parser().parse_args(argv), started)
    except KeyboardInterrupt:
        report(f"Cancelled ({perf_counter() - started:.1f}s elapsed).")
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
