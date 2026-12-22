import json
import os
from pathlib import Path
import shutil
import sys
from types import SimpleNamespace

import pytest

from whisper_desk import cli
from whisper_desk.config import Config
from whisper_desk.engine import WhisperEngine


MP3 = Path(__file__).parent / "data/jfk.mp3"


@pytest.fixture(autouse=True)
def isolate_runtime(monkeypatch, tmp_path):
    monkeypatch.setenv("WHISPER_DESK_DATA", str(tmp_path / "installer-data"))
    monkeypatch.setenv("PATH", os.environ.get("PATH", ""))


@pytest.fixture
def sample(tmp_path):
    path = tmp_path / "Disc 01 – 語り.mp3"
    shutil.copyfile(MP3, path)
    return path


def test_mp3_decodes_through_the_locked_whisper_decoder(sample):
    audio = WhisperEngine(Config()).decode_file(sample)
    assert audio.dtype.name == "float32"
    assert len(audio) / 16000 == pytest.approx(11.0, abs=0.1)
    assert abs(audio).max() > 0.1


@pytest.mark.parametrize("arguments, status, text", [
    (["--help"], 0, "transcribe"),
    (["transcribe", "--help"], 0, "--beam-size"),
    (["--version"], 0, "WhisperDesk "),
    (["transcribe"], 2, "audio"),
    (["transcribe", "file.mp3", "--beam-size", "0"], 2, "positive integer"),
    (["transcribe", "file.mp3", "--device", "gpu"], 2, "invalid choice"),
    (["transcribe", "file.mp3", "--output-format", "pdf"], 2, "invalid choice"),
])
def test_argument_parsing(arguments, status, text, capsys):
    with pytest.raises(SystemExit) as exc:
        cli.main(arguments)
    assert exc.value.code == status
    captured = capsys.readouterr()
    assert text in (captured.err if status else captured.out)


def test_formats_unicode_and_device_report(sample, tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(WhisperEngine, "load", lambda self: ("cpu", "CUDA could not start. Using CPU."))

    def infer(self, audio, *, beam_size):
        assert self.config.language == "en" and self.config.device == "cuda"
        assert beam_size == 5 and len(audio) > 160_000
        words = [SimpleNamespace(start=1.234, end=1.45, word=" Café", probability=0.987)]
        segment = SimpleNamespace(start=1.234, end=2.678, text=" Café & tea.", words=words)
        return iter([segment]), SimpleNamespace(language="en", duration=11.0, duration_after_vad=10.5)

    monkeypatch.setattr(WhisperEngine, "transcribe_file_audio", infer)
    output = tmp_path / "編集 output"
    assert cli.main(["transcribe", str(sample), "--device", "cuda", "--language", "EN", "--beam-size", "5",
                     "--output-format", "all", "--output-dir", str(output)]) == 0

    def read(extension):
        return (output / f"{sample.stem}.{extension}").read_text(encoding="utf-8")

    assert json.loads(read("json")) == {
        "schema_version": 1, "source": sample.name, "model": "turbo", "language": "en", "device": "cpu",
        "duration": 11.0, "text": "Café & tea.", "segments": [{"start": 1.234, "end": 2.678, "text": " Café & tea."}],
        "words": [{"start": 1.234, "end": 1.45, "word": " Café", "probability": 0.987}],
    }
    assert read("srt") == "1\n00:00:01,234 --> 00:00:02,678\nCafé & tea.\n\n"
    assert read("vtt") == "WEBVTT\n\n1\n00:00:01.234 --> 00:00:02.678\nCafé &amp; tea.\n\n"
    assert read("tsv") == "start_ms\tend_ms\ttext\n1234\t2678\tCafé & tea.\n"
    assert read("txt") == "Café & tea.\n"
    captured = capsys.readouterr()
    assert str(output / f"{sample.stem}.json") in captured.out
    assert "Using CPU" in captured.err and "elapsed" in captured.err


def test_default_device_language_and_interrupt_during_inference(sample, monkeypatch, capsys):
    def load(self):
        assert self.config.device == "auto" and self.config.language is None
        return "cpu", ""

    def cancelled(self, audio, *, beam_size):
        assert beam_size == 3

        def segments():
            yield SimpleNamespace(start=0.2, end=0.7, text=" Partial", words=[])
            raise KeyboardInterrupt

        return segments(), SimpleNamespace(language="en", duration=11.0, duration_after_vad=10.5)

    monkeypatch.setattr(WhisperEngine, "load", load)
    monkeypatch.setattr(WhisperEngine, "transcribe_file_audio", cancelled)
    assert cli.main(["transcribe", str(sample)]) == 130
    assert not sample.with_suffix(".json").exists()
    assert "Cancelled" in capsys.readouterr().err


def test_input_and_output_errors_leave_source_intact(tmp_path, capsys):
    source = tmp_path / "audio.json"
    source.write_bytes(b"not audio")
    assert cli.main(["transcribe", str(source)]) == 3
    assert "overwrite the input" in capsys.readouterr().err
    assert cli.main(["transcribe", str(source), "--output-dir", str(tmp_path / "results")]) == 3
    assert "Could not decode" in capsys.readouterr().err
    assert source.read_bytes() == b"not audio"


def test_help_only_imports_headless_modules():
    # A fresh process avoids the Qt imports from pytest-qt and the UI tests.
    import subprocess

    program = """
import sys
from whisper_desk.cli import main
try:
    main(['transcribe', '--help'])
except SystemExit as result:
    assert result.code == 0
assert not any(name.split('.')[0] in {'PySide6', 'sounddevice', 'faster_whisper'} for name in sys.modules)
"""
    subprocess.run([sys.executable, "-c", program], check=True, capture_output=True)
