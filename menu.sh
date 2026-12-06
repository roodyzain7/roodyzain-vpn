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

clear
echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
echo -e "${HIJAU}   ROODYZAIN v${ROODYZAIN_VERSI} — Pasang ulang script project   ${RESET}"
echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
echo ""

if [ "$(id -u)" -ne 0 ]; then
    gagal "Jalankan sebagai root. Coba: sudo -i lalu bash menu.sh"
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

info "Sumber: ${REPO_DIR}/project/"
info "Tujuan: /usr/bin/"
echo ""

BERHASIL=0
GAGAL_SALIN=()

for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    nama="$(basename "$berkas")"
    if cp "$berkas" "/usr/bin/${nama}" && chmod +x "/usr/bin/${nama}"; then
        echo -e "  ${HIJAU}✔${RESET} ${nama}"
        BERHASIL=$((BERHASIL + 1))
    else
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

if [ -x /usr/bin/menu ]; then
    echo ""
    echo -e "Buka menu admin dengan perintah:  ${HIJAU}menu${RESET}"
else
    peringatan="catatan: perintah 'menu' belum ada di /usr/bin — pastikan file project/menu ada di repo."
    echo -e "${KUNING}[PERHATIAN]${RESET} ${peringatan}"
fi
echo ""
echo -e "Kontak: t.me/Uudhh_bot"
