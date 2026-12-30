"""Bot Telegram Deteksi Pelanggar Helm, Plat Nomor & Spion — Bot API v9.5 + HTML Blockquote."""

import html
import logging
import os
from pathlib import Path
from typing import Any, Dict, Optional

import httpx
from dotenv import load_dotenv
from telegram import MenuButtonCommands, Message, Update  # type: ignore[import-not-found]
from telegram.error import BadRequest  # type: ignore[import-not-found]
from telegram.ext import (  # type: ignore[import-not-found]
    Application,
    CallbackQueryHandler,
    CommandHandler,
    ContextTypes,
    MessageHandler,
    filters,
)

from annotator import (
    draw_detections_on_image,
    format_detection_rich_html,
    format_detection_summary,
)
from custom_emojis import (
    ce,
    strip_custom_emoji_tags,
    strip_keyboard_custom_emojis,
)
from keyboards import (
    build_back_to_menu_keyboard,
    build_bot_commands,
    build_history_keyboard,
    build_link_prompt_keyboard,
    build_main_menu_keyboard,
    build_post_detection_keyboard,
    build_profile_keyboard,
    build_settings_keyboard,
    build_stats_keyboard,
)

load_dotenv(Path(__file__).resolve().parent / ".env")

logging.basicConfig(
    format="%(asctime)s - %(name)s - %(levelname)s - %(message)s",
    level=logging.INFO,
)
logger = logging.getLogger(__name__)

TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "").strip()
BACKEND_BASE_URL = (
    os.getenv("BACKEND_BASE_URL") or os.getenv("BACKEND_URL") or "http://127.0.0.1:8000"
).strip().rstrip("/")
BACKEND_API_KEY = os.getenv("BACKEND_API_KEY", "").strip()
REQUEST_TIMEOUT = float(os.getenv("REQUEST_TIMEOUT_SECONDS", "30"))
APP_DOWNLOAD_URL = os.getenv(
    "APP_DOWNLOAD_URL",
    "https://github.com/Adh1mzz/Projek-Deteksi-Pelanggaran-Helm-Pengendara/releases",
).strip()

CHAT_SETTINGS: Dict[int, Dict[str, Any]] = {}
_HTTP_CLIENT: Optional[httpx.AsyncClient] = None


def _get_http_client() -> httpx.AsyncClient:
    """Reusable AsyncClient untuk koneksi cepat (keep-alive) ke backend."""
    global _HTTP_CLIENT
    if _HTTP_CLIENT is None or _HTTP_CLIENT.is_closed:
        _HTTP_CLIENT = httpx.AsyncClient(
            timeout=httpx.Timeout(REQUEST_TIMEOUT, connect=10.0),
            limits=httpx.Limits(max_connections=20, max_keepalive_connections=10),
        )
    return _HTTP_CLIENT


def _get_chat_settings(chat_id: int) -> Dict[str, Any]:
    return CHAT_SETTINGS.setdefault(
        chat_id,
        {"notifications": True, "language": "id"},
    )


def _main_menu_text(
    is_linked: bool = False,
    user_name: str = "",
    tg_name: str = "",
) -> str:
    greet_name = html.escape(user_name or tg_name or "Petugas")
    status_line = (
        f"{ce('ok', '✅')} Terverifikasi (<b>{html.escape(user_name or 'Petugas')}</b>)"
        if is_linked
        else f"{ce('loading', '⏳')} <i>Belum ditautkan (ketuk Hubungkan Akun)</i>"
    )
    return (
        f"<blockquote><b>{ce('brand', '🛡️')} MOTOCHECK BOT — ANALISIS PELANGGARAN LALU LINTAS {ce('crown', '👑')}</b>\n"
        f"┌─ {ce('wave', '👋')} Halo, <b>{greet_name}</b>\n"
        f"└─ {ce('lock', '🔐')} Status Akun: {status_line}</blockquote>\n\n"
        f"<blockquote><b>{ce('sparkle', '✨')} Layanan Tersedia</b>\n"
        f"• {ce('detect', '📷')} <b>Deteksi Foto:</b> Helm, pengendara, boncengan, TNKB &amp; spion\n"
        f"• {ce('history', '🕘')} <b>Riwayat &amp; Stats:</b> Filter Patuh/Pelanggaran &amp; ringkasan harian\n"
        f"• {ce('app', '📱')} <b>Sinkronisasi:</b> Terhubung real-time dengan aplikasi MotoCheck</blockquote>\n\n"
        f"{ce('bolt', '⚡')} Pilih tombol berwarna di bawah, atau langsung kirimkan <b>foto pengendara sepeda motor</b>."
    )


def _help_text() -> str:
    return (
        f"<blockquote><b>{ce('help', 'ℹ️')} PANDUAN PENGGUNAAN MOTOCHECK BOT</b>\n"
        f"1. Tekan <b>{ce('detect', '📷')} Deteksi Foto</b> lalu kirimkan foto pengendara motor.\n"
        "2. Hasil menampilkan hitungan akurat <b>pengendara, boncengan, helm, plat nomor, dan spion</b>.\n"
        "3. Tautkan akun lewat <b>Profil → Hubungkan Telegram</b> di aplikasi MotoCheck "
        "(1 klik tautan langsung atau <code>/hubungkan KODE</code>).</blockquote>\n\n"
        f"<blockquote expandable><b>{ce('bolt', '⚡')} Daftar Perintah Cepat</b>\n"
        "• <code>/start</code> atau <code>/menu</code> — Tampilkan menu utama\n"
        "• <code>/deteksi</code> — Mulai pemeriksaan foto\n"
        "• <code>/riwayat</code> — 5 pemeriksaan terakhir\n"
        "• <code>/profil</code> — Identitas &amp; status verifikasi akun\n"
        "• <code>/hubungkan KODE</code> — Tautkan akun via OTP 6 digit\n"
        "• <code>/bantuan</code> — Panduan lengkap</blockquote>"
    )


