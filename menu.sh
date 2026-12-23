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
peringatan() { echo -e "${KUNING}[PERHATIAN]${RESET} $*"; }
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
# Override mock: RZ_MENU_LOCK, RZ_MENU_LOCK_WAIT, RZ_MENU_DEST.
RZ_MENU_LOCK="${RZ_MENU_LOCK:-/var/lock/roodyzain-install.lock}"
RZ_MENU_DEST="${RZ_MENU_DEST:-/usr/bin}"
if command -v flock >/dev/null 2>&1; then
    mkdir -p "$(dirname "$RZ_MENU_LOCK")" 2>/dev/null || true
    if [ ! -w "$(dirname "$RZ_MENU_LOCK")" ]; then
        gagal "Folder lock $(dirname "$RZ_MENU_LOCK") tidak bisa ditulis — periksa /var/lock (symlink ke /run/lock), lalu ulangi menu.sh."
    fi
    exec 9>"$RZ_MENU_LOCK"
    # Coba tanpa menunggu dulu supaya pesan menunggu hanya tampil
    # bila memang ada instalasi berjalan (dulu diam 120 dtk tampak
    # nyangkut).
    if ! flock -n 9; then
        info "Instalasi ROODYZAIN sedang berjalan — menunggu lock lepas (maks ${RZ_MENU_LOCK_WAIT:-120} dtk)..."
        if ! flock -w "${RZ_MENU_LOCK_WAIT:-120}" 9; then
            gagal "Instalasi ROODYZAIN masih berjalan — tunggu selesai (tail -f /var/log/roodyzain-install.log), lalu ulangi menu.sh."
        fi
    fi
fi
mkdir -p "$RZ_MENU_DEST" 2>/dev/null || gagal "Folder tujuan ${RZ_MENU_DEST} tidak bisa dibuat/ditulis."
[ -w "$RZ_MENU_DEST" ] || gagal "Folder tujuan ${RZ_MENU_DEST} tidak bisa ditulis."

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
        gagal "project/${wajib} tidak ada/kosong di ${REPO_DIR} — repo tidak lengkap, ${RZ_MENU_DEST} tidak diubah."
    fi
done
JUMLAH_SUMBER=0
for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    JUMLAH_SUMBER=$((JUMLAH_SUMBER + 1))
    baris1="$(head -n 1 "$berkas" 2>/dev/null)"
    case "$baris1" in
        '#!'*bash*) ;;
        *) gagal "Shebang bash hilang: project/$(basename "$berkas") — ${RZ_MENU_DEST} tidak diubah. Perbaiki/unduh ulang repo." ;;
    esac
    if grep -qU "$(printf '\r')" "$berkas" 2>/dev/null; then
        gagal "File CRLF (Windows): project/$(basename "$berkas") — ${RZ_MENU_DEST} tidak diubah. Unduh ulang repo."
    fi
    if ! bash -n "$berkas" 2>/dev/null; then
        gagal "Sintaks rusak: project/$(basename "$berkas") — ${RZ_MENU_DEST} tidak diubah. Perbaiki/unduh ulang repo."
    fi
done
if [ "$JUMLAH_SUMBER" -eq 0 ]; then
    gagal "Folder project/ kosong di ${REPO_DIR} — ${RZ_MENU_DEST} tidak diubah."
fi

info "Sumber: ${REPO_DIR}/project/ (${JUMLAH_SUMBER} script, sintaks valid)"
info "Tujuan: ${RZ_MENU_DEST}/"
echo ""

BERHASIL=0
GAGAL_SALIN=()
TERPASANG=()

# Backup script lama SEBELUM menimpa (audit terminal): salin atomik
# per file saja meninggalkan campuran versi lama/baru bila gagal di
# tengah (rzlib baru + menu lama dsb). Backup di folder tujuan yang
# sama; gagal di tengah / verifikasi gagal = semua yang sudah
# tertimpa dikembalikan, yang tadinya tidak ada dihapus lagi.
# Tujuan berupa direktori juga ditolak di sini: mv tmp ke direktori
# memindahkan tmp KE DALAMNYA dan tampak sukses palsu.
DIR_BACKUP="$(mktemp -d "${RZ_MENU_DEST}/.rz-menu-backup.XXXXXX" 2>/dev/null)" \
    || gagal "Tidak bisa membuat folder backup di ${RZ_MENU_DEST} — tidak ada yang diubah."
