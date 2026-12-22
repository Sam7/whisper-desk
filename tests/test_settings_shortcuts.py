from PySide6.QtCore import Qt
from PySide6.QtGui import QTextCursor
from PySide6.QtWidgets import QApplication

from whisper_desk.models import Event, State
from whisper_desk.preferences import Preferences, load_preferences, parse_words, save_preferences
from whisper_desk.settings_dialog import SettingsDialog
from whisper_desk.ui import MainWindow

CTRL = Qt.KeyboardModifier.ControlModifier


class Service:
    model_ready = True

    def __init__(self):
        self.calls, self.preferences = [], None

    def start(self):
        self.calls.append("start")

    def stop(self):
        self.calls.append("stop")

    def set_preferences(self, language, words):
        self.preferences = (language, words)


def window(qtbot, **kwargs):
    service = Service()
    w = MainWindow(service, **kwargs)
    qtbot.addWidget(w)
    w.show()
    w.activateWindow()
    qtbot.waitUntil(w.isActiveWindow)
    qtbot.wait(50)  # Shortcuts only fire once the activation event has been processed.
    w.set_state(State.READY)
    return w, service


def test_record_holds_focus_once_the_model_is_ready(qtbot):
    w, _ = window(qtbot)
    assert w.record.hasFocus()


def test_space_records_and_finishes_but_types_in_the_transcript(qtbot):
    w, service = window(qtbot)
    qtbot.keyClick(w.record, Qt.Key.Key_Space)
    assert service.calls == ["start"]
    w.set_state(State.RECORDING)
    w.text.setFocus()  # Read-only while recording, so Space still finishes.
    qtbot.keyClick(w.text, Qt.Key.Key_Space)
    assert service.calls == ["start", "stop"]
    w.set_state(State.READY)
    w.set_text("one")
    w.text.setFocus()
    w.text.moveCursor(QTextCursor.MoveOperation.End)
    qtbot.keyClick(w.text, Qt.Key.Key_Space)
    assert w.text.toPlainText() == "one " and service.calls == ["start", "stop"]
    assert w.record.hint == "Esc, Space"
    qtbot.keyClick(w.text, Qt.Key.Key_Escape)
    assert w.record.hasFocus() and w.record.hint == "Space"
    qtbot.keyClick(w.record, Qt.Key.Key_Space)
    assert service.calls == ["start", "stop", "start"]


def test_copy_and_clear_shortcuts(qtbot):
    w, _ = window(qtbot)
    w.handle(Event("final", "A real thought."))
    for target in (w.record, w.text):
        QApplication.clipboard().setText("")
        target.setFocus()
        qtbot.keyClick(target, Qt.Key.Key_C, CTRL)
        assert QApplication.clipboard().text() == "A real thought."
    cursor = w.text.textCursor()
    cursor.setPosition(0)
    cursor.setPosition(6, QTextCursor.MoveMode.KeepAnchor)
    w.text.setTextCursor(cursor)
    qtbot.keyClick(w.text, Qt.Key.Key_C, CTRL)
    assert QApplication.clipboard().text() == "A real"
    qtbot.keyClick(w.text, Qt.Key.Key_L, CTRL)
    assert w.text.toPlainText() == ""


def test_settings_label_save_and_apply(qtbot, monkeypatch):
    saved = []
    w, service = window(qtbot, save=saved.append)
    assert w.header.settings.text() == "⚙  Auto · 0 words"

    def accept(dialog):
        dialog.language.setCurrentIndex(dialog.language.findData("de"))
        dialog.words.setPlainText("Kubernetes\nPeople Squad, kubernetes\n\n")
        return SettingsDialog.DialogCode.Accepted

    monkeypatch.setattr(SettingsDialog, "exec", accept)
    w.header.settings.click()
    assert saved == [Preferences("de", ("Kubernetes", "People Squad"))]
    assert service.preferences == ("de", ("Kubernetes", "People Squad"))
    assert w.header.settings.text() == "⚙  German · 2 words"
    w.set_state(State.RECORDING)
    assert not w.header.settings.isEnabled()


def test_long_settings_label_stays_clear_of_the_title_and_badge(qtbot):
    w, _ = window(qtbot, preferences=Preferences("ht", tuple(map(str, range(120)))))
    for width in (440, 500, 540):
        w.resize(width, 700)
        QApplication.processEvents()
        header = w.header
        assert header.settings.text() == "⚙  Haitian Creole · 120 words"
        assert header.settings.x() == 0 and not header.settings.geometry().intersects(header.badge.geometry())
        assert header.settings.geometry().bottom() < header.title.geometry().top()


def test_preferences_round_trip_and_bad_files(tmp_path):
    path = tmp_path / "nested" / "settings.json"
    assert load_preferences(path) == Preferences()
    save_preferences(path, Preferences("fr", ("Zoë", "two words")))
    assert load_preferences(path) == Preferences("fr", ("Zoë", "two words"))
    for bad in ("not json", "[]", '{"language": "xx", "words": 5}'):
        path.write_text(bad, encoding="utf-8")
        assert load_preferences(path) == Preferences()
    assert parse_words(" a ,A\r\n b  c ") == ("a", "b c")
