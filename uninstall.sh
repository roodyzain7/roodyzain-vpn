#!/bin/bash
#
# ROODYZAIN v1.0.0 — Uninstall sederhana
# =======================================
# Menghentikan + menonaktifkan service yang dipasang setup.sh, lalu
# menghapus file/direktori yang dibuat installer:
#   - /etc/xray (config + database akun)
#   - /var/log/xray
#   - sertifikat /etc/haproxy/roodyzain.{pem,crt,key}
#   - cron /etc/cron.d/roodyzain
#   - unit systemd ws-stunnel.service (dan xray.service bila mengarah ke
#     /etc/xray/config.json)
#   - script project di /usr/bin (menu, addssh, dsb.)
#   - /usr/bin/ws-stunnel (dan /usr/bin/ws.py lama), config OpenVPN server + PKI-nya, aturan
#     iptables yang dibuat installer, sysctl 99-roodyzain.conf
#
# Yang SENGAJA TIDAK dihapus: paket sistem (haproxy, nginx, xray,
# dropbear, openvpn, acme.sh), akun sistem, dan SSH server itu
# sendiri (supaya akses ke VPS tidak terputus).
#
# Cara pakai (sebagai root):
#   bash uninstall.sh          # minta konfirmasi dulu
#   bash uninstall.sh --yes    # tanpa konfirmasi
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

echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
echo -e "${HIJAU}   ROODYZAIN v${ROODYZAIN_VERSI} — Uninstall   ${RESET}"
echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
echo ""

if [ "$(id -u)" -ne 0 ]; then
    gagal "Jalankan sebagai root. Coba: sudo -i lalu bash uninstall.sh"
fi

# Daftar perintah project yang mungkin terpasang di /usr/bin — dipakai
# bila folder repo sudah tidak ada. Bila folder repo masih ada, daftar
# ini dilengkapi dari isi project/ di sana.
PERINTAH_PROYEK=(
    addss addssh addtrojan addvless addvmess
    autokill backup
    checkss checkssh checktrojan checkvless checkvmess
    dellss dellssh delltrojan dellvless dellvmess
    exp exp-warning features limitip limitipssh logclear
    manage-hostnames menu menushadowsocks menussh menutrojan menuvless
    menuvmess quota renewss renewssh renewtrojan renewvless renewvmess
    rzlib trialss trialssh trialtrojan trialvless trialvmess
)

# Lengkapi daftar dari folder repo bila masih ada di sebelah script ini.
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -d "${REPO_DIR}/project" ]; then
    for berkas in "${REPO_DIR}"/project/*; do
        [ -f "$berkas" ] || continue
        nama="$(basename "$berkas")"
        sudah_ada=false
        for lama in "${PERINTAH_PROYEK[@]}"; do
            [ "$lama" = "$nama" ] && sudah_ada=true && break
        done
        [ "$sudah_ada" = false ] && PERINTAH_PROYEK+=("$nama")
    done
fi

# --- Konfirmasi (kecuali --yes) ---
if [ "${1:-}" != "--yes" ] && [ "${1:-}" != "-y" ]; then
    echo "Yang akan dihapus:"
    echo "  - Service: xray, haproxy, nginx, dropbear, openvpn@server, ws-stunnel"
    echo "  - /etc/xray (config + database akun — TIDAK bisa dikembalikan)"
    echo "  - /var/log/xray, sertifikat ROODYZAIN, cron, script /usr/bin"
    echo ""
    read -rp "Lanjut uninstall? Semua akun VPN akan ikut terhapus. [y/N] " JAWAB
    case "$JAWAB" in
        y|Y|ya|YA) ;;
        *) echo "Dibatalkan — tidak ada yang diubah."; exit 0 ;;
    esac
    echo ""
fi

# --- 1. Hentikan + nonaktifkan service (SSH server TIDAK disentuh) ---
info "Menghentikan service..."
for svc in xray haproxy nginx dropbear openvpn@server ws-stunnel ws limitip limitquota udp badvpn; do
    systemctl stop "${svc}.service" 2>/dev/null || true
    systemctl disable "${svc}.service" 2>/dev/null || true
done
ok "Service dihentikan dan dinonaktifkan."

# --- 2. Hapus aturan iptables yang dibuat installer ---
if command -v iptables >/dev/null 2>&1; then
    info "Menghapus aturan iptables ROODYZAIN..."
    hapus_aturan() { # hapus_aturan <proto> <port>
        iptables -D INPUT -p "$1" --dport "$2" -j ACCEPT 2>/dev/null || true
    }
    for p in 22 80 443 8080 109 143 53; do hapus_aturan tcp "$p"; done
    hapus_aturan udp 53
    hapus_aturan udp 1194
    for p in 7100 7200 7300; do hapus_aturan udp "$p"; done
    netfilter-persistent save >/dev/null 2>&1 || true
    ok "Aturan iptables dihapus."
fi

# --- 3. Hapus file dan direktori buatan installer ---
info "Menghapus file buatan installer..."

# Unit systemd: ws-stunnel.service selalu buatan installer; xray.service hanya
# dihapus bila unit itu mengarah ke /etc/xray/config.json (bukan unit
# bawaan installer resmi Xray yang memakai /usr/local/etc/xray).
rm -f /etc/systemd/system/ws-stunnel.service /etc/systemd/system/ws.service
if [ -f /etc/systemd/system/xray.service ] \
    && grep -q '/etc/xray/config.json' /etc/systemd/system/xray.service 2>/dev/null; then
    rm -f /etc/systemd/system/xray.service
fi
systemctl daemon-reload 2>/dev/null || true
systemctl reset-failed 2>/dev/null || true

rm -rf /etc/xray
rm -rf /var/log/xray
rm -f /etc/haproxy/roodyzain.pem /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key
rm -f /etc/cron.d/roodyzain /etc/cron.d/roodyzain-guard
rm -f /etc/sysctl.d/99-roodyzain.conf
rm -f /usr/bin/ws-stunnel /usr/bin/ws.py
rm -f /etc/openvpn/server/server.conf
rm -rf /etc/openvpn/easy-rsa /etc/openvpn/ta.key
rm -f /var/log/openvpn-ipp.txt /var/log/openvpn-status.log

# Script project di /usr/bin.
DIHAPUS=0
for nama in "${PERINTAH_PROYEK[@]}"; do
    if [ -f "/usr/bin/${nama}" ]; then
        rm -f "/usr/bin/${nama}"
        DIHAPUS=$((DIHAPUS + 1))
    fi
done
ok "File buatan installer dihapus (${DIHAPUS} script project dari /usr/bin)."

# ------------------------------------------------------------------
echo ""
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo -e "${HIJAU}   ROODYZAIN v${ROODYZAIN_VERSI} — UNINSTALL SELESAI   ${RESET}"
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo ""
echo "Yang masih tertinggal (sengaja, hapus manual bila perlu):"
echo "  - Paket: haproxy, nginx, dropbear, openvpn, fail2ban, vnstat"
echo "  - Binary + config bawaan Xray: /usr/local/bin/xray, /usr/local/etc/xray"
echo "  - acme.sh: /root/.acme.sh (sertifikat lain di sana tetap aman)"
echo "  - SSH server tetap jalan di port 22."
echo ""
echo -e "Kontak: t.me/Uudhh_bot"
