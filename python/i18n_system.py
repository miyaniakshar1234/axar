"""
AXAR Python i18n System — Internationalization and localization framework
From PRD.md: "Multi-language support for UI strings and messages"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional
import re
import time


# ============================================================================
# Locale
# ============================================================================

class PluralForm(Enum):
    ZERO = "zero"
    ONE = "one"
    TWO = "two"
    FEW = "few"
    MANY = "many"
    OTHER = "other"


@dataclass
class Locale:
    code: str
    name: str
    native_name: str = ""
    direction: str = "ltr"
    decimal_separator: str = "."
    thousands_separator: str = ","
    date_format: str = "YYYY-MM-DD"
    time_format: str = "HH:mm:ss"
    currency_symbol: str = "$"
    currency_position: str = "before"
    plural_fn: Optional[Callable] = None

    def format_number(self, value: float, decimals: int = 2) -> str:
        formatted = f"{value:,.{decimals}f}"
        if self.decimal_separator != ".":
            formatted = formatted.replace(",", "TEMP")
            formatted = formatted.replace(".", self.decimal_separator)
            formatted = formatted.replace("TEMP", self.thousands_separator)
        return formatted

    def format_currency(self, value: float) -> str:
        num = self.format_number(value, 2)
        if self.currency_position == "before":
            return f"{self.currency_symbol}{num}"
        return f"{num}{self.currency_symbol}"

    def get_plural_form(self, count: int) -> PluralForm:
        if self.plural_fn:
            return self.plural_fn(count)
        # English default
        return PluralForm.ONE if count == 1 else PluralForm.OTHER


# ============================================================================
# Built-in Locales
# ============================================================================

LOCALES = {
    "en": Locale("en", "English", "English"),
    "es": Locale("es", "Spanish", "Español", currency_symbol="€"),
    "fr": Locale("fr", "French", "Français", currency_symbol="€",
                 decimal_separator=",", thousands_separator=" "),
    "de": Locale("de", "German", "Deutsch", currency_symbol="€",
                 decimal_separator=",", thousands_separator="."),
    "ja": Locale("ja", "Japanese", "日本語", currency_symbol="¥"),
    "ar": Locale("ar", "Arabic", "العربية", direction="rtl"),
    "zh": Locale("zh", "Chinese", "中文", currency_symbol="¥"),
    "hi": Locale("hi", "Hindi", "हिन्दी", currency_symbol="₹"),
    "pt": Locale("pt", "Portuguese", "Português", currency_symbol="R$",
                 decimal_separator=",", thousands_separator="."),
    "ru": Locale("ru", "Russian", "Русский", currency_symbol="₽",
                 decimal_separator=",", thousands_separator=" "),
}


# ============================================================================
# Translation Entry
# ============================================================================

@dataclass
class TranslationEntry:
    key: str
    value: str
    plurals: dict = field(default_factory=dict)
    context: str = ""
    description: str = ""

    def resolve(self, count: int = None, locale: Locale = None) -> str:
        if count is not None and self.plurals and locale:
            form = locale.get_plural_form(count)
            return self.plurals.get(form.value, self.value)
        return self.value


# ============================================================================
# Translation Catalog
# ============================================================================

class TranslationCatalog:
    def __init__(self, locale_code: str):
        self.locale_code = locale_code
        self.entries: dict = {}
        self.fallback: Optional['TranslationCatalog'] = None

    def add(self, key: str, value: str, **kwargs) -> 'TranslationCatalog':
        self.entries[key] = TranslationEntry(key=key, value=value, **kwargs)
        return self

    def add_plural(self, key: str, one: str, other: str, **forms) -> 'TranslationCatalog':
        plurals = {"one": one, "other": other}
        plurals.update(forms)
        self.entries[key] = TranslationEntry(key=key, value=other, plurals=plurals)
        return self

    def get(self, key: str) -> Optional[TranslationEntry]:
        entry = self.entries.get(key)
        if entry:
            return entry
        if self.fallback:
            return self.fallback.get(key)
        return None

    def has(self, key: str) -> bool:
        return key in self.entries or (self.fallback and self.fallback.has(key))

    def keys(self) -> list:
        return list(self.entries.keys())

    def count(self) -> int:
        return len(self.entries)

    def set_fallback(self, catalog: 'TranslationCatalog'):
        self.fallback = catalog


# ============================================================================
# i18n Engine
# ============================================================================

class I18nEngine:
    def __init__(self, default_locale: str = "en"):
        self.default_locale = default_locale
        self.current_locale = default_locale
        self.catalogs: dict = {}
        self.locales: dict = dict(LOCALES)
        self.missing_handler: Optional[Callable] = None
        self.missing_keys: list = []
        self.translate_count = 0

    def register_catalog(self, locale_code: str, catalog: TranslationCatalog):
        self.catalogs[locale_code] = catalog

    def set_locale(self, locale_code: str):
        self.current_locale = locale_code

    def get_locale(self) -> Locale:
        return self.locales.get(self.current_locale, self.locales.get("en"))

    def add_locale(self, locale: Locale):
        self.locales[locale.code] = locale

    def t(self, key: str, **kwargs) -> str:
        self.translate_count += 1
        catalog = self.catalogs.get(self.current_locale)
        entry = catalog.get(key) if catalog else None

        if not entry:
            # Fallback to default
            catalog = self.catalogs.get(self.default_locale)
            entry = catalog.get(key) if catalog else None

        if not entry:
            self.missing_keys.append(key)
            if self.missing_handler:
                return self.missing_handler(key, self.current_locale)
            return f"[{key}]"

        # Resolve plurals
        count = kwargs.pop("count", None)
        locale = self.get_locale()
        text = entry.resolve(count=count, locale=locale)

        # Interpolate variables
        for k, v in kwargs.items():
            text = text.replace(f"{{{k}}}", str(v))

        return text

    def t_plural(self, key: str, count: int, **kwargs) -> str:
        return self.t(key, count=count, **kwargs)

    def format_number(self, value: float, decimals: int = 2) -> str:
        return self.get_locale().format_number(value, decimals)

    def format_currency(self, value: float) -> str:
        return self.get_locale().format_currency(value)

    def available_locales(self) -> list:
        return list(self.catalogs.keys())

    def coverage(self, locale_code: str) -> float:
        default_cat = self.catalogs.get(self.default_locale)
        target_cat = self.catalogs.get(locale_code)
        if not default_cat or not target_cat:
            return 0.0
        if default_cat.count() == 0:
            return 100.0
        translated = sum(1 for k in default_cat.keys() if target_cat.has(k))
        return (translated / default_cat.count()) * 100

    def stats(self) -> dict:
        return {
            "current_locale": self.current_locale,
            "default_locale": self.default_locale,
            "catalogs": len(self.catalogs),
            "translates": self.translate_count,
            "missing_keys": len(self.missing_keys),
            "locales": len(self.locales),
        }


# ============================================================================
# Report
# ============================================================================

def format_i18n_report(engine: I18nEngine) -> str:
    s = engine.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR i18n ENGINE REPORT")
    lines.append("=" * 50)
    lines.append(f"  Current:    {s['current_locale']}")
    lines.append(f"  Default:    {s['default_locale']}")
    lines.append(f"  Catalogs:   {s['catalogs']}")
    lines.append(f"  Translates: {s['translates']}")
    lines.append(f"  Missing:    {s['missing_keys']}")
    lines.append("")
    for code in engine.available_locales():
        loc = engine.locales.get(code)
        name = loc.name if loc else code
        cov = engine.coverage(code)
        cat = engine.catalogs.get(code)
        cnt = cat.count() if cat else 0
        lines.append(f"  {code:5s} {name:15s} {cnt:4d} keys  {cov:5.1f}% coverage")
    if engine.missing_keys:
        lines.append(f"\n  Missing keys: {', '.join(set(engine.missing_keys[:10]))}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Locale
    en = LOCALES["en"]
    assert en.format_number(1234.56) == "1,234.56"
    assert en.format_currency(99.99) == "$99.99"

    fr = LOCALES["fr"]
    assert "," in fr.format_number(1234.56)

    # Plural form
    assert en.get_plural_form(1) == PluralForm.ONE
    assert en.get_plural_form(5) == PluralForm.OTHER

    # Catalog
    en_cat = TranslationCatalog("en")
    en_cat.add("hello", "Hello")
    en_cat.add("greeting", "Hello, {name}!")
    en_cat.add_plural("items", one="{count} item", other="{count} items")
    assert en_cat.get("hello").value == "Hello"
    assert en_cat.has("hello")
    assert not en_cat.has("missing")
    assert en_cat.count() == 3

    # Fallback
    es_cat = TranslationCatalog("es")
    es_cat.add("hello", "Hola")
    es_cat.set_fallback(en_cat)
    assert es_cat.get("hello").value == "Hola"
    assert es_cat.get("greeting").value == "Hello, {name}!"  # fallback

    # Engine
    engine = I18nEngine(default_locale="en")
    engine.register_catalog("en", en_cat)
    engine.register_catalog("es", es_cat)

    assert engine.t("hello") == "Hello"
    assert engine.t("greeting", name="Alice") == "Hello, Alice!"

    # Plural
    assert engine.t_plural("items", 1, count=1) == "1 item"
    assert engine.t_plural("items", 5, count=5) == "5 items"

    # Switch locale
    engine.set_locale("es")
    assert engine.t("hello") == "Hola"

    # Missing key
    result = engine.t("nonexistent")
    assert "[nonexistent]" in result
    assert len(engine.missing_keys) > 0

    # Coverage
    assert engine.coverage("en") == 100.0
    assert engine.coverage("es") > 0

    # Number/Currency formatting
    engine.set_locale("en")
    assert engine.format_number(1234.56) == "1,234.56"
    assert engine.format_currency(42.0) == "$42.00"

    # Stats
    s = engine.stats()
    assert s["catalogs"] == 2
    assert s["translates"] > 0

    # Report
    report = format_i18n_report(engine)
    assert "i18n ENGINE" in report

    # Available locales
    assert "en" in engine.available_locales()
    assert "es" in engine.available_locales()

    print("All Python i18n tests passed!")


if __name__ == "__main__":
    _run_tests()