def _link_instruction_text() -> str:
    return (
        f"<blockquote><b>{ce('link', '🔗')} HUBUNGKAN &amp; VERIFIKASI AKUN MOTOCHECK</b>\n"
        "1. Buka aplikasi <b>MotoCheck</b> di HP/Web lalu masuk ke akun Anda.\n"
        "2. Buka tab <b>Profil → Hubungkan Telegram</b>.\n"
        "3. Ketuk <b>Buka &amp; Verifikasi di Telegram</b> (otomatis 1 klik), <i>atau</i> salin kode OTP 6 digit dan kirim:\n"
        "<code>/hubungkan 482910</code></blockquote>\n\n"
        f"Setelah terhubung, lencana <b>{ce('ok', '✅')} Terverifikasi</b> akan otomatis aktif di profil aplikasi Anda."
    )


def _main_menu_rich_html(
    is_linked: bool = False,
    user_name: str = "",
    tg_name: str = "",
) -> str:
    greet_name = html.escape(user_name or tg_name or "Petugas")
    status_cell = (
        f"<b>{ce('ok', '✅')} Terverifikasi</b> ({html.escape(user_name)})"
        if is_linked and user_name
        else (f"<b>{ce('ok', '✅')} Terverifikasi</b>" if is_linked else "<i>Belum ditautkan</i>")
    )
    return (
        f"<blockquote><b>{ce('brand', '🛡️')} MOTOCHECK BOT — ANALISIS PELANGGARAN LALU LINTAS {ce('crown', '👑')}</b><br/>"
        f"{ce('wave', '👋')} Selamat datang, <b>{greet_name}</b> • AI YOLOv11 + OCR TNKB</blockquote>"
        "<table bordered>"
        "<tr><th>LAYANAN</th><th>FUNGSI &amp; AKSES</th></tr>"
        f"<tr><td><b>{ce('lock', '🔐')} Status Akun</b></td><td>{status_cell}</td></tr>"
        f"<tr><td><b>{ce('detect', '📷')} Deteksi Foto</b></td><td>Analisis helm, jumlah pengendara, boncengan, plat nomor &amp; spion</td></tr>"
        f"<tr><td><b>{ce('history', '🕘')} Riwayat &amp; Stats</b></td><td>Filter Semua / Patuh / Pelanggaran &amp; statistik harian</td></tr>"
        f"<tr><td><b>{ce('app', '📱')} Aplikasi &amp; Tautan</b></td><td>Sinkron otomatis dengan aplikasi MotoCheck Android/Web</td></tr>"
        "</table>"
        f"<p>{ce('bolt', '⚡')} Pilih layanan melalui tombol berwarna di bawah, atau kirim langsung <b>foto pengendara sepeda motor</b> untuk diperiksa.</p>"
    )


def _help_rich_html() -> str:
    return (
        f"<p><b>{ce('help', 'ℹ️')} PANDUAN &amp; PERINTAH MOTOCHECK BOT</b></p>"
        "<table bordered>"
        "<tr><th>PERINTAH</th><th>KEGUNAAN</th></tr>"
        "<tr><td><b>/start</b> / <b>/menu</b></td><td>Tampilkan menu utama tombol berwarna</td></tr>"
        "<tr><td><b>/deteksi</b></td><td>Kirim foto motor untuk cek helm, plat, boncengan &amp; spion</td></tr>"
        "<tr><td><b>/riwayat</b></td><td>Tampilkan 5 riwayat pemeriksaan terakhir akun Anda</td></tr>"
        "<tr><td><b>/profil</b></td><td>Lihat identitas petugas &amp; status verifikasi Telegram</td></tr>"
        "<tr><td><b>/hubungkan KODE</b></td><td>Tautkan akun via kode OTP 6 digit dari aplikasi</td></tr>"
        "<tr><td><b>/bantuan</b></td><td>Tampilkan tabel panduan penggunaan bot ini</td></tr>"
        "</table>"
        f"<p>{ce('rocket', '🚀')} Atau kirimkan foto langsung ke chat tanpa perintah untuk memulai pemeriksaan cepat.</p>"
    )


def _link_instruction_rich_html() -> str:
    return (
        f"<p><b>{ce('link', '🔗')} HUBUNGKAN &amp; VERIFIKASI AKUN MOTOCHECK</b></p>"
        "<table bordered>"
        "<tr><th>LANGKAH</th><th>PANDUAN</th></tr>"
        "<tr><td><b>1. Buka Aplikasi</b></td><td>Masuk ke aplikasi <b>MotoCheck</b> di HP atau Web</td></tr>"
        "<tr><td><b>2. Menu Profil</b></td><td>Buka tab <b>Profil</b> lalu ketuk <b>Hubungkan Telegram</b></td></tr>"
        "<tr><td><b>3. Verifikasi Cepat</b></td><td>Ketuk <b>Buka Bot Telegram</b> untuk tautan 1-klik, atau kirim <code>/hubungkan KODE</code> (contoh: <code>/hubungkan 482910</code>)</td></tr>"
        "</table>"
        f"<p>Setelah berhasil, lencana <b>{ce('ok', '✅')} Terverifikasi</b> otomatis aktif di profil aplikasi Anda.</p>"
    )


async def _send_rich_api(
    chat_id: int,
    rich_html: str,
    reply_markup: Any = None,
    *,
    message_id: Optional[int] = None,
) -> tuple[bool, str]:
    """Kirim atau perbarui Rich Message Bot API (<table bordered>) via httpx keep-alive."""
    if not TELEGRAM_BOT_TOKEN:
        return False, "missing token"
    payload: Dict[str, Any] = {
        "chat_id": chat_id,
        "rich_message": {"html": rich_html},
    }
    if message_id is not None:
        payload["message_id"] = message_id
    if reply_markup is not None:
        payload["reply_markup"] = reply_markup.to_dict() if hasattr(reply_markup, "to_dict") else reply_markup

    method = "editMessageText" if message_id is not None else "sendRichMessage"
    try:
        client = _get_http_client()
        resp = await client.post(
            f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/{method}",
            json=payload,
        )
        data = resp.json()
        if resp.status_code == 200 and data.get("ok"):
            return True, ""
        return False, str(data.get("description") or f"HTTP {resp.status_code}")
    except Exception as exc:
        return False, str(exc)


