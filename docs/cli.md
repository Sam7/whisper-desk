# WhisperDesk CLI

```powershell
whisperdesk transcribe "Chapter 01 – Écoute.mp3" --language fr --device cuda --beam-size 5 --output-format all --output-dir ".\editor"
```

Pass a single local audio file in a format supported by the bundled PyAV. The decoder reads the audio track and converts it to 16 kHz mono. The model determines the language with `--language auto` (the default), or you can choose a Whisper language code such as `en`, `fr`, or `ja`. `--device auto` respects the installer’s GPU preference. `--device cuda` attempts GPU inference and uses the same CPU fallback as the desktop app if no CUDA device is found or GPU initialization fails. `--device cpu` uses CPU from the start. The CLI reports the backend it actually used. The default beam size is 3.

By default, `recording.mp3` produces `recording.json` in the input directory. `--output-dir` selects a different directory, which is created if needed. `--output-format all` writes each of the five formats. Files are UTF-8 without a byte-order mark. Existing transcript files at those paths are replaced. Each file is staged and replaced individually, so an interrupted write cannot publish half a JSON document.

| Format | Contents |
| --- | --- |
| `json` | Full text, segment timings, word timings and recognition probabilities. |
| `srt` | Numbered subtitle cues with millisecond timestamps. |
| `vtt` | WebVTT subtitle cues with millisecond timestamps. |
| `tsv` | One row per segment. The header is `start_ms`, `end_ms`, `text`. |
| `txt` | Complete transcript as plain text. |

Progress, fallback notices and errors go to stderr. Stdout lists the output paths, one per line. During long files the CLI reports the latest segment’s position on the original audio timeline. Decoding, model load and speech detection run before segment progress is available. Ctrl+C cancels and returns 130 once the current native call yields control. Cancellation during inference leaves existing output files untouched.

| Exit code | Meaning |
| --- | --- |
| `0` | Success, help or version. |
| `2` | Invalid arguments. |
| `3` | Input file, decoder or output error. |
| `4` | Model or inference error, including an unsupported language code. |
| `130` | Cancelled with Ctrl+C. |

## JSON schema version 1

```json
{
  "schema_version": 1,
  "source": "Chapter 01.mp3",
  "model": "turbo",
  "language": "en",
  "device": "cuda",
  "duration": 1.65,
  "text": "One more chapter.",
  "segments": [
    {"start": 0.18, "end": 1.42, "text": " One more chapter."}
  ],
  "words": [
    {"start": 0.18, "end": 0.42, "word": " One", "probability": 0.97},
    {"start": 0.42, "end": 0.78, "word": " more", "probability": 0.96},
    {"start": 0.78, "end": 1.42, "word": " chapter.", "probability": 0.99}
  ]
}
```

- `schema_version` is an integer. `source` is the input filename without its directory, and `model` is the Whisper model identifier (`turbo` is Large-v3 Turbo).
- `language` is the detected or explicitly selected Whisper language code. It is `null` when automatic detection finds no speech. `device` is the actual backend (`cpu` or `cuda`).
- `duration` is the decoded audio length. `start` and `end` are numeric seconds from the beginning of that audio, including time before and between speech. JSON preserves the model’s sub-second precision.
- `text` is the complete transcript with outer whitespace removed. `segments` and `words` are in playback order, and the word list spans the entire file. Their text preserves Whisper spacing and punctuation, so tokens may begin with a space. `probability` is Whisper’s per-word recognition probability, between 0 and 1.
- A file with no speech returns empty text and empty segment and word arrays. Transcription timestamps are model estimates. For editing and synchronization, use the numeric word or segment times directly.
