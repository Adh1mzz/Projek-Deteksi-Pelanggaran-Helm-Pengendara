"""Builder keyboard inline Bot Telegram API v9.5 (tombol berwarna & grid 2 kolom) + daftar perintah."""

import inspect
from typing import Any, List, Optional

from telegram import BotCommand, InlineKeyboardButton, InlineKeyboardMarkup

from custom_emojis import ce_id

_IKB_PARAMS = set(inspect.signature(InlineKeyboardButton.__init__).parameters.keys())


def styled_button(
    text: str,
    *,
    style: Optional[str] = None,
    icon_custom_emoji_id: Optional[str] = None,
    **kwargs: Any,
) -> InlineKeyboardButton:
    """Buat InlineKeyboardButton dengan dukungan warna Bot API 9.4/9.5 (`primary`, `success`, `danger`)."""
    api_kwargs = dict(kwargs.pop("api_kwargs", {}) or {})
    if style:
        if "style" in _IKB_PARAMS:
            kwargs["style"] = style
        else:
            api_kwargs["style"] = style
    if icon_custom_emoji_id:
        if "icon_custom_emoji_id" in _IKB_PARAMS:
            kwargs["icon_custom_emoji_id"] = icon_custom_emoji_id
        else:
            api_kwargs["icon_custom_emoji_id"] = icon_custom_emoji_id
    if api_kwargs:
        kwargs["api_kwargs"] = api_kwargs
    return InlineKeyboardButton(text, **kwargs)


def build_bot_commands() -> List[BotCommand]:
    """Daftar perintah resmi untuk Menu Button pojok kiri bawah Telegram."""
    return [
        BotCommand("start", "Mulai bot & tampilkan menu utama"),
        BotCommand("menu", "Tampilkan menu tombol utama"),
        BotCommand("deteksi", "Kirim foto untuk deteksi helm, plat & spion"),
        BotCommand("riwayat", "Lihat 5 riwayat pemeriksaan terakhir"),
        BotCommand("profil", "Lihat profil & status verifikasi akun"),
        BotCommand("bantuan", "Panduan penggunaan bot MotoCheck"),
    ]


def build_main_menu_keyboard(
    app_download_url: str,
    *,
    is_linked: bool = False,
) -> InlineKeyboardMarkup:
    """Bangun menu utama grid 2 kolom dengan tombol berwarna Bot API v9.5 + custom emoji ID."""
    link_btn = (
        styled_button(
            "✅ Akun Terverifikasi",
            callback_data="menu:profile",
            style="success",
            icon_custom_emoji_id=ce_id("ok"),
        )
        if is_linked
        else styled_button(
            "🔗 Hubungkan Akun",
            callback_data="menu:link",
            style="primary",
            icon_custom_emoji_id=ce_id("link"),
        )
    )
    keyboard = [
        [
            styled_button(
                "📷 Deteksi Foto",
                callback_data="menu:detect",
                style="success",
                icon_custom_emoji_id=ce_id("detect"),
            ),
            styled_button(
                "🕘 Riwayat Saya",
                callback_data="menu:history",
                style="primary",
                icon_custom_emoji_id=ce_id("history"),
            ),
        ],
        [
            styled_button(
                "📱 Buka Aplikasi MotoCheck",
                url=app_download_url,
                style="primary",
                icon_custom_emoji_id=ce_id("app"),
            ),
            link_btn,
        ],
        [
            styled_button(
                "📊 Statistik Saya",
                callback_data="menu:stats",
                style="primary",
                icon_custom_emoji_id=ce_id("stats"),
            ),
            styled_button(
                "ℹ️ Bantuan",
                callback_data="menu:help",
                style="primary",
                icon_custom_emoji_id=ce_id("help"),
            ),
        ],
        [
            styled_button(
                "👤 Profil Saya",
                callback_data="menu:profile",
                style="primary",
                icon_custom_emoji_id=ce_id("profile"),
            ),
            styled_button(
                "⚙️ Pengaturan",
                callback_data="menu:settings",
                style="primary",
                icon_custom_emoji_id=ce_id("settings"),
            ),
        ],
    ]
    return InlineKeyboardMarkup(keyboard)


def build_history_keyboard(active_filter: str = "semua") -> InlineKeyboardMarkup:
    """Keyboard filter interaktif untuk daftar riwayat pemeriksaan."""
    f = (active_filter or "semua").strip().lower()
    return InlineKeyboardMarkup(
        [
            [
                styled_button(
                    "• Semua •" if f == "semua" else "📋 Semua",
                    callback_data="history:filter:semua",
                    style="success" if f == "semua" else "primary",
                    icon_custom_emoji_id=ce_id("filter_all"),
                ),
                styled_button(
                    "• Patuh •" if f == "patuh" else "✅ Patuh",
                    callback_data="history:filter:patuh",
                    style="success" if f == "patuh" else "primary",
                    icon_custom_emoji_id=ce_id("ok"),
                ),
                styled_button(
                    "• Pelanggaran •" if f == "pelanggaran" else "🚨 Pelanggaran",
                    callback_data="history:filter:pelanggaran",
                    style="danger" if f == "pelanggaran" else "primary",
                    icon_custom_emoji_id=ce_id("alert"),
                ),
            ],
            [
                styled_button(
                    "🔄 Segarkan",
                    callback_data=f"history:filter:{f}",
                    style="primary",
                    icon_custom_emoji_id=ce_id("refresh"),
                ),
                styled_button(
                    "📷 Deteksi Lagi",
                    callback_data="menu:detect",
                    style="success",
                    icon_custom_emoji_id=ce_id("detect"),
                ),
                styled_button(
                    "⬅️ Menu Utama",
                    callback_data="menu:main",
                    style="danger",
                    icon_custom_emoji_id=ce_id("close"),
                ),
            ],
        ]
    )