chmod 700 "$DIR_BACKUP" 2>/dev/null || true
for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    nama="$(basename "$berkas")"
    if [ -d "${RZ_MENU_DEST}/${nama}" ]; then
        rm -rf "$DIR_BACKUP"
        gagal "${RZ_MENU_DEST}/${nama} berupa direktori — pindahkan/hapus dulu, lalu ulangi menu.sh. Tidak ada yang diubah."
    fi
    if [ -e "${RZ_MENU_DEST}/${nama}" ] || [ -L "${RZ_MENU_DEST}/${nama}" ]; then
        if ! cp -a "${RZ_MENU_DEST}/${nama}" "${DIR_BACKUP}/${nama}"; then
            rm -rf "$DIR_BACKUP"
            gagal "Backup ${RZ_MENU_DEST}/${nama} gagal — tidak ada yang diubah."
        fi
    fi
done

rollback_menu() {
    local nama gagal_pulih=0
    for nama in "${TERPASANG[@]:-}"; do
        [ -n "$nama" ] || continue
        if [ -e "${DIR_BACKUP}/${nama}" ] || [ -L "${DIR_BACKUP}/${nama}" ]; then
            mv -f "${DIR_BACKUP}/${nama}" "${RZ_MENU_DEST}/${nama}" 2>/dev/null \
                || gagal_pulih=1
        else
            rm -f "${RZ_MENU_DEST}/${nama}" 2>/dev/null || gagal_pulih=1
        fi
    done
    if [ "$gagal_pulih" = "0" ]; then
        rm -rf "$DIR_BACKUP"
        peringatan "Script lama dikembalikan seperti sebelum menu.sh jalan."
    else
        peringatan "Rollback tidak sempurna — backup script lama ada di ${DIR_BACKUP}."
    fi
}
for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    nama="$(basename "$berkas")"
    # Salin ATOMIK tmp+mv (audit terminal): tujuan tidak pernah
    # berisi script setengah tertulis bila proses putus di tengah.
    tmp_salin="$(mktemp "${RZ_MENU_DEST}/.rz-menu.XXXXXX" 2>/dev/null)"
    if [ -n "$tmp_salin" ] && cp "$berkas" "$tmp_salin" \
        && chmod 755 "$tmp_salin" && mv -f "$tmp_salin" "${RZ_MENU_DEST}/${nama}"; then
        echo -e "  ${HIJAU}✔${RESET} ${nama}"
        BERHASIL=$((BERHASIL + 1))
        TERPASANG+=("$nama")
    else
        [ -n "$tmp_salin" ] && rm -f "$tmp_salin"
        echo -e "  ${MERAH}✘${RESET} ${nama}"
        GAGAL_SALIN+=("$nama")
    fi
done

echo ""
if [ "${#GAGAL_SALIN[@]}" -gt 0 ]; then
    echo -e "${KUNING}Gagal menyalin: ${GAGAL_SALIN[*]}${RESET}" >&2
    rollback_menu
    gagal "${BERHASIL} script sempat terpasang lalu dikembalikan, ${#GAGAL_SALIN[@]} gagal."
fi

# Verifikasi akhir SEMUA script (audit terminal): dulu hanya
# menu+rzlib, script lain yang gagal terpasang lolos sebagai
# sukses. Jumlah + executable + sintaks menu/rzlib wajib cocok.
VERIFIKASI_GAGAL=0
[ "$BERHASIL" -eq "$JUMLAH_SUMBER" ] || VERIFIKASI_GAGAL=1
for nama in "${TERPASANG[@]:-}"; do
    [ -n "$nama" ] || continue
    [ -x "${RZ_MENU_DEST}/${nama}" ] && [ -s "${RZ_MENU_DEST}/${nama}" ] \
        || VERIFIKASI_GAGAL=1
done
if [ ! -x "${RZ_MENU_DEST}/menu" ] || [ ! -s "${RZ_MENU_DEST}/rzlib" ] \
    || ! bash -n "${RZ_MENU_DEST}/menu" 2>/dev/null \
    || ! bash -n "${RZ_MENU_DEST}/rzlib" 2>/dev/null; then
    VERIFIKASI_GAGAL=1
fi
if [ "$VERIFIKASI_GAGAL" = "1" ]; then
    rollback_menu
    gagal "Verifikasi gagal: script di ${RZ_MENU_DEST} tidak terpasang dengan benar (sudah dikembalikan)."
fi
rm -rf "$DIR_BACKUP"
ok "${BERHASIL} script project terpasang di ${RZ_MENU_DEST} (terverifikasi semua)."
echo ""
echo -e "Buka menu admin dengan perintah:  ${HIJAU}menu${RESET}"
echo ""
echo -e "Kontak: t.me/Uudhh_bot"
