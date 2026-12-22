from pathlib import Path
from textwrap import indent

from PyInstaller.utils.hooks import collect_data_files, collect_dynamic_libs

release_version = Path('build/release-version.json')
if not release_version.is_file():
    raise RuntimeError('Release version missing; build through scripts/build_installer.py')

a = Analysis(
    ['scripts/run_app.py'],
    pathex=['src'],
    binaries=collect_dynamic_libs('ctranslate2'),
    datas=collect_data_files('faster_whisper') + collect_data_files('whisper_desk') +
          [(str(release_version), 'whisper_desk/assets')],
    hiddenimports=['scipy.special', 'scipy.signal', '_sounddevice_data'],
    excludes=['PySide6.QtWebEngineCore', 'PySide6.QtWebEngineWidgets',
              'PySide6.QtQml', 'PySide6.QtQuick', 'torch', 'matplotlib', 'pytest'],
)
# PyInstaller runs its PySide6 hook before the entry script; the hook imports
# PySide6 while setting up Qt. Keep the upstream logic for the windowed launcher.
for index, (name, source, kind) in enumerate(a.scripts):
    if name == 'pyi_rth_pyside6':
        guarded_hook = release_version.with_name('gui_qt_runtime_hook.py')
        guarded_hook.write_text(
            'import sys\nif not sys.executable.lower().endswith(".com"):\n' +
            indent(Path(source).read_text(encoding='utf-8'), '    '), encoding='utf-8')
        a.scripts[index] = (name, str(guarded_hook.resolve()), kind)
        break
else:
    raise RuntimeError('PyInstaller PySide6 runtime hook was not found')

pyz = PYZ(a.pure)
# These are acquired from the locked NVIDIA archives by Setup. Do not accidentally
# redistribute DLLs found on the build machine or give them loader precedence.
a.binaries = [entry for entry in a.binaries if not entry[0].replace('\\', '/').split('/')[-1].lower().startswith(
    ('cudnn', 'cublas', 'cudart', 'nvrtc', 'nvjitlink'))]
options = dict(exclude_binaries=True, append_pkg=False, debug=False, upx=False,
               icon='src/whisper_desk/assets/app.ico')
gui = EXE(pyz, a.scripts, [], name='WhisperDesk', console=False, **options)
cli = EXE(pyz, a.scripts, [], name='WhisperDesk-console', console=True, **options)
# Windows looks up <stem>.pkg for both PE launchers. A .com console PE keeps the
# existing GUI .exe path and wins the standard Windows PATHEXT search order.
coll = COLLECT(gui, [('WhisperDesk.com', cli.name, 'EXECUTABLE')],
               a.binaries, a.datas, name='WhisperDesk', upx=False)