def build_stats_keyboard() -> InlineKeyboardMarkup:
    """Keyboard aksi cepat pada layar statistik pemeriksaan."""
    return InlineKeyboardMarkup(
        [
            [
                styled_button(
                    "🔄 Segarkan Stats",
                    callback_data="menu:stats",
                    style="primary",
                    icon_custom_emoji_id=ce_id("refresh"),
                ),
                styled_button(
                    "🕘 Lihat Riwayat",
                    callback_data="menu:history",
                    style="primary",
                    icon_custom_emoji_id=ce_id("history"),
                ),
            ],
            [
                styled_button(
                    "⬅️ Menu Utama",
                    callback_data="menu:main",
                    style="danger",
                    icon_custom_emoji_id=ce_id("close"),
                ),
                styled_button(
                    "📷 Deteksi Lagi",
                    callback_data="menu:detect",
                    style="success",
                    icon_custom_emoji_id=ce_id("detect"),
                ),
            ],
        ]
    )


def build_post_detection_keyboard(app_download_url: str) -> InlineKeyboardMarkup:
    """Keyboard lanjutan setelah foto selesai dianalisis AI."""
    return InlineKeyboardMarkup(
        [
            [
                styled_button(
                    "⬅️ Menu Utama",
                    callback_data="menu:main",
                    style="danger",
                    icon_custom_emoji_id=ce_id("close"),
                ),
                styled_button(
                    "📷 Deteksi Lagi",
                    callback_data="menu:detect",
                    style="success",
                    icon_custom_emoji_id=ce_id("detect"),
                ),
            ],
            [
                styled_button(
                    "🕘 Lihat Riwayat",
                    callback_data="menu:history",
                    style="primary",
                    icon_custom_emoji_id=ce_id("history"),
                ),
                styled_button(
                    "📱 Aplikasi MotoCheck",
                    url=app_download_url,
                    style="primary",
                    icon_custom_emoji_id=ce_id("app"),
                ),
            ],
        ]
    )


def build_settings_keyboard(
    notifications_enabled: bool = True,
    language: str = "id",
) -> InlineKeyboardMarkup:
    """Submenu pengaturan notifikasi dan bahasa dengan tombol berwarna."""
    notif_label = "🔔 Notifikasi: Aktif" if notifications_enabled else "🔕 Notifikasi: Mati"
    notif_style = "success" if notifications_enabled else "danger"
    notif_icon = ce_id("notif_on") if notifications_enabled else ce_id("notif_off")
    lang_label = "🇮🇩 Bahasa: Indonesia" if language == "id" else "🇬🇧 Language: English"
    keyboard = [
        [
            styled_button(
                notif_label,
                callback_data="settings:toggle_notif",
                style=notif_style,
                icon_custom_emoji_id=notif_icon,
            ),
            styled_button(
                lang_label,
                callback_data="settings:toggle_lang",
                style="primary",
                icon_custom_emoji_id=ce_id("nav"),
            ),
        ],
        [
            styled_button(
                "⬅️ Kembali ke Menu Utama",
                callback_data="menu:main",
                style="danger",
                icon_custom_emoji_id=ce_id("close"),
            ),
        ],
    ]
    return InlineKeyboardMarkup(keyboard)


def build_profile_keyboard(is_linked: bool = True) -> InlineKeyboardMarkup:
    """Keyboard aksi pada halaman profil bot."""
    rows = []
    if is_linked:
        rows.append(
            [
                styled_button(
                    "🔄 Segarkan Profil",
                    callback_data="menu:profile",
                    style="primary",
                    icon_custom_emoji_id=ce_id("refresh"),
                ),
                styled_button(
                    "🔌 Putuskan Tautan",
                    callback_data="profile:unlink",
                    style="danger",
                    icon_custom_emoji_id=ce_id("close"),
                ),
            ]
        )
    else:
        rows.append(
            [
                styled_button(
                    "🔗 Hubungkan Akun",
                    callback_data="menu:link",
                    style="success",
                    icon_custom_emoji_id=ce_id("link"),
                )
            ]
        )
    rows.append(
        [
            styled_button(
                "⬅️ Kembali ke Menu Utama",
                callback_data="menu:main",
                style="danger",
                icon_custom_emoji_id=ce_id("close"),
            )
        ]
    )
    return InlineKeyboardMarkup(rows)


def build_link_prompt_keyboard() -> InlineKeyboardMarkup:
    """Tombol ajakan menautkan akun saat chat belum terhubung."""
    return InlineKeyboardMarkup(
        [
            [
                styled_button(
                    "🔗 Hubungkan Akun Sekarang",
                    callback_data="menu:link",
                    style="success",
                    icon_custom_emoji_id=ce_id("link"),
                )
            ],
            [
                styled_button(
                    "⬅️ Kembali ke Menu Utama",
                    callback_data="menu:main",
                    style="danger",
                    icon_custom_emoji_id=ce_id("close"),
                )
            ],
        ]
    )


def build_back_to_menu_keyboard() -> InlineKeyboardMarkup:
    """Tombol cepat kembali ke menu utama (merah) & deteksi lagi (hijau)."""
    return InlineKeyboardMarkup(
        [
            [
                styled_button(
                    "⬅️ Menu Utama",
                    callback_data="menu:main",
                    style="danger",
                    icon_custom_emoji_id=ce_id("close"),
                ),
                styled_button(
                    "📷 Deteksi Lagi",
                    callback_data="menu:detect",
                    style="success",
                    icon_custom_emoji_id=ce_id("detect"),
                ),
            ]
        ]
    )
