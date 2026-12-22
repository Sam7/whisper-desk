"""Small modal editor for the saved language and known words."""
from PySide6.QtWidgets import QComboBox, QDialog, QDialogButtonBox, QLabel, QPlainTextEdit, QVBoxLayout

from .preferences import LANGUAGES, Preferences, parse_words


class SettingsDialog(QDialog):
    def __init__(self, preferences, parent=None):
        super().__init__(parent)
        self.setWindowTitle("Settings")
        self.setMinimumWidth(340)
        layout = QVBoxLayout(self)
        layout.addWidget(QLabel("Spoken language"))
        self.language = QComboBox()
        self.language.addItem("Auto-detect", None)
        for code, name in sorted(LANGUAGES.items(), key=lambda item: item[1]):
            self.language.addItem(name, code)
        self.language.setCurrentIndex(max(0, self.language.findData(preferences.language)))
        self.language.setAccessibleName("Spoken language")
        layout.addWidget(self.language)
        layout.addSpacing(10)
        layout.addWidget(QLabel("Known words"))
        hint = QLabel("Names and terms to listen for, one per line. Keep the list short: "
                      "a very long one is cut off.")
        hint.setObjectName("notice")
        hint.setWordWrap(True)
        layout.addWidget(hint)
        self.words = QPlainTextEdit("\n".join(preferences.words))
        self.words.setAccessibleName("Known words")
        self.words.setTabChangesFocus(True)
        layout.addWidget(self.words)
        buttons = QDialogButtonBox(QDialogButtonBox.StandardButton.Save | QDialogButtonBox.StandardButton.Cancel)
        buttons.accepted.connect(self.accept)
        buttons.rejected.connect(self.reject)
        layout.addWidget(buttons)

    def preferences(self):
        return Preferences(self.language.currentData(), parse_words(self.words.toPlainText()))