async def _fetch_linked_session(chat_id: int) -> Optional[Dict[str, Any]]:
    """Ambil sesi & token akun tertaut dari backend via GET /api/v1/telegram/me/{chat_id}."""
    client = _get_http_client()
    resp = await client.get(
        f"{BACKEND_BASE_URL}/api/v1/telegram/me/{chat_id}",
        headers={"X-API-Key": BACKEND_API_KEY},
    )
    if resp.status_code == 404:
        return None
    resp.raise_for_status()
    return resp.json()


async def _send_or_edit(
    update: Update,
    text: str,
    reply_markup: Any = None,
    parse_mode: str = "HTML",
    rich_html: Optional[str] = None,
) -> None:
    chat = update.effective_chat
    if rich_html and chat:
        if update.callback_query and update.callback_query.message:
            ok, err = await _send_rich_api(
                chat.id,
                rich_html,
                reply_markup=reply_markup,
                message_id=update.callback_query.message.message_id,
            )
            if ok or "message is not modified" in err.lower():
                return
            if "emoji" in err.lower():
                ok_clean, err_clean = await _send_rich_api(
                    chat.id,
                    strip_custom_emoji_tags(rich_html),
                    reply_markup=strip_keyboard_custom_emojis(reply_markup),
                    message_id=update.callback_query.message.message_id,
                )
                if ok_clean or "message is not modified" in err_clean.lower():
                    return
            ok_new, err_new = await _send_rich_api(chat.id, rich_html, reply_markup=reply_markup)
            if ok_new:
                return
            if "emoji" in err_new.lower():
                ok_new_clean, _ = await _send_rich_api(
                    chat.id,
                    strip_custom_emoji_tags(rich_html),
                    reply_markup=strip_keyboard_custom_emojis(reply_markup),
                )
                if ok_new_clean:
                    return
            logger.warning("Fallback dari Rich API (callback): %s / %s", err, err_new)
        else:
            ok_new, err_new = await _send_rich_api(chat.id, rich_html, reply_markup=reply_markup)
            if ok_new:
                return
            if "emoji" in err_new.lower():
                ok_new_clean, _ = await _send_rich_api(
                    chat.id,
                    strip_custom_emoji_tags(rich_html),
                    reply_markup=strip_keyboard_custom_emojis(reply_markup),
                )
                if ok_new_clean:
                    return
            logger.warning("Fallback dari Rich API (send): %s", err_new)

    if update.callback_query and update.callback_query.message:
        cb_msg = update.callback_query.message
        try:
            await update.callback_query.edit_message_text(
                text=text,
                reply_markup=reply_markup,
                parse_mode=parse_mode,
            )
        except BadRequest as exc:
            err_l = str(exc).lower()
            if "message is not modified" in err_l:
                return
            safe_text = strip_custom_emoji_tags(text) if "emoji" in err_l else text
            safe_kb = strip_keyboard_custom_emojis(reply_markup) if "emoji" in err_l else reply_markup
            if "emoji" in err_l:
                try:
                    await update.callback_query.edit_message_text(
                        text=safe_text,
                        reply_markup=safe_kb,
                        parse_mode=parse_mode,
                    )
                    return
                except BadRequest:
                    pass
            if isinstance(cb_msg, Message):
                await cb_msg.reply_text(
                    text=safe_text,
                    reply_markup=safe_kb,
                    parse_mode=parse_mode,
                )
    elif update.message:
        try:
            await update.message.reply_text(
                text=text,
                reply_markup=reply_markup,
                parse_mode=parse_mode,
            )
        except BadRequest as exc:
            if "emoji" not in str(exc).lower():
                raise
            await update.message.reply_text(
                text=strip_custom_emoji_tags(text),
                reply_markup=strip_keyboard_custom_emojis(reply_markup),
                parse_mode=parse_mode,
            )


async def _safe_edit_status(
    status_msg: Message,
    text: str,
    reply_markup: Any = None,
) -> None:
    """Edit pesan status dengan fallback otomatis bila bot belum mendukung custom emoji."""
    try:
        await status_msg.edit_text(
            text,
            parse_mode="HTML",
            reply_markup=reply_markup,
        )
    except BadRequest as exc:
        if "emoji" not in str(exc).lower():
            raise
        await status_msg.edit_text(
            strip_custom_emoji_tags(text),
            parse_mode="HTML",
            reply_markup=strip_keyboard_custom_emojis(reply_markup),
        )


async def _perform_account_link(update: Update, code: str) -> None:
    """Jalankan proses penautan OTP 6 digit dari /hubungkan maupun deep-link /start <kode>."""
    chat = update.effective_chat
    tg_user = update.effective_user
    if not chat:
        return

    clean_code = code.strip()
    if not clean_code.isdigit() or len(clean_code) != 6:
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('alert', '⚠️')} Format Kode Tidak Valid</b>\n"
            "Masukkan tepat 6 digit angka OTP, contoh: <code>/hubungkan 123456</code></blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )
        return

    username = (tg_user.username or "") if tg_user else ""
    try:
        client = _get_http_client()
        resp = await client.post(
            f"{BACKEND_BASE_URL}/api/v1/telegram/link",
            headers={"X-API-Key": BACKEND_API_KEY},
            json={
                "chat_id": str(chat.id),
                "code": clean_code,
                "telegram_username": username,
            },
        )

        if resp.status_code != 200:
            detail = "Kode tautan tidak valid, sudah dipakai, atau telah kedaluwarsa."
            try:
                detail = resp.json().get("detail", detail)
            except Exception:
                pass
            await _send_or_edit(
                update,
                f"<blockquote><b>{ce('close', '❌')} Gagal Menautkan Akun</b>\n{html.escape(str(detail))}</blockquote>",
                reply_markup=build_link_prompt_keyboard(),
            )
            return

        user = resp.json().get("user", {})
        user_name = html.escape(str(user.get("name") or "Petugas"))
        user_email = html.escape(str(user.get("email") or "-"))
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('ok', '✅')} AKUN TELEGRAM TERVERIFIKASI</b>\n"
            f"Terhubung ke: <b>{user_name}</b>\n"
            f"Email: <code>{user_email}</code></blockquote>\n\n"
            "Riwayat deteksi foto, statistik, dan profil Anda kini tersinkronisasi penuh dengan aplikasi MotoCheck.",
            reply_markup=build_main_menu_keyboard(APP_DOWNLOAD_URL, is_linked=True),
            rich_html=(
                f"<p><b>{ce('ok', '✅')} AKUN TELEGRAM TERVERIFIKASI</b></p>"
                "<table bordered>"
                "<tr><th>DATA AKUN</th><th>STATUS TAUTAN</th></tr>"
                f"<tr><td><b>Nama Petugas</b></td><td>{user_name}</td></tr>"
                f"<tr><td><b>Email</b></td><td><code>{user_email}</code></td></tr>"
                "<tr><td><b>Sinkronisasi</b></td><td>Aktif penuh dengan aplikasi MotoCheck</td></tr>"
                "</table>"
                "<p>Silakan gunakan tombol berwarna di bawah atau kirim langsung foto untuk pemeriksaan.</p>"
            ),
        )
    except (httpx.RequestError, httpx.HTTPStatusError) as exc:
        logger.error("Gagal menghubungi backend saat penautan akun: %s", exc)
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('alert', '⚠️')} Koneksi Backend Bermasalah</b>\n"
            "Tidak dapat terhubung ke server MotoCheck saat ini. Coba lagi beberapa saat.</blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )


