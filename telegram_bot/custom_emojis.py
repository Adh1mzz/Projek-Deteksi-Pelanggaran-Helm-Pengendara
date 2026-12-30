"""Pemetaan Custom Emoji Premium resmi Telegram (`RestrictedEmoji`) untuk Bot MotoCheck.

Seluruh `custom_emoji_id` di bawah diambil dan diverifikasi langsung dari set stiker
resmi Telegram (`getStickerSet?name=RestrictedEmoji`) serta dapat dioverride kapan saja
melalui environment variable `TG_EMOJI_<KEY>`.
"""

import os
import re
from typing import Dict, Optional

from telegram import InlineKeyboardButton, InlineKeyboardMarkup

# ID Custom Emoji resmi Telegram (`RestrictedEmoji` pack)
CUSTOM_EMOJI_MAP: Dict[str, str] = {
    "brand": "5471952986970267163",      # 💎 MotoCheck Hero / Brand
    "crown": "5467406098367521267",      # 👑 Header / Admin
    "wave": "5472055112702629499",       # 👋 Sapaan Halo
    "sparkle": "5472164874886846699",    # ✨ Layanan / Sorotan
    "bolt": "5431449001532594346",       # ⚡️ Perintah Cepat
    "fire": "5420315771991497307",       # 🔥 Utama / Penting
    "rocket": "5445284980978621387",     # 🚀 Mulai / Buka Cepat
    "detect": "5375074927252621134",     # 🖼 Deteksi Foto
    "search": "5188217332748527444",     # 🔍 Analisis / Cari
    "history": "5413704112220949842",    # ⏰ Riwayat
    "filter_all": "5431736674147114227", # 🗂 Semua Data
    "app": "5407025283456835913",        # 📱 Aplikasi MotoCheck
    "link": "5375129357373165375",       # 🔗 Hubungkan Akun
    "lock": "5472308992514464048",       # 🔐 Keamanan / Status Akun
    "stats": "5431577498364158238",      # 📊 Statistik
    "help": "5472146462362048818",       # 💡 Bantuan / Tips
    "profile": "5373012449597335010",    # 👤 Profil
    "settings": "5334882760735598374",   # 📝 Pengaturan
    "ok": "5427009714745517609",         # ✅ Patuh / Terverifikasi
    "alert": "5467928559664242360",      # ❗️ Pelanggaran / Peringatan
    "loading": "5451732530048802485",    # ⏳ Memproses
    "refresh": "5264727218734524899",    # 🔄 Segarkan
    "close": "5465665476971471368",      # ❌ Kembali / Putuskan
    "notif_on": "5242628160297641831",   # 🔔 Notifikasi Aktif
    "notif_off": "5244807637157029775",  # 🔕 Notifikasi Mati
    "nav": "5433825729060018456",        # 🧭 Navigasi / Lokasi
}

_TG_EMOJI_RE = re.compile(r"</?tg-emoji(?:\s+[^>]*)?>", re.IGNORECASE)


def ce_id(key: str) -> Optional[str]:
    """Ambil custom_emoji_id valid (prioritaskan override env `TG_EMOJI_<KEY>`)."""
    env_val = os.getenv(f"TG_EMOJI_{key.upper()}", "").strip()
    if env_val.isdigit():
        return env_val
    val = CUSTOM_EMOJI_MAP.get(key, "").strip()
    return val if val.isdigit() else None


def ce(key: str, fallback: str) -> str:
    """Bangun tag HTML `<tg-emoji emoji-id="...">fallback</tg-emoji>` yang aman."""
    eid = ce_id(key)
    if not eid:
        return fallback
    return f'<tg-emoji emoji-id="{eid}">{fallback}</tg-emoji>'


def strip_custom_emoji_tags(html_text: str) -> str:
    """Hapus tag `<tg-emoji>` bila klien/API menolak custom emoji, sisakan emoji fallback."""
    if not html_text:
        return html_text
    return _TG_EMOJI_RE.sub("", html_text)


def strip_keyboard_custom_emojis(reply_markup: Optional[InlineKeyboardMarkup]) -> Optional[InlineKeyboardMarkup]:
    """Salin `InlineKeyboardMarkup` tanpa `icon_custom_emoji_id` untuk fallback aman."""
    if reply_markup is None or not hasattr(reply_markup, "inline_keyboard"):
        return reply_markup
    new_rows = []
    for row in reply_markup.inline_keyboard:
        new_row = []
        for btn in row:
            data = btn.to_dict() if hasattr(btn, "to_dict") else {}
            text = data.pop("text", getattr(btn, "text", ""))
            data.pop("icon_custom_emoji_id", None)
            style = data.pop("style", None)
            kwargs = dict(data)
            if style:
                kwargs["api_kwargs"] = {**(kwargs.get("api_kwargs") or {}), "style": style}
            try:
                new_row.append(InlineKeyboardButton(text, **kwargs))
            except TypeError:
                clean_kwargs = {k: v for k, v in kwargs.items() if k in {"url", "callback_data"}}
                new_row.append(InlineKeyboardButton(text, **clean_kwargs))
        new_rows.append(new_row)
    return InlineKeyboardMarkup(new_rows)
