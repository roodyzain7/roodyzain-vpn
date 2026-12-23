#!/bin/bash
#
# ROODYZAIN v1.0.0 — Pasang ulang script project/ dari repo lokal
# ================================================================
# Helper ini menyalin ulang semua file di folder project/ (menu,
# addssh, trialssh, dsb.) ke /usr/bin dan memberi hak eksekusi.
#
# Berbeda dengan installer lama, helper ini TIDAK mengunduh apa pun
# dari internet/GitHub — sumbernya murni folder repo lokal tempat
# menu.sh ini berada. Berguna setelah menarik perubahan baru ke
# folder repo, atau bila ada script di /usr/bin yang rusak/hilang.
#
# Cara pakai (sebagai root):
#   bash menu.sh              # pakai folder repo tempat file ini berada
#   bash menu.sh /path/repo   # pakai folder repo lain
#
# Kontak: t.me/Uudhh_bot

ROODYZAIN_VERSI="1.0.0"

MERAH='\e[1;31m'
HIJAU='\e[0;32m'
BIRU='\e[1;34m'
KUNING='\e[1;33m'
RESET='\e[0m'

info() { echo -e "${BIRU}[INFO]${RESET} $*"; }
ok()   { echo -e "${HIJAU}[OK]${RESET} $*"; }
gagal() { echo -e "${MERAH}[GAGAL]${RESET} $*" >&2; exit 1; }

clear 2>/dev/null || true
echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
echo -e "${HIJAU}   ROODYZAIN v${ROODYZAIN_VERSI} — Pasang ulang script project   ${RESET}"
echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
echo ""

if [ "$(id -u)" -ne 0 ]; then
    gagal "Jalankan sebagai root. Coba: sudo -i lalu bash menu.sh"
fi

# Lock instalasi yang sama dengan setup.sh (audit terminal):
# menu.sh tidak boleh menimpa /usr/bin di tengah instalasi berjalan.
if command -v flock >/dev/null 2>&1; then
    exec 9>/var/lock/roodyzain-install.lock
    if ! flock -w 120 9; then
        gagal "Instalasi ROODYZAIN sedang berjalan — tunggu selesai (tail -f /var/log/roodyzain-install.log), lalu ulangi menu.sh."
    fi
fi

# Folder repo: argumen pertama bila diberikan, kalau tidak — direktori
# tempat menu.sh ini berada.
if [ -n "${1:-}" ]; then
    REPO_DIR="$(cd "$1" 2>/dev/null && pwd)" \
        || gagal "Folder repo tidak ditemukan: $1"
else
    REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [ ! -d "${REPO_DIR}/project" ]; then
    gagal "Folder project/ tidak ditemukan di ${REPO_DIR}."
fi

# Preflight lengkap SEBELUM menimpa /usr/bin (audit 23 Des 2026):
# dulu script apa pun yang ada disalin, menu hilang hanya jadi
# catatan, dan script rusak sintaksnya ikut terpasang menimpa yang
# sehat. Sekarang: menu + rzlib wajib ada & tidak kosong, dan semua
# script lolos bash -n — gagal = tidak ada yang ditimpa.
for wajib in menu rzlib; do
    if [ ! -s "${REPO_DIR}/project/${wajib}" ]; then
        gagal "project/${wajib} tidak ada/kosong di ${REPO_DIR} — repo tidak lengkap, /usr/bin tidak diubah."
    fi
done
JUMLAH_SUMBER=0
for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    JUMLAH_SUMBER=$((JUMLAH_SUMBER + 1))
    baris1="$(head -n 1 "$berkas" 2>/dev/null)"
    case "$baris1" in
        '#!'*bash*) ;;
        *) gagal "Shebang bash hilang: project/$(basename "$berkas") — /usr/bin tidak diubah. Perbaiki/unduh ulang repo." ;;
    esac
    if grep -qU "$(printf '\r')" "$berkas" 2>/dev/null; then
        gagal "File CRLF (Windows): project/$(basename "$berkas") — /usr/bin tidak diubah. Unduh ulang repo."
    fi
    if ! bash -n "$berkas" 2>/dev/null; then
        gagal "Sintaks rusak: project/$(basename "$berkas") — /usr/bin tidak diubah. Perbaiki/unduh ulang repo."
    fi
done
if [ "$JUMLAH_SUMBER" -eq 0 ]; then
    gagal "Folder project/ kosong di ${REPO_DIR} — /usr/bin tidak diubah."
fi

info "Sumber: ${REPO_DIR}/project/ (${JUMLAH_SUMBER} script, sintaks valid)"
info "Tujuan: /usr/bin/"
echo ""

BERHASIL=0
GAGAL_SALIN=()

for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    nama="$(basename "$berkas")"
    # Salin ATOMIK tmp+mv (audit terminal): /usr/bin tidak pernah
    # berisi script setengah tertulis bila proses putus di tengah.
    tmp_salin="$(mktemp "/usr/bin/.rz-menu.XXXXXX" 2>/dev/null)"
    if [ -n "$tmp_salin" ] && cp "$berkas" "$tmp_salin" \
        && chmod 755 "$tmp_salin" && mv -f "$tmp_salin" "/usr/bin/${nama}"; then
        echo -e "  ${HIJAU}✔${RESET} ${nama}"
        BERHASIL=$((BERHASIL + 1))
    else
        [ -n "$tmp_salin" ] && rm -f "$tmp_salin"
        echo -e "  ${MERAH}✘${RESET} ${nama}"
        GAGAL_SALIN+=("$nama")
    fi
done

echo ""
if [ "${#GAGAL_SALIN[@]}" -gt 0 ]; then
    echo -e "${KUNING}Gagal menyalin: ${GAGAL_SALIN[*]}${RESET}" >&2
    gagal "${BERHASIL} script terpasang, ${#GAGAL_SALIN[@]} gagal."
fi

ok "${BERHASIL} script project terpasang di /usr/bin."

# Verifikasi akhir: menu + rzlib benar-benar terpasang & bisa jalan.
if [ ! -x /usr/bin/menu ] || [ ! -s /usr/bin/rzlib ] \
    || ! bash -n /usr/bin/menu 2>/dev/null; then
    gagal "Verifikasi gagal: /usr/bin/menu atau /usr/bin/rzlib tidak terpasang dengan benar."
fi
echo ""
echo -e "Buka menu admin dengan perintah:  ${HIJAU}menu${RESET}"
echo ""
echo -e "Kontak: t.me/Uudhh_bot"