async def post_init(application: Application) -> None:
    """Daftarkan daftar perintah & tombol menu pojok kiri bawah saat startup."""
    await application.bot.set_my_commands(build_bot_commands())
    await application.bot.set_chat_menu_button(menu_button=MenuButtonCommands())
    logger.info("Command list dan Menu Button Telegram berhasil didaftarkan.")


async def post_shutdown(application: Application) -> None:
    """Tutup AsyncClient secara bersih saat bot berhenti."""
    global _HTTP_CLIENT
    if _HTTP_CLIENT and not _HTTP_CLIENT.is_closed:
        await _HTTP_CLIENT.aclose()
        _HTTP_CLIENT = None


async def start_or_menu_command(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handler /start dan /menu: dukung deep-link /start <6_digit_otp> dan tampilkan menu utama v9.5."""
    args = getattr(context, "args", None) or []
    if update.message and args:
        arg0 = args[0].strip()
        if arg0.startswith("link_"):
            arg0 = arg0[5:]
        if arg0.isdigit() and len(arg0) == 6:
            await _perform_account_link(update, arg0)
            return

    is_linked = False
    user_name = ""
    tg_user = update.effective_user
    tg_name = (tg_user.first_name or tg_user.username or "") if tg_user else ""
    chat = update.effective_chat
    if chat:
        try:
            session = await _fetch_linked_session(chat.id)
            if session:
                is_linked = True
                user_name = str((session.get("user") or {}).get("name") or "")
        except Exception:
            pass

    await _send_or_edit(
        update,
        _main_menu_text(is_linked=is_linked, user_name=user_name, tg_name=tg_name),
        reply_markup=build_main_menu_keyboard(APP_DOWNLOAD_URL, is_linked=is_linked),
        rich_html=_main_menu_rich_html(is_linked=is_linked, user_name=user_name, tg_name=tg_name),
    )


async def detect_command(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handler /deteksi: minta pengguna mengirim foto."""
    await _send_or_edit(
        update,
        f"<blockquote><b>{ce('detect', '📷')} DETEKSI FOTO MOTOCHECK</b>\n"
        "Kirimkan foto pengendara sepeda motor (JPG/PNG) langsung ke chat ini untuk analisis rinci "
        "helm, jumlah pengendara, boncengan, plat nomor, dan spion.</blockquote>",
        reply_markup=build_back_to_menu_keyboard(),
        rich_html=(
            f"<p><b>{ce('detect', '📷')} DETEKSI FOTO MOTOCHECK</b></p>"
            "<table bordered>"
            "<tr><th>OBJEK DETEKSI</th><th>YANG DIPERIKSA AI</th></tr>"
            f"<tr><td><b>{ce('ok', '✅')} Helm</b></td><td>Pakai helm vs tanpa helm (termasuk open-face)</td></tr>"
            f"<tr><td><b>{ce('profile', '👤')} Pengendara</b></td><td>Jumlah orang &amp; deteksi boncengan</td></tr>"
            f"<tr><td><b>{ce('search', '🔢')} Plat &amp; Spion</b></td><td>Pembacaan plat TNKB + kelengkapan spion</td></tr>"
            "</table>"
            f"<p>{ce('rocket', '🚀')} Kirimkan foto pengendara sepeda motor (JPG/PNG) langsung ke chat ini sekarang.</p>"
        ),
    )


async def help_command(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handler /bantuan dan /help."""
    await _send_or_edit(
        update,
        _help_text(),
        reply_markup=build_back_to_menu_keyboard(),
        rich_html=_help_rich_html(),
    )


async def history_handler(
    update: Update,
    context: ContextTypes.DEFAULT_TYPE,
    *,
    status_filter: str = "semua",
) -> None:
    """Tampilkan 5 riwayat deteksi terakhir dengan dukungan filter Semua/Patuh/Pelanggaran."""
    chat = update.effective_chat
    if not chat:
        return

    norm_filter = status_filter if status_filter in {"semua", "patuh", "pelanggaran"} else "semua"
    filter_title = {
        "semua": "SEMUA STATUS",
        "patuh": "PATUH HELM",
        "pelanggaran": "PELANGGARAN",
    }[norm_filter]

    try:
        session = await _fetch_linked_session(chat.id)
        if not session:
            await _send_or_edit(
                update,
                f"<blockquote><b>{ce('lock', '🔒')} Akun Belum Terhubung</b>\n"
                "Tautkan akun MotoCheck Anda terlebih dahulu untuk melihat riwayat pemeriksaan.</blockquote>",
                reply_markup=build_link_prompt_keyboard(),
            )
            return

        access_token = session["access_token"]
        params: Dict[str, Any] = {"limit": 5}
        if norm_filter != "semua":
            params["status"] = norm_filter
        client = _get_http_client()
        resp = await client.get(
            f"{BACKEND_BASE_URL}/api/v1/history",
            params=params,
            headers={"Authorization": f"Bearer {access_token}"},
        )
        resp.raise_for_status()
        items = resp.json().get("items", [])

        if not items:
            await _send_or_edit(
                update,
                f"<blockquote><b>{ce('history', '🕘')} Riwayat Pemeriksaan ({filter_title})</b>\n"
                "Belum ada catatan deteksi yang cocok dengan filter ini.</blockquote>",
                reply_markup=build_history_keyboard(norm_filter),
            )
            return

        rows = []
        table_rows = []
        for idx, item in enumerate(items[:5], 1):
            st = item.get("helmet_status", "unknown")
            icon = (
                f"{ce('alert', '🚨')} Pelanggaran"
                if st == "without_helmet"
                else (
                    f"{ce('ok', '✅')} Patuh"
                    if st == "with_helmet"
                    else f"{ce('loading', '⚠️')} Tidak Terdeteksi"
                )
            )
            plate = html.escape(str(item.get("plate_number") or "Plat belum terbaca"))
            riders = int(item.get("rider_count", 0))
            helm = int(item.get("helmet_count", 0))
            no_helm = int(item.get("without_helmet_count", 0))
            created = html.escape(str(item.get("created_at", ""))[:16].replace("T", " "))
            rows.append(
                f"{idx}. <b>{icon}</b> • <code>{plate}</code>\n"
                f"   Pengendara: {riders} (Helm: {helm} | Tanpa: {no_helm}) • <i>{created}</i>"
            )
            table_rows.append(
                f"<tr><td><b>#{idx} {icon}</b></td><td>Plat: <code>{plate}</code><br/>Pengendara: {riders} (Helm: {helm} | Tanpa: {no_helm})<br/><i>{created}</i></td></tr>"
            )

        text = (
            f"<blockquote><b>{ce('history', '🕘')} 5 RIWAYAT PEMERIKSAAN ({filter_title})</b></blockquote>\n\n"
            "<blockquote expandable>" + "\n\n".join(rows) + "</blockquote>"
        )
        rich_table = (
            f"<blockquote><b>{ce('history', '🕘')} 5 RIWAYAT PEMERIKSAAN ({filter_title})</b></blockquote>"
            "<table bordered>"
            "<tr><th>NO &amp; STATUS</th><th>DETAIL PEMERIKSAAN</th></tr>"
            + "".join(table_rows)
            + "</table>"
        )
        await _send_or_edit(
            update,
            text,
            reply_markup=build_history_keyboard(norm_filter),
            rich_html=rich_table,
        )
    except (httpx.RequestError, httpx.HTTPStatusError) as exc:
        logger.error("Gagal mengambil riwayat dari backend: %s", exc)
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('alert', '⚠️')} Gagal Memuat Riwayat</b>\n"
            "Server backend sedang tidak dapat dijangkau atau sesi bermasalah. Coba beberapa saat lagi.</blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )


async def stats_handler(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Tampilkan statistik pemeriksaan dari GET /api/v1/stats/summary milik akun tertaut."""
    chat = update.effective_chat
    if not chat:
        return

    try:
        session = await _fetch_linked_session(chat.id)
        if not session:
            await _send_or_edit(
                update,
                f"<blockquote><b>{ce('lock', '🔒')} Akun Belum Terhubung</b>\n"
                "Tautkan akun MotoCheck Anda terlebih dahulu untuk melihat statistik pemeriksaan.</blockquote>",
                reply_markup=build_link_prompt_keyboard(),
            )
            return

        access_token = session["access_token"]
        client = _get_http_client()
        resp = await client.get(
            f"{BACKEND_BASE_URL}/api/v1/stats/summary",
            headers={"Authorization": f"Bearer {access_token}"},
        )
        resp.raise_for_status()
        stats = resp.json()

        total_all = int(stats.get("total_inspections", 0))
        comp_all = int(stats.get("compliant_count", 0))
        viol_all = int(stats.get("violation_count", 0))
        rate_str = f"{round((comp_all / total_all) * 100)}%" if total_all > 0 else "100%"

        text = (
            f"<blockquote><b>{ce('stats', '📊')} STATISTIK PEMERIKSAAN ANDA</b>\n"
            f"• Total Pemeriksaan: <b>{total_all}</b>\n"
            f"• {ce('ok', '✅')} Patuh Helm: <b>{comp_all}</b> ({rate_str})\n"
            f"• {ce('alert', '🚨')} Pelanggaran: <b>{viol_all}</b></blockquote>\n\n"
            f"<blockquote><b>{ce('bolt', '⚡')} Ringkasan Hari Ini</b>\n"
            f"• Total Hari Ini: <b>{stats.get('today_total', 0)}</b>\n"
            f"• Patuh: <b>{stats.get('today_compliant', 0)}</b> | Pelanggaran: <b>{stats.get('today_violation', 0)}</b></blockquote>"
        )
        rich_stats = (
            f"<blockquote><b>{ce('stats', '📊')} STATISTIK PEMERIKSAAN ANDA</b></blockquote>"
            "<table bordered>"
            "<tr><th>METRIK</th><th>JUMLAH</th></tr>"
            f"<tr><td><b>{ce('filter_all', '📋')} Total Pemeriksaan</b></td><td>{total_all}</td></tr>"
            f"<tr><td><b>{ce('ok', '✅')} Patuh Helm</b></td><td>{comp_all} ({rate_str})</td></tr>"
            f"<tr><td><b>{ce('alert', '🚨')} Pelanggaran</b></td><td>{viol_all}</td></tr>"
            f"<tr><td><b>{ce('bolt', '⚡')} Hari Ini (Total)</b></td><td>{stats.get('today_total', 0)} (Patuh: {stats.get('today_compliant', 0)} | Langgar: {stats.get('today_violation', 0)})</td></tr>"
            "</table>"
        )
        await _send_or_edit(
            update,
            text,
            reply_markup=build_stats_keyboard(),
            rich_html=rich_stats,
        )
    except (httpx.RequestError, httpx.HTTPStatusError) as exc:
        logger.error("Gagal mengambil statistik dari backend: %s", exc)
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('alert', '⚠️')} Gagal Memuat Statistik</b>\n"
            "Tidak dapat terhubung ke Backend API. Coba lagi beberapa saat.</blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )


async def profile_handler(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Tampilkan profil akun & status verifikasi Telegram dari GET /api/v1/profile."""
    chat = update.effective_chat
    if not chat:
        return

    try:
        session = await _fetch_linked_session(chat.id)
        if not session:
            await _send_or_edit(
                update,
                f"<blockquote><b>{ce('lock', '🔒')} Akun Belum Terhubung</b>\n"
                "Tautkan akun MotoCheck Anda terlebih dahulu untuk melihat profil.</blockquote>",
                reply_markup=build_link_prompt_keyboard(),
            )
            return

        access_token = session["access_token"]
        client = _get_http_client()
        resp = await client.get(
            f"{BACKEND_BASE_URL}/api/v1/profile",
            headers={"Authorization": f"Bearer {access_token}"},
        )
        resp.raise_for_status()
        user = resp.json()

        tg_user = str(user.get("telegram_username") or "").strip()
        tg_badge = (
            f"{ce('ok', '✅')} Terverifikasi (@{html.escape(tg_user)})"
            if tg_user
            else f"{ce('ok', '✅')} Terverifikasi"
        )

        text = (
            f"<blockquote><b>{ce('profile', '👤')} PROFIL AKUN MOTOCHECK</b>\n"
            f"• Status Telegram: <b>{tg_badge}</b>\n"
            f"• Nama: <b>{html.escape(str(user.get('name') or '-'))}</b>\n"
            f"• Email: <code>{html.escape(str(user.get('email') or '-'))}</code>\n"
            f"• Jabatan: {html.escape(str(user.get('role') or 'Petugas Lapangan'))}\n"
            f"• Lokasi Tugas: {html.escape(str(user.get('location') or '-'))}\n"
            f"• Total Pemeriksaan: <b>{user.get('total_inspections', 0)}</b></blockquote>"
        )
        rich_prof = (
            f"<p><b>{ce('profile', '👤')} PROFIL AKUN MOTOCHECK</b></p>"
            "<table bordered>"
            "<tr><th>DATA PROFIL</th><th>KETERANGAN</th></tr>"
            f"<tr><td><b>Status Telegram</b></td><td><b>{tg_badge}</b></td></tr>"
            f"<tr><td><b>Nama</b></td><td>{html.escape(str(user.get('name') or '-'))}</td></tr>"
            f"<tr><td><b>Email</b></td><td><code>{html.escape(str(user.get('email') or '-'))}</code></td></tr>"
            f"<tr><td><b>Jabatan</b></td><td>{html.escape(str(user.get('role') or 'Petugas Lapangan'))}</td></tr>"
            f"<tr><td><b>Lokasi Tugas</b></td><td>{html.escape(str(user.get('location') or '-'))}</td></tr>"
            f"<tr><td><b>Total Pemeriksaan</b></td><td>{user.get('total_inspections', 0)}</td></tr>"
            "</table>"
        )
        await _send_or_edit(
            update,
            text,
            reply_markup=build_profile_keyboard(is_linked=True),
            rich_html=rich_prof,
        )
    except (httpx.RequestError, httpx.HTTPStatusError) as exc:
        logger.error("Gagal mengambil profil dari backend: %s", exc)
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('alert', '⚠️')} Gagal Memuat Profil</b>\n"
            "Tidak dapat terhubung ke Backend API. Coba lagi beberapa saat.</blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )


async def link_command(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handler /hubungkan <kode_6_digit> untuk menautkan chat_id ke akun backend."""
    if not update.message or not update.effective_chat:
        return

    args = context.args or []
    if not args:
        await _send_or_edit(
            update,
            _link_instruction_text(),
            reply_markup=build_back_to_menu_keyboard(),
            rich_html=_link_instruction_rich_html(),
        )
        return

    await _perform_account_link(update, args[0])


async def handle_callback_query(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Satu CallbackQueryHandler untuk seluruh tombol menu, profil, dan pengaturan."""
    query = update.callback_query
    if not query:
        return
    await query.answer()

    data = query.data or ""
    chat = update.effective_chat
    if not chat:
        return

    if data == "menu:main":
        await start_or_menu_command(update, context)
    elif data == "menu:detect":
        await detect_command(update, context)
    elif data == "menu:history":
        await history_handler(update, context, status_filter="semua")
    elif data.startswith("history:filter:"):
        chosen = data.split(":", 2)[2].strip().lower()
        await history_handler(update, context, status_filter=chosen)
    elif data == "menu:link":
        await _send_or_edit(
            update,
            _link_instruction_text(),
            reply_markup=build_back_to_menu_keyboard(),
            rich_html=_link_instruction_rich_html(),
        )
    elif data == "menu:stats":
        await stats_handler(update, context)
    elif data == "menu:help":
        await help_command(update, context)
    elif data == "menu:profile":
        await profile_handler(update, context)
    elif data == "profile:unlink":
        try:
            client = _get_http_client()
            await client.post(
                f"{BACKEND_BASE_URL}/api/v1/telegram/unlink-chat",
                headers={"X-API-Key": BACKEND_API_KEY},
                json={"chat_id": str(chat.id)},
            )
            await _send_or_edit(
                update,
                f"<blockquote><b>{ce('close', '🔌')} Tautan Akun Diputuskan</b>\n"
                "Akun Telegram Anda telah diputus dari MotoCheck. Anda dapat menautkan ulang kapan saja.</blockquote>",
                reply_markup=build_main_menu_keyboard(APP_DOWNLOAD_URL, is_linked=False),
                rich_html=_main_menu_rich_html(is_linked=False),
            )
        except Exception as exc:
            logger.error("Gagal memutuskan tautan akun: %s", exc)
            await _send_or_edit(
                update,
                f"<blockquote><b>{ce('alert', '⚠️')} Gagal Memutuskan Tautan</b>\nSilakan coba lagi beberapa saat.</blockquote>",
                reply_markup=build_back_to_menu_keyboard(),
            )
    elif data == "menu:settings":
        st = _get_chat_settings(chat.id)
        notif_lbl = f"{ce('notif_on', '🔔')} Aktif" if st["notifications"] else f"{ce('notif_off', '🔕')} Mati"
        lang_lbl = "Indonesia 🇮🇩" if st["language"] == "id" else "English 🇬🇧"
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('settings', '⚙️')} PENGATURAN BOT</b>\nSesuaikan preferensi notifikasi dan bahasa tampilan Anda:</blockquote>",
            reply_markup=build_settings_keyboard(
                notifications_enabled=st["notifications"],
                language=st["language"],
            ),
            rich_html=(
                f"<p><b>{ce('settings', '⚙️')} PENGATURAN BOT MOTOCHECK</b></p>"
                "<table bordered>"
                "<tr><th>OPSI</th><th>STATUS SAAT INI</th></tr>"
                f"<tr><td><b>Notifikasi</b></td><td>{notif_lbl}</td></tr>"
                f"<tr><td><b>Bahasa</b></td><td>{lang_lbl}</td></tr>"
                "</table>"
                "<p>Ketuk tombol di bawah untuk mengubah pengaturan.</p>"
            ),
        )
    elif data == "settings:toggle_notif":
        st = _get_chat_settings(chat.id)
        st["notifications"] = not st["notifications"]
        notif_lbl = f"{ce('notif_on', '🔔')} Aktif" if st["notifications"] else f"{ce('notif_off', '🔕')} Mati"
        lang_lbl = "Indonesia 🇮🇩" if st["language"] == "id" else "English 🇬🇧"
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('settings', '⚙️')} PENGATURAN BOT</b>\nPreferensi notifikasi berhasil diperbarui.</blockquote>",
            reply_markup=build_settings_keyboard(
                notifications_enabled=st["notifications"],
                language=st["language"],
            ),
            rich_html=(
                f"<p><b>{ce('settings', '⚙️')} PENGATURAN BOT MOTOCHECK</b></p>"
                "<table bordered>"
                "<tr><th>OPSI</th><th>STATUS TERBARU</th></tr>"
                f"<tr><td><b>Notifikasi</b></td><td>{notif_lbl}</td></tr>"
                f"<tr><td><b>Bahasa</b></td><td>{lang_lbl}</td></tr>"
                "</table>"
                "<p>Preferensi notifikasi berhasil diperbarui.</p>"
            ),
        )
    elif data == "settings:toggle_lang":
        st = _get_chat_settings(chat.id)
        st["language"] = "en" if st["language"] == "id" else "id"
        notif_lbl = f"{ce('notif_on', '🔔')} Aktif" if st["notifications"] else f"{ce('notif_off', '🔕')} Mati"
        lang_lbl = "Indonesia 🇮🇩" if st["language"] == "id" else "English 🇬🇧"
        await _send_or_edit(
            update,
            f"<blockquote><b>{ce('settings', '⚙️')} PENGATURAN BOT</b>\nPreferensi bahasa berhasil diperbarui.</blockquote>",
            reply_markup=build_settings_keyboard(
                notifications_enabled=st["notifications"],
                language=st["language"],
            ),
            rich_html=(
                f"<p><b>{ce('settings', '⚙️')} PENGATURAN BOT MOTOCHECK</b></p>"
                "<table bordered>"
                "<tr><th>OPSI</th><th>STATUS TERBARU</th></tr>"
                f"<tr><td><b>Notifikasi</b></td><td>{notif_lbl}</td></tr>"
                f"<tr><td><b>Bahasa</b></td><td>{lang_lbl}</td></tr>"
                "</table>"
                "<p>Preferensi bahasa berhasil diperbarui.</p>"
            ),
        )


async def handle_photo(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Terima foto, kirim ke backend (POST /api/v1/detect bila tertaut, atau POST /detect), balas hasil HTML blockquote."""
    if not update.message or not update.message.photo or not update.effective_chat:
        return

    status_text = (
        f"<blockquote><b>{ce('loading', '⏳')} Menganalisis Foto...</b>\n"
        "Sedang memeriksa helm, jumlah pengendara, boncengan, plat nomor, dan spion.</blockquote>"
    )
    try:
        status_msg = await update.message.reply_text(status_text, parse_mode="HTML")
    except BadRequest as exc:
        if "emoji" not in str(exc).lower():
            raise
        status_msg = await update.message.reply_text(
            strip_custom_emoji_tags(status_text),
            parse_mode="HTML",
        )

    try:
        photo = update.message.photo[-1]
        tg_file = await context.bot.get_file(photo.file_id)
        image_bytes = bytes(await tg_file.download_as_bytearray())

        session = None
        try:
            session = await _fetch_linked_session(update.effective_chat.id)
        except Exception:
            session = None

        client = _get_http_client()
        if session and session.get("access_token"):
            resp = await client.post(
                f"{BACKEND_BASE_URL}/api/v1/detect",
                headers={"Authorization": f"Bearer {session['access_token']}"},
                files={"file": ("telegram_photo.jpg", image_bytes, "image/jpeg")},
                data={"notes": "Dikirim via Bot Telegram", "source": "telegram"},
            )
        else:
            resp = await client.post(
                f"{BACKEND_BASE_URL}/detect",
                headers={"X-API-Key": BACKEND_API_KEY},
                files={"file": ("telegram_photo.jpg", image_bytes, "image/jpeg")},
            )

        if resp.status_code == 401:
            await _safe_edit_status(
                status_msg,
                f"<blockquote><b>{ce('alert', '⚠️')} Sesi atau API Key Tidak Valid</b>\nSilakan tautkan ulang akun Anda.</blockquote>",
                reply_markup=build_link_prompt_keyboard(),
            )
            return
        if resp.status_code == 400:
            detail = html.escape(str(resp.json().get("detail", "Foto tidak valid.")))
            await _safe_edit_status(
                status_msg,
                f"<blockquote><b>{ce('close', '❌')} Foto Ditolak</b>\n{detail}</blockquote>",
                reply_markup=build_back_to_menu_keyboard(),
            )
            return
        if resp.status_code != 200:
            await _safe_edit_status(
                status_msg,
                f"<blockquote><b>{ce('alert', '⚠️')} Gangguan Server (HTTP {resp.status_code})</b>\nSilakan coba lagi beberapa saat.</blockquote>",
                reply_markup=build_back_to_menu_keyboard(),
            )
            return

        result = resp.json()
        summary_html = format_detection_summary(result)
        rich_summary_html = format_detection_rich_html(result)
        annotated_bytes = draw_detections_on_image(image_bytes, result.get("detections", []))
        menu_kb = build_post_detection_keyboard(APP_DOWNLOAD_URL)

        await status_msg.delete()
        if TELEGRAM_BOT_TOKEN:
            photo_caption = f"<b>{ce('detect', '🖼️')} Visualisasi Deteksi MotoCheck</b>"
            try:
                await update.message.reply_photo(
                    photo=annotated_bytes,
                    caption=photo_caption,
                    parse_mode="HTML",
                )
            except BadRequest as exc:
                if "emoji" not in str(exc).lower():
                    raise
                await update.message.reply_photo(
                    photo=annotated_bytes,
                    caption=strip_custom_emoji_tags(photo_caption),
                    parse_mode="HTML",
                )

            ok_rich, err_rich = await _send_rich_api(
                update.effective_chat.id,
                rich_summary_html,
                reply_markup=menu_kb,
            )
            if not ok_rich and "emoji" in err_rich.lower():
                ok_rich, _ = await _send_rich_api(
                    update.effective_chat.id,
                    strip_custom_emoji_tags(rich_summary_html),
                    reply_markup=strip_keyboard_custom_emojis(menu_kb),
                )
            if not ok_rich:
                try:
                    await update.message.reply_text(
                        summary_html,
                        parse_mode="HTML",
                        reply_markup=menu_kb,
                    )
                except BadRequest as exc:
                    if "emoji" not in str(exc).lower():
                        raise
                    await update.message.reply_text(
                        strip_custom_emoji_tags(summary_html),
                        parse_mode="HTML",
                        reply_markup=strip_keyboard_custom_emojis(menu_kb),
                    )
        else:
            try:
                await update.message.reply_photo(
                    photo=annotated_bytes,
                    caption=summary_html[:1024],
                    parse_mode="HTML",
                    reply_markup=menu_kb,
                )
            except BadRequest as exc:
                if "emoji" not in str(exc).lower():
                    raise
                await update.message.reply_photo(
                    photo=annotated_bytes,
                    caption=strip_custom_emoji_tags(summary_html)[:1024],
                    parse_mode="HTML",
                    reply_markup=strip_keyboard_custom_emojis(menu_kb),
                )

    except httpx.TimeoutException:
        await _safe_edit_status(
            status_msg,
            f"<blockquote><b>{ce('loading', '⏱️')} Waktu Koneksi Habis</b>\nServer backend membutuhkan waktu terlalu lama. Coba kirim ulang foto.</blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )
    except httpx.RequestError as exc:
        logger.error("Koneksi ke backend gagal: %s", exc)
        await _safe_edit_status(
            status_msg,
            f"<blockquote><b>{ce('alert', '⚠️')} Gagal Terhubung ke Backend</b>\nPastikan server API MotoCheck sedang aktif.</blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )
    except Exception as exc:
        logger.exception("Kesalahan tidak terduga saat memproses foto: %s", exc)
        await _safe_edit_status(
            status_msg,
            f"<blockquote><b>{ce('close', '❌')} Gagal Memproses Foto</b>\n{html.escape(str(exc))}</blockquote>",
            reply_markup=build_back_to_menu_keyboard(),
        )


async def handle_non_photo(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Beritahu user jika mengirim teks bukan perintah/foto dan tampilkan tombol menu."""
    if not update.message:
        return
    await _send_or_edit(
        update,
        f"<blockquote><b>{ce('detect', '📷')} Kirim Foto Pengendara Motor</b>\n"
        "Silakan kirimkan foto pengendara motor untuk dideteksi, atau pilih layanan melalui tombol di bawah ini.</blockquote>",
        reply_markup=build_main_menu_keyboard(APP_DOWNLOAD_URL),
    )


def validate_bot_config() -> None:
    """Pastikan token bot dan API key backend terisi dengan nilai yang valid."""
    if not TELEGRAM_BOT_TOKEN or "GANTI_DENGAN_TOKEN" in TELEGRAM_BOT_TOKEN:
        raise RuntimeError(
            "TELEGRAM_BOT_TOKEN belum dikonfigurasi pada telegram_bot/.env."
        )
    if not BACKEND_API_KEY or BACKEND_API_KEY in {
        "rahasia-deteksi-helm-2026",
        "ganti-dengan-api-key",
    }:
        raise RuntimeError(
            "BACKEND_API_KEY belum dikonfigurasi atau masih memakai nilai default berbahaya."
        )


def main() -> None:
    validate_bot_config()

    app = (
        Application.builder()
        .token(TELEGRAM_BOT_TOKEN)
        .post_init(post_init)
        .post_shutdown(post_shutdown)
        .build()
    )
    app.add_handler(CommandHandler(["start", "menu"], start_or_menu_command))
    app.add_handler(CommandHandler("deteksi", detect_command))
    app.add_handler(CommandHandler("riwayat", history_handler))
    app.add_handler(CommandHandler("profil", profile_handler))
    app.add_handler(CommandHandler(["bantuan", "help"], help_command))
    app.add_handler(CommandHandler("hubungkan", link_command))
    app.add_handler(CallbackQueryHandler(handle_callback_query))
    app.add_handler(MessageHandler(filters.PHOTO, handle_photo))
    app.add_handler(MessageHandler(~filters.PHOTO & ~filters.COMMAND, handle_non_photo))

    logger.info("Bot Telegram v9.5 berjalan, terhubung ke backend: %s", BACKEND_BASE_URL)
    app.run_polling(allowed_updates=Update.ALL_TYPES)


if __name__ == "__main__":
    main()
