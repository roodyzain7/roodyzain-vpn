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

# Lock instalasi (audit 26 Des 2026): uninstall tidak boleh jalan
# bersamaan dengan setup.sh/alat sejenis.
RZ_LOCK_SUDAH=0
_rz_lock_holder_leluhur() {
    local lock="$1" inode pid ppid hops=0 stat_line
    inode="$(stat -c %i "$lock" 2>/dev/null)" || return 1
    [ -n "$inode" ] || return 1
    pid="$(awk -v ino=":$inode" '$2 == "FLOCK" && $6 ~ (ino "$") { print $5; exit }' /proc/locks 2>/dev/null)"
    case "$pid" in ''|*[!0-9]*) return 1 ;; esac
    [ "$pid" = "$$" ] && return 0
    ppid="$$"
    while [ "$ppid" -gt 1 ] && [ "$hops" -lt 32 ]; do
        stat_line="$(cat "/proc/$ppid/stat" 2>/dev/null)" || return 1
        stat_line="${stat_line##*) }"
        # shellcheck disable=SC2086
        set -- $stat_line
        ppid="${2:-}"
        case "$ppid" in ''|*[!0-9]*) return 1 ;; esac
        [ "$ppid" = "$pid" ] && return 0
        hops=$((hops + 1))
    done
    return 1
}
_rz_lock_install() {
    [ "${RZ_LOCK_SUDAH:-0}" = "1" ] && return 0
    [ "${RZ_LOCK_HELD:-0}" = "1" ] && { RZ_LOCK_SUDAH=1; return 0; }
    command -v flock >/dev/null 2>&1 || return 0
    local _lock="${RZ_INSTALL_LOCK:-/var/lock/roodyzain-install.lock}"
    [ -e "$_lock" ] || return 0
    ( exec {RZ_LOCK_FD}>>"$_lock" ) 2>/dev/null || return 0
    exec {RZ_LOCK_FD}>>"$_lock"
    if flock -n "$RZ_LOCK_FD"; then
        RZ_LOCK_SUDAH=1
        return 0
    fi
    if _rz_lock_holder_leluhur "$_lock"; then
        exec {RZ_LOCK_FD}>&-
        RZ_LOCK_SUDAH=1
        return 0
    fi
    exec {RZ_LOCK_FD}>&-
    return 1
}

if ! _rz_lock_install; then
    gagal "Instalasi/alat ROODYZAIN lain sedang berjalan — tunggu selesai, lalu ulangi uninstall."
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
    echo "  - Service: xray, haproxy, nginx, dropbear, openvpn, ws-stunnel, SlowDNS, Hysteria2, UDP Custom, BadVPN, sslh"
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
# Daftar lengkap (audit 26 Des 2026): dulu slowdns/hysteria2/
# udp-custom/badvpn-<port>/sslh tidak dihentikan dan unitnya tidak
# dihapus — "UNINSTALL SELESAI" tapi SlowDNS tetap pegang UDP 53
# dan service lain nyala lagi sesudah reboot. openvpn unit yang
# benar openvpn-server@server (bukan openvpn@server).
for svc in xray haproxy nginx dropbear openvpn-server@server ws-stunnel ws \
           slowdns-1ftunnel slowdns-hc-loopback slowdns-surya-loopback \
           hysteria2 udp-custom sslh \
           badvpn-7100 badvpn-7200 badvpn-7300 badvpn-7400 badvpn-7500 badvpn-7600; do
    timeout 60 systemctl stop "${svc}.service" 2>/dev/null || true
    timeout 60 systemctl disable "${svc}.service" 2>/dev/null || true
done
ok "Service dihentikan dan dinonaktifkan."

# --- 2. Hapus aturan iptables yang dibuat installer ---
if command -v iptables >/dev/null 2>&1; then
    info "Menghapus aturan iptables ROODYZAIN..."
    hapus_aturan() { # hapus_aturan <proto> <port>
        timeout 15 iptables -w 5 -D INPUT -p "$1" --dport "$2" -j ACCEPT 2>/dev/null || true
    }
    for p in 22 80 443 8080 109 143 222 444 2082 2086 2095 8443 1194 53; do hapus_aturan tcp "$p"; done
    hapus_aturan udp 53
    hapus_aturan udp 443
    hapus_aturan udp 1194
    for p in 7100 7200 7300 7400 7500 7600 36712; do hapus_aturan udp "$p"; done
    timeout 15 iptables -w 5 -t raw -D PREROUTING -p udp --dport 53 -j NOTRACK 2>/dev/null || true
    timeout 15 iptables -w 5 -t raw -D OUTPUT -p udp --sport 53 -j NOTRACK 2>/dev/null || true
    timeout 60 netfilter-persistent save >/dev/null 2>&1 || true
    ok "Aturan iptables dihapus."
fi

# --- 3. Hapus file dan direktori buatan installer ---
info "Menghapus file buatan installer..."

# Unit systemd: ws-stunnel.service selalu buatan installer; xray.service hanya
# dihapus bila unit itu mengarah ke /etc/xray/config.json (bukan unit
# bawaan installer resmi Xray yang memakai /usr/local/etc/xray).
rm -f /etc/systemd/system/ws-stunnel.service /etc/systemd/system/ws.service \
      /etc/systemd/system/slowdns-1ftunnel.service \
      /etc/systemd/system/slowdns-hc-loopback.service \
      /etc/systemd/system/slowdns-surya-loopback.service \
      /etc/systemd/system/hysteria2.service \
      /etc/systemd/system/udp-custom.service \
      /etc/systemd/system/badvpn-7100.service /etc/systemd/system/badvpn-7200.service \
      /etc/systemd/system/badvpn-7300.service /etc/systemd/system/badvpn-7400.service \
      /etc/systemd/system/badvpn-7500.service /etc/systemd/system/badvpn-7600.service
if [ -f /etc/systemd/system/xray.service ] \
    && grep -q '/etc/xray/config.json' /etc/systemd/system/xray.service 2>/dev/null; then
    rm -f /etc/systemd/system/xray.service
fi
timeout 60 systemctl daemon-reload 2>/dev/null || true
timeout 60 systemctl reset-failed 2>/dev/null || true

rm -rf /etc/xray
rm -rf /var/log/xray
rm -f /etc/haproxy/roodyzain.pem /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key
rm -f /etc/cron.d/roodyzain /etc/cron.d/roodyzain-guard
rm -f /etc/sysctl.d/99-roodyzain.conf /etc/sysctl.d/zz-roodyzain-udp-buffer.conf \
      /etc/sysctl.d/zz-roodyzain-conntrack.conf
rm -rf /usr/share/roodyzain /etc/udp-custom /etc/hysteria2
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
echo "  - Binary + keypair SlowDNS di /root/slowdns* dan /root/slowdns-surya"
echo "    (dihapus manual bila tidak mau dipakai lagi; pubkey klien menempel di situ)"
echo "  - Config haproxy/nginx/dropbear/fail2ban hasil installer + drop-in"
echo "    systemd-resolved zz-roodyzain.conf (stub DNS tetap mati)"
echo ""
echo -e "Kontak: t.me/Uudhh_bot"
