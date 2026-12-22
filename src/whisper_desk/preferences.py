"""User choices saved between launches: spoken language and known words."""
from dataclasses import dataclass
import json
import logging
import os
from pathlib import Path
import re

log = logging.getLogger(__name__)

# The languages Whisper Turbo can transcribe.
LANGUAGES = dict(pair.split(":") for pair in (
    "af:Afrikaans,am:Amharic,ar:Arabic,as:Assamese,az:Azerbaijani,ba:Bashkir,be:Belarusian,bg:Bulgarian,"
    "bn:Bengali,bo:Tibetan,br:Breton,bs:Bosnian,ca:Catalan,cs:Czech,cy:Welsh,da:Danish,de:German,el:Greek,"
    "en:English,es:Spanish,et:Estonian,eu:Basque,fa:Persian,fi:Finnish,fo:Faroese,fr:French,gl:Galician,"
    "gu:Gujarati,ha:Hausa,haw:Hawaiian,he:Hebrew,hi:Hindi,hr:Croatian,ht:Haitian Creole,hu:Hungarian,"
    "hy:Armenian,id:Indonesian,is:Icelandic,it:Italian,ja:Japanese,jw:Javanese,ka:Georgian,kk:Kazakh,"
    "km:Khmer,kn:Kannada,ko:Korean,la:Latin,lb:Luxembourgish,ln:Lingala,lo:Lao,lt:Lithuanian,lv:Latvian,"
    "mg:Malagasy,mi:Maori,mk:Macedonian,ml:Malayalam,mn:Mongolian,mr:Marathi,ms:Malay,mt:Maltese,"
    "my:Burmese,ne:Nepali,nl:Dutch,nn:Nynorsk,no:Norwegian,oc:Occitan,pa:Punjabi,pl:Polish,ps:Pashto,"
    "pt:Portuguese,ro:Romanian,ru:Russian,sa:Sanskrit,sd:Sindhi,si:Sinhala,sk:Slovak,sl:Slovenian,"
    "sn:Shona,so:Somali,sq:Albanian,sr:Serbian,su:Sundanese,sv:Swedish,sw:Swahili,ta:Tamil,te:Telugu,"
    "tg:Tajik,th:Thai,tk:Turkmen,tl:Tagalog,tr:Turkish,tt:Tatar,uk:Ukrainian,ur:Urdu,uz:Uzbek,"
    "vi:Vietnamese,yi:Yiddish,yo:Yoruba,yue:Cantonese,zh:Chinese"
).split(","))


def parse_words(text):
    """One word or phrase per line or comma; blanks and repeats are dropped."""
    unique = {}
    for part in re.split(r"[,\r\n]+", text):
        word = " ".join(part.split())
        if word:
            unique.setdefault(word.casefold(), word)
    return tuple(unique.values())


@dataclass(frozen=True)
class Preferences:
    language: str | None = None  # None means auto-detect.
    words: tuple[str, ...] = ()


def load_preferences(path):
    try:
        value = json.loads(Path(path).read_text(encoding="utf-8"))
        language = value.get("language")
        words = value.get("words", [])
        return Preferences(language if language in LANGUAGES else None,
                           parse_words("\n".join(w for w in words if isinstance(w, str))))
    except FileNotFoundError:
        return Preferences()
    except (OSError, ValueError, TypeError, AttributeError):
        log.warning("Saved settings could not be read; using defaults", exc_info=True)
        return Preferences()


def save_preferences(path, preferences):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps({"language": preferences.language, "words": list(preferences.words)},
                                    ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(temporary, path)
