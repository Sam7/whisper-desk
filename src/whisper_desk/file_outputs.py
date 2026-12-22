"""Serialize whole-file Whisper results as UTF-8 transcript files."""
from contextlib import ExitStack
import csv
from html import escape
import json
from pathlib import Path
from tempfile import NamedTemporaryFile


FORMATS = ("json", "srt", "vtt", "tsv", "txt")


def timestamp(seconds, separator):
    whole, millis = divmod(round(seconds * 1000), 1000)
    minutes, second = divmod(whole, 60)
    hour, minute = divmod(minutes, 60)
    return f"{hour:02}:{minute:02}:{second:02}{separator}{millis:03}"


def serialize(stream, format_name, transcript):
    if format_name == "json":
        json.dump(transcript, stream, ensure_ascii=False, allow_nan=False, indent=2)
        stream.write("\n")
    elif format_name == "txt":
        if transcript["text"]:
            stream.write(transcript["text"] + "\n")
    elif format_name == "tsv":
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
        writer.writerow(("start_ms", "end_ms", "text"))
        for segment in transcript["segments"]:
            writer.writerow((round(segment["start"] * 1000), round(segment["end"] * 1000),
                             " ".join(segment["text"].split())))
    else:
        is_vtt = format_name == "vtt"
        separator = "." if is_vtt else ","
        if is_vtt:
            stream.write("WEBVTT\n\n")
        for index, segment in enumerate(transcript["segments"], 1):
            text = " ".join(segment["text"].split())
            if is_vtt:
                # Whisper text is cue text, so escape WebVTT markup delimiters.
                text = escape(text, quote=False)
            start = timestamp(segment["start"], separator)
            end = timestamp(segment["end"], separator)
            stream.write(f"{index}\n{start} --> {end}\n{text}\n\n")


def output_targets(source, directory, format_name):
    formats = FORMATS if format_name == "all" else (format_name,)
    targets = {name: directory / f"{source.stem}.{name}" for name in formats}
    for target in targets.values():
        if target.resolve() == source.resolve() or (target.exists() and source.samefile(target)):
            raise ValueError(f"Output would overwrite the input audio: {target}. Choose another --output-dir.")
        if target.is_dir():
            raise IsADirectoryError(f"Output path is a directory: {target}")
    directory.mkdir(parents=True, exist_ok=True)
    return targets


def write_outputs(targets, transcript):
    with ExitStack() as cleanup:
        staged = []
        for name, target in targets.items():
            with NamedTemporaryFile(mode="w", encoding="utf-8", newline="\n", dir=target.parent,
                                    prefix=".whisperdesk-", suffix=".tmp", delete=False) as stream:
                temporary = Path(stream.name)
                cleanup.callback(temporary.unlink, missing_ok=True)
                serialize(stream, name, transcript)
            staged.append((temporary, target))
        for temporary, target in staged:
            temporary.replace(target)
