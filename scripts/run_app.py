from pathlib import Path
import sys

if __name__ == "__main__":
    if Path(sys.executable).suffix.lower() == ".com":
        from whisper_desk.cli import main
    else:
        from whisper_desk.app import main
    raise SystemExit(main())
