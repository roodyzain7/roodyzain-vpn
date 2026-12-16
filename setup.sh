#!/bin/bash
#
# ROODYZAIN v1.0.0 — Installer panel VPN (Xray / SSH / OpenVPN)
# ==============================================================
# Installer asli, ditulis dari nol untuk Ubuntu 20.04 / 22.04
# (Debian 12 didukung eksperimental sejak 10 Des 2026 — hanya gate OS
# yang dibuka, paket-paketnya sama dan tersedia di repo Debian).
# Semua file konfigurasi disalin dari folder repo lokal tempat
# setup.sh ini berada (fodder/ dan project/) — TIDAK ada unduhan
# script dari GitHub. Yang diunduh dari internet saat instalasi
# hanyalah:
#   - Xray core, lewat script instal resmi XTLS
#     (github.com/XTLS/Xray-install)
#   - acme.sh, lewat installer resminya (get.acme.sh)
#   - paket-paket sistem lewat apt (repo Ubuntu)
# Tidak ada phone-home. Notifikasi Telegram bersifat opsional (nonaktif
# sampai pemilik mengisinya via `settelegram`) — token hanya tersimpan
# di /etc/xray/telegram.conf (mode 600) di VPS pemilik, bukan di repo.
# Instalasi diproteksi password (hanya HASH SHA-256 password yang
# disimpan di setup.sh, bukan password-nya) — password asli hanya
# diketahui pemilik.
#
# Cara pakai:
#   bash setup.sh            (sebagai root, di dalam folder repo)
# Saat instalasi, Anda memilih 2 cara:
#   [1] Install di balik layar (background) — instalasi jalan di
#       screen/nohup dan terus berjalan meski SSH/internet putus.
#       Pantau lewat: tail -f /var/log/roodyzain-install.log
#   [2] Install manual (foreground) — instalasi jalan di terminal
#       seperti biasa; jangan tutup SSH sampai selesai.
#
# Setelah selesai, ketik:  menu
# Kontak: t.me/Uudhh_bot

ROODYZAIN_VERSI="1.0.0"

# Lock anti install dobel (16 Des 2026): dua installer bersamaan berebut
# lock dpkg/config dan tampak macet. Yang kedua langsung gagal jelas.
# Anak background (--background-run, penanda RZ_LOCK_HELD) mengambil
# lock sendiri dengan menunggu induk exit (maks 30 dtk): jalur screen
# tidak mewarisi fd 9 (sesi dibuat server screen); anak nohup membuka
# ulang fd 9 jadi sama-sama menunggu induk exit. Tanpa ini lock terlepas begitu
# induk exit dan install dobel selama background jalan tidak ditolak.
# Lock hanya untuk root — non-root ditolak cek root di bawah dengan
# pesan yang benar, bukan pesan lock menyesatkan.
if [ "$(id -u)" -eq 0 ] && command -v flock >/dev/null 2>&1; then
    exec 9>/var/lock/roodyzain-install.lock
    if [ -n "${RZ_LOCK_HELD:-}" ]; then
        flock -w 30 9 || { echo "Instalasi ROODYZAIN lain sedang berjalan." | tee -a /var/log/roodyzain-install.log >&2; exit 1; }
    elif ! flock -n 9; then
        echo "Instalasi ROODYZAIN lain sedang berjalan. Tunggu selesai (tail -f /var/log/roodyzain-install.log), jangan jalankan dua kali." >&2
        exit 1
    fi
fi

# Non-interaktif GLOBAL (13 Des 2026): semua apt/dpkg/debconf di seluruh
# instalasi tidak boleh menampilkan dialog — dialog menggantung instalasi
# background yang tidak ada yang menjawabnya (kasus iptables-persistent
# "Save current IPv4 rules?" saat tes 13 Des 2026 01:39 WIB). Fungsi apt()
# tetap mengatur ini juga per-panggilan; export ini sabuk pengaman untuk
# pemanggilan apt/dpkg lain di script.
export DEBIAN_FRONTEND=noninteractive

# ------------------------------------------------------------------
# Warna + pesan
# ------------------------------------------------------------------
MERAH='\e[1;31m'
HIJAU='\e[0;32m'
KUNING='\e[1;33m'
BIRU='\e[1;34m'
UNGU='\e[1;35m'
RESET='\e[0m'

info()  { echo -e "${BIRU}[INFO]${RESET} $*"; }
ok()    { echo -e "${HIJAU}[OK]${RESET} $*"; }
peringatan() { echo -e "${KUNING}[PERHATIAN]${RESET} $*"; }
gagal() {
    echo -e "${MERAH}[GAGAL]${RESET} $*" >&2
    exit 1
}

judul() {
    echo ""
    echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
    echo -e "${HIJAU}  $*${RESET}"
    echo -e "${BIRU}══════════════════════════════════════════════════════════════${RESET}"
}

# ------------------------------------------------------------------
# Password instalasi (izin pemilik)
# ------------------------------------------------------------------
# Installer hanya jalan bila password instalasi benar. Yang disimpan
# di bawah adalah HASH SHA-256 password (bukan password-nya) — password
# asli hanya diketahui pemilik. 3x salah -> instalasi berhenti.
RZ_INSTALL_PASS_HASH="b9ed102c0c123f8115d90e7c8a531c87f6164f048335b4ac28a09e6c19f647fb"

cek_password_install() {
    local percobaan=0
    local masukan=""
    local hash_masukan=""
    while [ "$percobaan" -lt 3 ]; do
        percobaan=$((percobaan + 1))
        printf "Password instalasi: "
        IFS= read -rs masukan || true
        echo ""
        hash_masukan="$(printf '%s' "$masukan" | sha256sum | cut -d' ' -f1)"
        masukan=""
        if [ "$hash_masukan" = "$RZ_INSTALL_PASS_HASH" ]; then
            ok "Password benar."
            return 0
        fi
        peringatan "Password salah ($percobaan/3)."
    done
    gagal "Password instalasi salah 3x. Hubungi pemilik script untuk izin instalasi."
}

# Direktori repo = direktori tempat setup.sh ini berada.
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Mode install di balik layar: setup.sh dijalankan ulang dengan
# --background-run setelah semua input interaktif (password + domain)
# dikumpulkan di foreground. Di mode ini prompt dilewati, domain
# diambil dari env (RZ_DOMAIN / RZ_DOMAIN_DNSTT / RZ_REPO_DIR), dan
# semua output dicatat ke /var/log/roodyzain-install.log (tetap tampil
# di screen bila ada). SSH putus / internet mati tidak menghentikan
# instalasi karena prosesnya terlepas dari terminal (screen/nohup).
RZ_BG_RUN=0
LOG_INSTALL="/var/log/roodyzain-install.log"
if [ "${1:-}" = "--background-run" ]; then
    RZ_BG_RUN=1
    DOMAIN="${RZ_DOMAIN:-}"
    DOMAIN_DNSTT="${RZ_DOMAIN_DNSTT:-}"
    [ -n "${RZ_REPO_DIR:-}" ] && REPO_DIR="$RZ_REPO_DIR"
    [ -n "$DOMAIN" ] || gagal "Mode background butuh RZ_DOMAIN — jalankan setup.sh biasa lalu pilih install di balik layar."
    [ -n "$DOMAIN_DNSTT" ] || DOMAIN_DNSTT="slow.${DOMAIN}"
    exec > >(tee -a "$LOG_INSTALL") 2>&1
    info "Mode background: log dicatat ke $LOG_INSTALL"
fi

# Berhenti bila ada perintah penting yang gagal.
set -e
set -o pipefail

# ------------------------------------------------------------------
# 1. Harus root, harus Ubuntu 20.04 / 22.04
# ------------------------------------------------------------------
judul "ROODYZAIN v${ROODYZAIN_VERSI} — Installer Panel VPN"

if [ "$(id -u)" -ne 0 ]; then
    gagal "Jalankan sebagai root. Coba: sudo -i lalu bash setup.sh"
fi

if [ -f /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
else
    gagal "Tidak bisa membaca /etc/os-release — OS tidak dikenali."
fi

if [ "${ID:-}" != "ubuntu" ] && [ "${ID:-}" != "debian" ]; then
    gagal "Installer ini hanya untuk Ubuntu/Debian (terdeteksi: ${ID:-?} ${VERSION_ID:-?})."
fi

case "${ID:-}-${VERSION_ID:-}" in
    ubuntu-20.04|ubuntu-22.04)
        ok "Ubuntu ${VERSION_ID} terdeteksi."
        ;;
    debian-12)
        ok "Debian ${VERSION_ID} terdeteksi (dukungan eksperimental — dites di VPS 126)."
        ;;
    *)
        gagal "OS ${ID:-?} ${VERSION_ID:-?} belum didukung. Pakai Ubuntu 20.04/22.04 atau Debian 12."
        ;;
esac

# Password instalasi dicek di awal, sebelum ada yang diubah di sistem.
# Di mode background password sudah dicek di foreground sebelum detach.
if [ "$RZ_BG_RUN" = "0" ]; then
    cek_password_install
fi

# Self-bootstrap: bila setup.sh dijalankan sendirian tanpa folder repo
# (mis. hanya setup.sh yang diunduh, fodder/ tidak ada), unduh repo
# lengkap dari GitHub supaya instalasi tetap jalan tanpa halangan.
# URL repo: https://github.com/roodyzain7/roodyzain-vpn
# Bila unduhan gagal, lanjut ke pengecekan file biasa yang akan
# menampilkan pesan error yang jelas.
if [ "$RZ_BG_RUN" = "0" ] && [ ! -f "${REPO_DIR}/fodder/xray/xray.json" ]; then
    info "Folder fodder/ tidak ditemukan — mengunduh repo lengkap dari GitHub..."
    _BOOTSTRAP_DIR="$(mktemp -d /tmp/roodyzain-bootstrap.XXXXXX 2>/dev/null)"
    if [ -n "${_BOOTSTRAP_DIR}" ] \
        && curl -fsSL --max-time 120 -o "${_BOOTSTRAP_DIR}/repo.tar.gz" "https://github.com/roodyzain7/roodyzain-vpn/archive/refs/heads/main.tar.gz" \
        && tar xzf "${_BOOTSTRAP_DIR}/repo.tar.gz" -C "${_BOOTSTRAP_DIR}" \
        && [ -f "${_BOOTSTRAP_DIR}/roodyzain-vpn-main/fodder/xray/xray.json" ]; then
        REPO_DIR="${_BOOTSTRAP_DIR}/roodyzain-vpn-main"
        ok "Repo lengkap terunduh ke ${REPO_DIR}."
    else
        peringatan "Gagal mengunduh repo lengkap — lanjut dengan pengecekan file biasa."
        [ -n "${_BOOTSTRAP_DIR}" ] && rm -rf "${_BOOTSTRAP_DIR}"
    fi
    unset _BOOTSTRAP_DIR
fi

# ------------------------------------------------------------------
# 2. Pastikan file repo yang dibutuhkan ada (sebelum mengubah apa pun)
# ------------------------------------------------------------------
FILE_WAJIB=(
    "fodder/Haproxy/haproxy.cfg"
    "fodder/nginx/nginx.conf"
    "fodder/nginx/xray.conf"
    "fodder/xray/xray.json"
    "fodder/websocket/ws-stunnel"
)

YANG_HILANG=()
for berkas in "${FILE_WAJIB[@]}"; do
    if [ ! -f "${REPO_DIR}/${berkas}" ]; then
        YANG_HILANG+=("${berkas}")
    fi
done

if [ "${#YANG_HILANG[@]}" -gt 0 ]; then
    echo -e "${MERAH}File berikut tidak ditemukan di folder repo (${REPO_DIR}):${RESET}" >&2
    printf '  - %s\n' "${YANG_HILANG[@]}" >&2
    gagal "Lengkapi dulu isi folder fodder/ sebelum instalasi."
fi

if [ ! -d "${REPO_DIR}/project" ]; then
    gagal "Folder project/ tidak ditemukan di ${REPO_DIR}."
fi

ok "Semua file repo yang dibutuhkan tersedia."

# ------------------------------------------------------------------
# 3. Minta domain + validasi, lalu domain DNSTT
# ------------------------------------------------------------------
# Di mode background bagian ini dilewati — domain sudah dibawa dari
# env (RZ_DOMAIN / RZ_DOMAIN_DNSTT) yang dikumpulkan di foreground.
if [ "$RZ_BG_RUN" = "0" ]; then
IP_VPS="$(curl -fsS --max-time 10 https://ipinfo.io/ip 2>/dev/null || true)"
if [ -z "$IP_VPS" ]; then
    IP_VPS="$(curl -fsS --max-time 10 https://ifconfig.me 2>/dev/null || true)"
fi
[ -n "$IP_VPS" ] && info "IP publik VPS ini: ${IP_VPS}"

DOMAIN=""
while [ -z "$DOMAIN" ]; do
    # Berhenti bila stdin habis/tertutup (EOF) — tanpa ini, read gagal
    # terus dan loop muter 100% CPU selamanya (bug yang sama seperti
    # rz_prompt_user/rz_prompt_days di rzlib, 13 Des 2026).
    if ! read -rp "Masukkan domain utama (contoh: sg.contoh.com): " DOMAIN; then
        gagal "Input dibatalkan (stdin tertutup). Jalankan setup.sh di terminal interaktif."
    fi
    DOMAIN="$(echo "$DOMAIN" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    if ! [[ "$DOMAIN" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$ ]]; then
        peringatan "Format domain tidak valid: '${DOMAIN}'. Coba lagi."
        DOMAIN=""
        continue
    fi
    # getent dibungkus timeout 10 detik — DNS lambat/mati tidak boleh
    # menggantung instalasi (ditemukan saat audit install ulang 12 Des).
    IP_DOMAIN="$(timeout 10 getent hosts "$DOMAIN" 2>/dev/null | awk '{print $1}' | head -n 1)"
    if [ -n "$IP_DOMAIN" ] && [ -n "$IP_VPS" ] && [ "$IP_DOMAIN" != "$IP_VPS" ]; then
        peringatan "Domain ${DOMAIN} mengarah ke ${IP_DOMAIN}, bukan ke IP VPS ini (${IP_VPS})."
        peringatan "Sertifikat TLS kemungkinan besar akan GAGAL diterbitkan."
        read -rp "Tetap lanjut dengan domain ini? [y/N] " JAWAB
        case "$JAWAB" in
            y|Y|ya|YA) ;;
            *) DOMAIN=""; continue ;;
        esac
    elif [ -z "$IP_DOMAIN" ]; then
        peringatan "Domain ${DOMAIN} belum bisa di-resolve dari VPS ini."
        read -rp "Tetap lanjut? [y/N] " JAWAB
        case "$JAWAB" in
            y|Y|ya|YA) ;;
            *) DOMAIN=""; continue ;;
        esac
    fi
done
info "Domain utama: ${DOMAIN}"

# Domain DNSTT (butuh record NS di DNS yang menunjuk ke VPS ini).
# Default: slow.<domain>
read -rp "Domain DNSTT untuk SlowDNS (kosongkan = slow.${DOMAIN}): " DOMAIN_DNSTT
DOMAIN_DNSTT="$(echo "${DOMAIN_DNSTT:-slow.${DOMAIN}}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
info "Domain DNSTT: ${DOMAIN_DNSTT}"
info "Pastikan record NS ${DOMAIN_DNSTT} sudah menunjuk ke VPS ini."
fi

# ------------------------------------------------------------------
# 3b. Pilih cara instalasi: di balik layar (background) atau manual
# ------------------------------------------------------------------
# Ditanyakan setelah semua input interaktif terkumpul, sebelum
# instalasi panjang dimulai — jadi mode background tidak pernah
# berhenti menunggu input di tengah jalan. Di mode background,
# setup.sh dijalankan ulang dengan --background-run di dalam screen
# (bila ada) atau nohup+setsid, sehingga SSH/internet putus pun
# instalasi terus berjalan sampai selesai.
if [ "$RZ_BG_RUN" = "0" ]; then
    echo ""
    echo "  Pilih cara instalasi:"
    echo "    [1] Di balik layar (background) — jalan terus meski SSH/internet putus"
    echo "    [2] Manual (foreground) — jalan di terminal ini, jangan tutup SSH"
    echo ""
    read -rp "Pilih [1/2] (default 1): " PILIH_MODE
    case "${PILIH_MODE:-1}" in
        2)
            info "Install manual (foreground) — jangan tutup terminal sampai selesai."
            ;;
        *)
            info "Install di balik layar — menyiapkan proses background..."
            # screen lebih enak (bisa dilihat ulang), nohup+setsid jadi cadangan.
            if command -v screen >/dev/null 2>&1; then
                RZ_LOCK_HELD=1 RZ_DOMAIN="$DOMAIN" RZ_DOMAIN_DNSTT="$DOMAIN_DNSTT" RZ_REPO_DIR="$REPO_DIR" \
                    screen -dmS roodyzain bash "$0" --background-run
                LAUNCHER="screen"
            else
                RZ_LOCK_HELD=1 RZ_DOMAIN="$DOMAIN" RZ_DOMAIN_DNSTT="$DOMAIN_DNSTT" RZ_REPO_DIR="$REPO_DIR" \
                    setsid nohup bash "$0" --background-run >/dev/null 2>&1 < /dev/null &
                LAUNCHER="nohup"
            fi
            echo ""
            echo -e "${HIJAU}Instalasi berjalan di balik layar (${LAUNCHER}).${RESET}"
            echo "  Pantau progres : tail -f ${LOG_INSTALL}"
            echo "  Cek selesai    : grep -E 'INSTALASI SELESAI|GAGAL' ${LOG_INSTALL}"
            if [ "$LAUNCHER" = "screen" ]; then
                echo "  Lihat langsung : screen -r roodyzain   (keluar: Ctrl-A lalu D)"
            fi
            echo "  SSH/internet putus tidak masalah — instalasi terus berjalan."
            echo ""
            exit 0
            ;;
    esac
fi

# ------------------------------------------------------------------
# 4. apt: matikan update otomatis, perbaiki dpkg, instal paket
# ------------------------------------------------------------------
judul "Menyiapkan paket sistem"

# Bungkus apt-get supaya dpkg tidak pernah berhenti di prompt conffile.
# Timeout anti-gantung ADA DI DALAM fungsi ini (update 300 dtk, install
# 900 dtk) — JANGAN panggil `timeout ... apt ...` dari luar: `timeout`
# adalah perintah eksternal dan akan menjalankan /usr/bin/apt (bukan
# fungsi ini), sehingga DEBIAN_FRONTEND=noninteractive + opsi Dpkg
# hilang dan dialog iptables-persistent ("Save current IPv4 rules?")
# muncul lalu menggantung instalasi background. Ditemukan saat tes
# instalasi 13 Des 2026 01:39 WIB.
apt() {
    local _batas=300
    [ "$1" = "install" ] && _batas=900
    DEBIAN_FRONTEND=noninteractive \
        timeout "$_batas" apt-get -o Dpkg::Options::="--force-confdef" \
                        -o Dpkg::Options::="--force-confold" "$@"
}

# Matikan dulu timer update otomatis Ubuntu — sering memegang kunci
# dpkg sehingga apt installer menunggu lalu mati di tengah jalan.
timeout 120 systemctl stop apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
systemctl disable apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true

# Pulihkan paket yang konfigurasinya sempat terpotong.
timeout 300 dpkg --configure -a 2>/dev/null || true

info "Memperbarui daftar paket..."
# Timeout sudah di dalam fungsi apt() (update 300 dtk, install 900 dtk).
apt update -y || gagal "apt update gagal/timeout 300 dtk. Periksa jaringan/mirror, lalu ulangi instalasi."

# Pre-seed jawaban iptables-persistent (best-effort): supaya dialog
# "Save current IPv4 rules?" tidak pernah muncul, apa pun frontend-nya.
if command -v debconf-set-selections >/dev/null 2>&1; then
    echo "iptables-persistent iptables-persistent/autosave_v4 boolean true" | debconf-set-selections 2>/dev/null || true
    echo "iptables-persistent iptables-persistent/autosave_v6 boolean true" | debconf-set-selections 2>/dev/null || true
fi

info "Menginstal paket yang dibutuhkan..."
apt install -y \
    curl wget socat cron screen iptables iptables-persistent netfilter-persistent \
    haproxy nginx dropbear openvpn easy-rsa \
    vnstat fail2ban jq uuid-runtime openssl git unzip zip dnsutils \
    lsof psmisc python3 python3-yaml procps iproute2 ca-certificates gnupg \
    || gagal "apt install gagal/timeout 900 dtk. Periksa jaringan/mirror, lalu ulangi instalasi."

ok "Paket sistem terinstal."

# Debian 12 minimal tidak memasang rsyslog bawaan (Ubuntu iya) — tanpa ini
# /var/log/auth.log tidak ada dan fail2ban jail sshd gagal start.
# Ditemukan saat install pertama di VPS 126, 10 Des 2026.
if [ "${ID:-}" = "debian" ]; then
    info "Debian terdeteksi — memasang rsyslog untuk fail2ban..."
    apt install -y rsyslog || gagal "apt install rsyslog gagal/timeout 900 dtk. Periksa jaringan/mirror, lalu ulangi instalasi."
    systemctl enable --now rsyslog >/dev/null 2>&1 || true
    timeout 120 systemctl restart ssh >/dev/null 2>&1 || true
    ok "rsyslog terpasang (fail2ban sshd bisa log ke /var/log/auth.log)."
fi

# ------------------------------------------------------------------
# 5. Direktori state, file domain/city/isp, database kosong, log
# ------------------------------------------------------------------
judul "Menyiapkan direktori state dan database"

for d in /etc/xray /etc/xray/vmess /etc/xray/vless /etc/xray/trojan \
         /etc/xray/shadowsocks /etc/xray/ssh /var/log/xray \
         /etc/haproxy /etc/nginx/conf.d; do
    mkdir -p "$d"
done

# Database akun, satu baris per akun:
#   ### <user> <YYYY-MM-DD> <uuid-atau-password>
# Database trial:
#   ### <trial-xxxxxx> <epoch> <uuid>
for proto in vmess vless trojan shadowsocks ssh; do
    touch "/etc/xray/${proto}/.${proto}.db"
    touch "/etc/xray/${proto}/.trial.db"
done

printf '%s\n' "$DOMAIN" > /etc/xray/domain

# Domain SlowDNS (HC) — dipakai setslowdns + installer 1FTunnel nanti.
# (Tidak lagi disisipkan ke config Xray: SlowDNS kini lewat dnstt-server.)
printf '%s\n' "$DOMAIN_DNSTT" > /etc/xray/slowdns-domain

# Kota + ISP dari ipinfo.io; bila gagal, isi "Tidak diketahui".
KOTA="$(curl -fsS --max-time 10 https://ipinfo.io/city 2>/dev/null || true)"
ISP="$(curl -fsS --max-time 10 https://ipinfo.io/org 2>/dev/null || true)"
printf '%s\n' "${KOTA:-Tidak diketahui}" > /etc/xray/city
printf '%s\n' "${ISP:-Tidak diketahui}" > /etc/xray/isp
printf '%s\n' "$ROODYZAIN_VERSI" > /etc/xray/version

# Config notifikasi Telegram (opsional, nonaktif sampai diisi via settelegram).
# Dibuat hanya bila belum ada, supaya install ulang tidak menghapus token.
if [ ! -f /etc/xray/telegram.conf ]; then
    printf '%s\n' 'TG_BOT_TOKEN=""' 'TG_CHAT_ID=""' 'TG_ENABLED=0' > /etc/xray/telegram.conf
    chmod 600 /etc/xray/telegram.conf
fi

touch /var/log/xray/access.log /var/log/xray/error.log
# Log ditulis xray yang jalan sebagai root.
chown -R root:root /var/log/xray
chmod 755 /var/log/xray
chmod 644 /var/log/xray/access.log /var/log/xray/error.log

ok "Direktori state dan database siap."

# ------------------------------------------------------------------
# 6. Instal Xray core (script instal resmi XTLS, diunduh saat instal)
# ------------------------------------------------------------------
judul "Menginstal Xray core"

# Xray core resmi diambil dari rilis resmi XTLS lewat script instal
# resminya. Setelah itu, binary Xray 26.11.9 custom (mendukung DNSTT
# untuk SlowDNS) yang dibundel di repo sebagai base64
# (fodder/xray/xray-dnstt.b64) dipasang menggantikannya — keputusan
# pemilik 9 Des 2026 supaya instalasi mandiri (tidak bergantung ke
# VPS lain / ke Muse). Binary resmi disimpan sebagai xray.official.
# Bila binary sudah ada (instalasi sebelumnya), lewati unduhan —
# unduh ulang rawan gagal bila jaringan ke GitHub sedang tidak stabil.
if [ -x /usr/local/bin/xray ]; then
    info "Xray sudah terinstal — unduhan dilewati."
else
    curl -fsSL --max-time 120 -o /tmp/xray-install.sh https://github.com/XTLS/Xray-install/raw/main/install-release.sh && timeout 300 bash /tmp/xray-install.sh @ install
fi

if [ ! -x /usr/local/bin/xray ]; then
    gagal "Binary Xray tidak ditemukan setelah instalasi (/usr/local/bin/xray)."
fi

# Pasang Xray DNSTT dari repo (base64 dipecah 5 bagian + checksum
# SHA-256). Bila gagal, instalasi tetap lanjut pakai Xray resmi.
# Catatan 11 Des 2026: SlowDNS kini lewat dnstt-server 1FTunnel + mux
# (bukan lagi DNSTT bawaan Xray), jadi binary custom ini tidak lagi
# wajib — dipertahankan supaya instalasi lama tetap jalan.
if ls "${REPO_DIR}"/fodder/xray/xray-dnstt.b64.part* >/dev/null 2>&1; then
    if cat "${REPO_DIR}"/fodder/xray/xray-dnstt.b64.part* | base64 -d > /tmp/xray-dnstt 2>/dev/null \
        && [ "$(sha256sum /tmp/xray-dnstt 2>/dev/null | awk '{print $1}')" = "35f737aef60ffab2fff4a5bf7f2d2bf0e3a185c225f0c471ac9df49fed198055" ] \
        && cp /usr/local/bin/xray /usr/local/bin/xray.official \
        && install -m 755 /tmp/xray-dnstt /usr/local/bin/xray; then
        ok "Xray DNSTT terpasang (custom 26.11.9, SlowDNS aktif)."
    else
        peringatan "Xray DNSTT gagal dipasang — lanjut pakai Xray resmi, SlowDNS tidak aktif."
    fi
    rm -f /tmp/xray-dnstt
else
    peringatan "File xray-dnstt.b64.part* tidak ada di repo — lanjut pakai Xray resmi, SlowDNS tidak aktif."
fi
ok "Xray terinstal: $(/usr/local/bin/xray version 2>/dev/null | head -n 1)"

# ------------------------------------------------------------------
# 7. Sertifikat TLS lewat acme.sh (standalone, gabung jadi satu .pem)
# ------------------------------------------------------------------
judul "Menerbitkan sertifikat TLS untuk ${DOMAIN}"

# acme.sh TIDAK dibundel di repo — diambil dari installer resminya.
if [ ! -x /root/.acme.sh/acme.sh ]; then
    info "Menginstal acme.sh..."
    curl -fsSL --max-time 120 https://get.acme.sh | timeout 180 sh
fi

# Port 80 harus kosong saat mode standalone — hentikan dulu bila ada
# service yang sudah memakainya.
timeout 120 systemctl stop haproxy nginx 2>/dev/null || true

LEWATI_TERBIT=false
if [ -f /etc/haproxy/roodyzain.pem ]; then
    # Sertifikat lama masih berlaku >= 1 hari: jangan terbitkan ulang.
    # (acme.sh --issue mengembalikan kode 1 dalam kondisi ini, dan itu
    # bukan kegagalan — jadi dicek dulu di sini.)
    if openssl x509 -in /etc/haproxy/roodyzain.pem -noout -checkend 86400 2>/dev/null; then
        LEWATI_TERBIT=true
        info "Sertifikat lama masih berlaku — penerbitan dilewati."
    fi
fi

if [ "$LEWATI_TERBIT" = false ]; then
    info "Menerbitkan sertifikat (mode standalone, ECC)..."
    # timeout membunuh acme.sh bisa melewatkan post-hook — nyalakan lagi
    # HAProxy+Nginx sebelum gagal agar TLS pembeli tidak tertinggal mati.
    timeout 300 /root/.acme.sh/acme.sh --issue -d "$DOMAIN" --standalone --keylength ec-256 --server letsencrypt --force --pre-hook "systemctl stop haproxy nginx" --post-hook "systemctl start haproxy nginx" \
        || { timeout 120 systemctl start haproxy nginx 2>/dev/null || true; gagal "Gagal menerbitkan sertifikat untuk ${DOMAIN}. Periksa: (1) domain sudah mengarah ke IP VPS ini, (2) port 80 tidak dipakai service lain, (3) firewall VPS membuka port 80."; }
fi

# Pasang sertifikat + perintah reload yang dipakai acme.sh tiap renew:
# gabungkan cert + key menjadi satu file .pem untuk HAProxy.
mkdir -p /etc/haproxy
/root/.acme.sh/acme.sh --install-cert -d "$DOMAIN" --ecc \
    --fullchain-file /etc/haproxy/roodyzain.crt \
    --key-file /etc/haproxy/roodyzain.key \
    --reloadcmd "cat /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key > /etc/haproxy/roodyzain.pem; systemctl reload haproxy || true" \
    || gagal "Gagal memasang sertifikat ke /etc/haproxy/."

cat /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key > /etc/haproxy/roodyzain.pem
chmod 600 /etc/haproxy/roodyzain.pem
ok "Sertifikat tersimpan di /etc/haproxy/roodyzain.pem"

# ------------------------------------------------------------------
# 8. Pasang config Xray (template -> config jadi, UUID fresh)
# ------------------------------------------------------------------
judul "Menyiapkan config Xray"

# Template memakai satu UUID nol (00000000-...) sebagai identitas awal
# di semua inbound. Ganti semuanya dengan SATU UUID baru yang sama,
# supaya satu identitas awal berlaku di semua protokol.
UUID_AWAL="$(cat /proc/sys/kernel/random/uuid)"
cp "${REPO_DIR}/fodder/xray/xray.json" /etc/xray/config.json
sed -i "s/00000000-0000-0000-0000-000000000000/${UUID_AWAL}/g" /etc/xray/config.json
chmod 644 /etc/xray/config.json

# Periksa dulu config-nya valid sebelum service dinyalakan.
# (Dulu ada fallback yang melepas inbound vless-dnstt bila Xray tidak
# mendukung transport dnstt — dihapus 11 Des 2026 karena template baru
# sudah tidak memakai transport dnstt sama sekali.)
if ! /usr/local/bin/xray run -test -config /etc/xray/config.json >/dev/null 2>&1; then
    gagal "Config /etc/xray/config.json tidak valid menurut 'xray run -test'."
fi
ok "Config Xray valid (UUID awal fresh)."

# Bebaskan port UDP 53 untuk SlowDNS (dnstt-server): matikan stub
# listener systemd-resolved (127.0.0.53:53) yang menghalangi bind ke
# 0.0.0.0:53, lalu arahkan /etc/resolv.conf ke DNS upstream asli supaya
# resolusi DNS tetap jalan.
if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    if ! grep -q "^DNSStubListener=no" /etc/systemd/resolved.conf 2>/dev/null; then
        if grep -q "DNSStubListener" /etc/systemd/resolved.conf 2>/dev/null; then
            sed -i "s/^#\?DNSStubListener=.*/DNSStubListener=no/" /etc/systemd/resolved.conf
        else
            printf "[Resolve]\nDNSStubListener=no\n" >> /etc/systemd/resolved.conf
        fi
    fi
    rm -f /etc/resolv.conf
    ln -s /run/systemd/resolve/resolv.conf /etc/resolv.conf
    timeout 120 systemctl restart systemd-resolved || echo "[PERINGATAN] Gagal restart systemd-resolved."
    ok "Stub DNS systemd-resolved dimatikan (port 53 bebas untuk DNSTT)."
fi

# ------------------------------------------------------------------
# 9. Pasang config HAProxy, Nginx, dan ws-stunnel (SSH lewat WebSocket)
# ------------------------------------------------------------------
judul "Menyiapkan config HAProxy, Nginx, dan SSH-WS"

cp "${REPO_DIR}/fodder/Haproxy/haproxy.cfg" /etc/haproxy/haproxy.cfg
cp "${REPO_DIR}/fodder/nginx/nginx.conf" /etc/nginx/nginx.conf
cp "${REPO_DIR}/fodder/nginx/xray.conf" /etc/nginx/conf.d/xray.conf
cp "${REPO_DIR}/fodder/websocket/ws-stunnel" /usr/bin/ws-stunnel
chmod +x /usr/bin/ws-stunnel

# Hapus config bawaan nginx yang bentrok (default site) bila ada.
rm -f /etc/nginx/sites-enabled/default

ok "Config HAProxy, Nginx, dan ws-stunnel terpasang."

# ------------------------------------------------------------------
# 10. Unit systemd: salin dari fodder/systemd, lengkapi bila kosong
# ------------------------------------------------------------------
judul "Menyiapkan service systemd"

UNIT_DISALIN=()
if ls "${REPO_DIR}/fodder/systemd/"*.service >/dev/null 2>&1; then
    for unit in "${REPO_DIR}"/fodder/systemd/*.service; do
        cp "$unit" /etc/systemd/system/
        UNIT_DISALIN+=("$(basename "$unit")")
    done
fi

# Bila fodder belum menyediakan unit ws-stunnel, buat yang sederhana di sini.
# ws-stunnel tanpa argumen sudah mendengar di 127.0.0.1:10015 (path /rzssh
# diatur HAProxy) — jadi unit ini cukup memanggilnya langsung.
if [ ! -f /etc/systemd/system/ws-stunnel.service ]; then
    cat > /etc/systemd/system/ws-stunnel.service <<'EOF'
[Unit]
Description=ROODYZAIN SSH WebSocket tunnel (ws-stunnel)
After=network.target
Wants=network.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 /usr/bin/ws-stunnel
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    UNIT_DISALIN+=("ws-stunnel.service")
fi

# Matikan service ws lama (ws.py) bila masih ada — hanya ws-stunnel yang
# boleh jalan di port 10015 supaya tidak bentrok.
if systemctl is-enabled ws.service >/dev/null 2>&1 || [ -f /etc/systemd/system/ws.service ]; then
    timeout 120 systemctl stop ws.service >/dev/null 2>&1 || true
    systemctl disable ws.service >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/ws.service
fi

# Bila fodder belum menyediakan unit xray, buat yang sederhana di sini.
# Xray jalan sebagai root (cocok dengan unit fodder/systemd/xray.service).
# Root bisa bind port 53 (DNSTT) tanpa capability tambahan.
if [ ! -f /etc/systemd/system/xray.service ]; then
    cat > /etc/systemd/system/xray.service <<'EOF'
[Unit]
Description=ROODYZAIN Xray service
After=network.target
Wants=network.target

[Service]
Type=simple
User=root
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
RestartSec=3
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
    UNIT_DISALIN+=("xray.service")
fi

# Installer XTLS meninggalkan drop-in yang memaksa xray memakai config
# kosong /usr/local/etc/xray/config.json (10-donot_touch_single_conf.conf).
# Hapus supaya unit ROODYZAIN (/etc/xray/config.json) yang berlaku.
rm -f /etc/systemd/system/xray.service.d/10-donot_touch_single_conf.conf
rmdir /etc/systemd/system/xray.service.d 2>/dev/null || true

systemctl daemon-reload
ok "Unit systemd siap: ${UNIT_DISALIN[*]}"

# ------------------------------------------------------------------
# 11. Dropbear (109/143), SSH (22), dan OpenVPN (1194)
# ------------------------------------------------------------------
judul "Menyiapkan Dropbear, SSH, dan OpenVPN"

# --- Dropbear ---
# Utamakan file fodder (sumber kebenaran); bila tidak ada, tulis inline.
if [ -f "${REPO_DIR}/fodder/dropbear/dropbear" ]; then
    cp "${REPO_DIR}/fodder/dropbear/dropbear" /etc/default/dropbear
elif [ -f /etc/default/dropbear ]; then
    cat > /etc/default/dropbear <<'EOF'
NO_START=0
DROPBEAR_PORT=109
DROPBEAR_EXTRA_ARGS="-b /etc/dropbear/banner -W 32768 -w -g -K 60 -I 300 -p 143 -p 222 -p 444 -p 2082 -p 2086 -p 2095 -p 8443 -p 127.0.0.1:2222"
DROPBEAR_BANNER="/etc/dropbear/banner"
DROPBEAR_RECEIVE_WINDOW=65536
EOF
fi
# Dropbear menolak user yang shell-nya tidak terdaftar di /etc/shells.
# Akun SSH ROODYZAIN memakai /usr/sbin/nologin (tanpa shell interaktif,
# hanya untuk tunneling) — daftarkan supaya Dropbear menerimanya, sama
# seperti OpenSSH. Tanpa ini login Dropbear selalu "Permission denied".
if ! grep -qx "/usr/sbin/nologin" /etc/shells 2>/dev/null; then
    echo "/usr/sbin/nologin" >> /etc/shells
fi
# Banner SSH dari fodder (bila ada).
if [ -f "${REPO_DIR}/fodder/examples/banner" ]; then
    mkdir -p /etc/dropbear
    cp "${REPO_DIR}/fodder/examples/banner" /etc/dropbear/banner
fi
# Pastikan file banner selalu ada — flag -b di DROPBEAR_EXTRA_ARGS
# menunjuk ke file ini. Dropbear tetap jalan walau file kosong; yang
# penting -b tidak menunjuk file yang tidak ada (mis. bila fodder
# banner tidak ikut tersalin).
if [ ! -f /etc/dropbear/banner ]; then
    mkdir -p /etc/dropbear
    : > /etc/dropbear/banner
fi

# --- SSH mentah port 22 ---
mkdir -p /run/sshd
if [ -f /etc/ssh/sshd_config ]; then
    # Pastikan SSH tetap mendengar di port 22 (tanpa menimpa setting
    # lain yang sudah ada di file).
    if ! grep -qE '^[[:space:]]*Port[[:space:]]+22([[:space:]]|$)' /etc/ssh/sshd_config; then
        echo "Port 22" >> /etc/ssh/sshd_config
    fi
    # Banner yang sama untuk OpenSSH — SSH lewat SlowDNS (ke port 22)
    # ikut tampilkan banner ROODYZAIN. Jangan timpa banner custom
    # bila sudah diset.
    if ! grep -q '^Banner ' /etc/ssh/sshd_config 2>/dev/null; then
        echo "Banner /etc/dropbear/banner" >> /etc/ssh/sshd_config
        sshd -t 2>/dev/null && { systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true; }
    fi
fi

# --- OpenVPN ---
# PKI dibuat dengan easy-rsa (batch, tanpa prompt). Config server
# diutamakan dari fodder/openvpn/server.conf (TCP); bila tidak ada,
# ditulis inline (UDP) sebagai cadangan.
info "Membuat PKI OpenVPN (easy-rsa)..."
rm -rf /etc/openvpn/easy-rsa
cp -r /usr/share/easy-rsa /etc/openvpn/easy-rsa
cd /etc/openvpn/easy-rsa
export EASYRSA_BATCH=1
export EASYRSA_REQ_CN="ROODYZAIN-CA"
./easyrsa init-pki >/dev/null 2>&1
./easyrsa build-ca nopass >/dev/null 2>&1
# build-server-full TIDAK mendukung EASYRSA_REQ_CN eksternal (error:
# "does not support setting an external commonName") — lepas dulu
# supaya CN server diambil dari argumen ("server"). Tanpa ini,
# instalasi gagal diam-diam di Debian 12 (easy-rsa 3.1.0) karena
# output dibuang ke /dev/null dan set -e menghentikan script.
unset EASYRSA_REQ_CN
./easyrsa build-server-full server nopass >/dev/null 2>&1
info "Membuat parameter Diffie-Hellman (bisa 1-2 menit, mohon tunggu)..."
timeout 600 ./easyrsa gen-dh >/dev/null 2>&1
openvpn --genkey secret /etc/openvpn/ta.key
cd "$REPO_DIR"

mkdir -p /etc/openvpn/server
if [ -f "${REPO_DIR}/fodder/openvpn/server.conf" ]; then
    cp /etc/openvpn/easy-rsa/pki/ca.crt /etc/openvpn/server/ca.crt
    cp /etc/openvpn/easy-rsa/pki/issued/server.crt /etc/openvpn/server/server.crt
    cp /etc/openvpn/easy-rsa/pki/private/server.key /etc/openvpn/server/server.key
    cp /etc/openvpn/easy-rsa/pki/dh.pem /etc/openvpn/server/dh.pem
    cp /etc/openvpn/ta.key /etc/openvpn/server/ta.key
    cp "${REPO_DIR}/fodder/openvpn/server.conf" /etc/openvpn/server/server.conf
else
    cat > /etc/openvpn/server/server.conf <<'EOF'
port 1194
proto udp
dev tun
ca /etc/openvpn/easy-rsa/pki/ca.crt
cert /etc/openvpn/easy-rsa/pki/issued/server.crt
key /etc/openvpn/easy-rsa/pki/private/server.key
dh /etc/openvpn/easy-rsa/pki/dh.pem
tls-auth /etc/openvpn/ta.key 0
topology subnet
server 10.8.0.0 255.255.255.0
ifconfig-pool-persist /var/log/openvpn-ipp.txt
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 1.1.1.1"
push "dhcp-option DNS 8.8.8.8"
keepalive 10 120
cipher AES-256-GCM
auth SHA256
user nobody
group nogroup
persist-key
persist-tun
status /var/log/openvpn-status.log
verb 3
explicit-exit-notify 1
EOF
fi
OPENVPN_SIAP=true
ok "Dropbear (109/143), SSH (22), dan OpenVPN (1194/TCP) siap."

# ------------------------------------------------------------------
# 12. Sysctl + iptables (buka port yang dipakai)
# ------------------------------------------------------------------
judul "Mengatur sysctl dan firewall"

# Bila fodder/sysctl berisi file, pakai itu; kalau tidak, tulis
# nilai bawaan: IP forwarding (untuk OpenVPN) + buffer UDP.
if ls "${REPO_DIR}/fodder/sysctl/"* >/dev/null 2>&1; then
    cp "${REPO_DIR}"/fodder/sysctl/* /etc/sysctl.d/
else
    cat > /etc/sysctl.d/99-roodyzain.conf <<'EOF'
net.ipv4.ip_forward=1
net.ipv6.conf.all.forwarding=1
# Buffer UDP DISENGAJA kecil (4MB max, 256KB default) — samakan sg1.
# 25MB bikin paket DNS antre lama (bufferbloat) -> SlowDNS sering RTO.
net.core.rmem_max=4194304
net.core.wmem_max=4194304
net.core.rmem_default=262144
net.core.wmem_default=262144
net.ipv4.udp_mem=4096 16384 33554432
EOF
fi
sysctl --system >/dev/null 2>&1 || true

# Buka port yang dipakai ROODYZAIN (tambah bila belum ada), lalu simpan
# supaya aturan bertahan setelah reboot.
tambah_aturan() { # tambah_aturan <proto> <port>
    local proto="$1" port="$2"
    if ! iptables -C INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null; then
        iptables -I INPUT -p "$proto" --dport "$port" -j ACCEPT
    fi
}
for p in 22 80 443 8080 109 143; do tambah_aturan tcp "$p"; done
tambah_aturan tcp 53
tambah_aturan udp 53
tambah_aturan udp 1194
for p in 7100 7200 7300; do tambah_aturan udp "$p"; done
# Port 7100/7200/7300 untuk UDP Custom / BadVPN (dipasang di langkah 12b).
timeout 60 netfilter-persistent save >/dev/null 2>&1 || true
ok "Sysctl dan firewall siap."

# ------------------------------------------------------------------
# 12b. UDP Custom + BadVPN (opsional, best-effort — gagal = dilewati)
# ------------------------------------------------------------------
judul "Menyiapkan UDP Custom dan BadVPN (opsional)"

# --- UDP Custom ---
# Biner resmi proyek http-custom/udp-custom (dipakai HTTP Custom).
# Diunduh dari path proyek itu dan diverifikasi SHA-256 yang dicatat
# di sini. Bila checksum berubah (upstream merilis build baru),
# instalasi dilewati dengan peringatan — perbarui checksum ini manual.
UDP_CUSTOM_URL="https://raw.githubusercontent.com/http-custom/udp-custom/main/bin/udp-custom-linux-amd64"
UDP_CUSTOM_SHA256="2a1b5584c7947feb5a02e847e09795751024f63ce7137a353c2b9c2a4282d636"
if [ ! -x /usr/bin/udp-custom ]; then
    if curl -fsSL --max-time 60 -o /tmp/udp-custom "$UDP_CUSTOM_URL" 2>/dev/null \
        && [ "$(sha256sum /tmp/udp-custom 2>/dev/null | awk '{print $1}')" = "$UDP_CUSTOM_SHA256" ]; then
        install -m 755 /tmp/udp-custom /usr/bin/udp-custom
        ok "udp-custom terpasang."
    else
        peringatan "udp-custom gagal diunduh/diverifikasi (checksum mungkin berubah) — service udp-custom dilewati."
    fi
    rm -f /tmp/udp-custom
fi

# --- BadVPN (badvpn-udpgw) ---
# Tidak ada paket distro (Ubuntu 20.04/22.04 tidak menyediakan badvpn)
# dan tidak ada rilis biner resmi yang terverifikasi, jadi jalannya
# build dari source proyek ambrop72/badvpn. Opt-in via variabel:
#   RZ_INSTALL_BADVPN=1 bash setup.sh
# Build butuh git + cmake + build-essential dan butuh beberapa menit.
if [ "${RZ_INSTALL_BADVPN:-0}" = "1" ] && [ ! -x /usr/bin/badvpn-udpgw ]; then
    info "Membangun badvpn-udpgw dari source (opsional)..."
    # timeout git clone 120 dtk (12 Des 2026): git clone tanpa timeout bisa
    # gantung selamanya bila GitHub macet. Gagal = peringatan saja,
    # instalasi utama tetap lanjut (BadVPN opsional). apt() sudah punya
    # timeout di dalam (install 900 dtk) — jangan dibungkus timeout lagi.
    if apt install -y git cmake build-essential >/dev/null 2>&1 \
        && rm -rf /tmp/badvpn-src \
        && timeout 120 git clone --depth 1 https://github.com/ambrop72/badvpn /tmp/badvpn-src >/dev/null 2>&1 \
        && mkdir -p /tmp/badvpn-src/build && cd /tmp/badvpn-src/build \
        && timeout 300 cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 >/dev/null 2>&1 \
        && timeout 600 make -j"$(nproc)" badvpn-udpgw >/dev/null 2>&1 \
        && install -m 755 "$(find . -name badvpn-udpgw -type f | head -1)" /usr/bin/badvpn-udpgw; then
        ok "badvpn-udpgw terpasang (build dari source)."
    else
        peringatan "Build badvpn-udpgw gagal — service BadVPN dilewati."
    fi
    cd "$REPO_DIR" || true
    rm -rf /tmp/badvpn-src
fi

# ------------------------------------------------------------------
# 12c. Hysteria2 (opsional, best-effort — gagal = dilewati)
# ------------------------------------------------------------------
judul "Menyiapkan Hysteria2 (opsional)"

# Biner resmi Hysteria2 v2.14.0 (repo resmi apernet/hysteria; URL aset
# dari GitHub API). Diverifikasi ukuran + SHA-256 yang dicatat di sini.
# Bila checksum berubah (upstream merilis build baru), instalasi
# Hysteria2 dilewati dengan peringatan — perbarui checksum ini manual.
# Sertifikat TLS diambil dari /etc/haproxy/roodyzain.pem yang sudah ada
# (dipisah jadi fullchain.cer + key.pem). Bila sertifikat tidak ada,
# Hysteria2 dilewati dengan peringatan. Gagal di langkah ini TIDAK
# menggagalkan instalasi keseluruhan.
HYSTERIA_URL="https://github.com/HyNetworks/hysteria/releases/download/app/v2.14.0/hysteria-linux-amd64"
HYSTERIA_SIZE="25149602"
HYSTERIA_SHA256="fc25edff9948708cb00a4ff01f3bccde677660aca050133bb1ad46c6860362d2"
HYSTERIA_SIAP=false
if [ -f /etc/haproxy/roodyzain.pem ]; then
    if [ ! -x /usr/local/bin/hysteria ]; then
        if curl -fsSL --max-time 60 -o /tmp/hysteria "$HYSTERIA_URL" 2>/dev/null \
            && [ "$(stat -c %s /tmp/hysteria 2>/dev/null)" = "$HYSTERIA_SIZE" ] \
            && [ "$(sha256sum /tmp/hysteria 2>/dev/null | awk '{print $1}')" = "$HYSTERIA_SHA256" ]; then
            install -m 755 /tmp/hysteria /usr/local/bin/hysteria
            ok "hysteria terpasang (v2.14.0)."
        else
            peringatan "hysteria gagal diunduh/diverifikasi — Hysteria2 dilewati."
        fi
        rm -f /tmp/hysteria
    fi
    if [ -x /usr/local/bin/hysteria ]; then
        mkdir -p /etc/hysteria2
        awk '/-----BEGIN CERTIFICATE-----/{f="/etc/hysteria2/fullchain.cer"} /-----BEGIN .*PRIVATE KEY-----/{f="/etc/hysteria2/key.pem"} f{print > f}' /etc/haproxy/roodyzain.pem
        chmod 600 /etc/hysteria2/key.pem 2>/dev/null || true
        if [ -s /etc/hysteria2/fullchain.cer ] && [ -s /etc/hysteria2/key.pem ]; then
            if [ -f "${REPO_DIR}/fodder/hysteria2/config.yaml" ]; then
                cp "${REPO_DIR}/fodder/hysteria2/config.yaml" /etc/hysteria2/config.yaml
                sed -i "s/__RZ_DOMAIN__/${DOMAIN}/g" /etc/hysteria2/config.yaml
            fi
            if [ -f "${REPO_DIR}/fodder/hysteria2/hysteria2.service" ]; then
                cp "${REPO_DIR}/fodder/hysteria2/hysteria2.service" /etc/systemd/system/hysteria2.service
            fi
            tambah_aturan udp 443
            timeout 60 netfilter-persistent save >/dev/null 2>&1 || true
            systemctl daemon-reload >/dev/null 2>&1 || true
            if systemctl enable hysteria2 >/dev/null 2>&1 && timeout 120 systemctl restart hysteria2 >/dev/null 2>&1; then
                HYSTERIA_SIAP=true
                ok "Hysteria2 jalan (UDP 443)."
            else
                peringatan "hysteria2 gagal start — Hysteria2 dilewati."
            fi
        else
            peringatan "Sertifikat Hysteria2 tidak bisa dipisah — Hysteria2 dilewati."
        fi
    fi
else
    peringatan "Sertifikat /etc/haproxy/roodyzain.pem tidak ada — Hysteria2 dilewati."
fi

# ------------------------------------------------------------------
# 13. Cron: exp, autokill, logclear, backup, renew sertifikat
# ------------------------------------------------------------------
judul "Menyiapkan cron"

cat > /etc/cron.d/roodyzain <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# Hapus akun yang sudah expired — tiap 5 menit.
*/5 * * * * root flock -n /var/lock/rz-exp.lock /usr/bin/exp >/dev/null 2>&1
# Tegakkan batas sesi SSH per user (limitipssh.db) + putuskan sesi akun
# terkunci — tiap 5 menit. Ringan: hanya hitung sesi lalu kill berlebih.
*/5 * * * * root flock -n /var/lock/rz-autokill.lock /usr/bin/autokill >/dev/null 2>&1
# Periksa service, perbaiki yang OFF, notifikasi Telegram bila ada perubahan — tiap 5 menit.
*/5 * * * * root flock -n /var/lock/rz-fix.lock /usr/bin/fix --auto >/dev/null 2>&1
# Pantau jumlah IP per user Xray (jendela 10 menit, tahan mode pesawat),
# notifikasi Telegram + kunci otomatis bila lebih batas — tiap 5 menit.
*/5 * * * * root flock -n /var/lock/rz-limitip.lock /usr/bin/limitip scan >/dev/null 2>&1
# Buang baris log Xray yang lebih tua dari 24 jam (log selalu berisi
# 24 jam terakhir saja) — tiap jam.
7 * * * * root flock -n /var/lock/rz-logclear.lock /usr/bin/logclear --auto >/dev/null 2>&1
# Backup database akun — tiap Minggu jam 03:00.
0 3 * * 0 root flock -n /var/lock/rz-backup.lock /usr/bin/backup backup >/dev/null 2>&1
# Kirim backup terbaru ke Telegram — tiap Minggu jam 03:30
# (setelah backup lokal 03:00). Dilewati bila Telegram belum
# dikonfigurasi; backup lokal tetap ada.
30 3 * * 0 root flock -n /var/lock/rz-backup.lock /usr/bin/backup send-telegram >/dev/null 2>&1
# Perbarui sertifikat acme.sh, gabung ulang .pem, reload HAProxy — tiap hari jam 01:00.
0 1 * * * root timeout 600 /root/.acme.sh/acme.sh --cron --home /root/.acme.sh >/dev/null 2>&1; systemctl start haproxy nginx >/dev/null 2>&1; cat /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key > /etc/haproxy/roodyzain.pem 2>/dev/null; systemctl reload haproxy >/dev/null 2>&1 || true
EOF
chmod 644 /etc/cron.d/roodyzain
systemctl enable cron >/dev/null 2>&1 || true
timeout 120 systemctl restart cron >/dev/null 2>&1 || true
ok "Cron /etc/cron.d/roodyzain terpasang."

# ------------------------------------------------------------------
# 14. Pasang script project/ ke /usr/bin (menu, addssh, dsb.)
# ------------------------------------------------------------------
judul "Memasang script project ke /usr/bin"

# Sama seperti yang dilakukan menu.sh — disalin dari folder repo lokal,
# bukan diunduh dari internet.
JUMLAH=0
for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    cp "$berkas" "/usr/bin/$(basename "$berkas")"
    chmod +x "/usr/bin/$(basename "$berkas")"
    JUMLAH=$((JUMLAH + 1))
done
ok "${JUMLAH} script project terpasang di /usr/bin."

# ------------------------------------------------------------------
# 14b. Menu otomatis saat login SSH (auto-menu)
# ------------------------------------------------------------------
judul "Mengaktifkan menu otomatis saat login SSH"

# Buka `menu` otomatis setiap login SSH interaktif, supaya tidak perlu
# ketik `menu` manual. Hanya untuk shell interaktif via SSH ($SSH_TTY)
# dan bila perintah `menu` tersedia — scp, SSH non-interaktif, dan
# cron tidak terpengaruh. Idempotent: tidak ditulis dua kali.
HOOK_BASHRC="$HOME/.bashrc"
HOOK_MARKER="ROODYZAIN auto-menu"
if ! grep -q "$HOOK_MARKER" "$HOOK_BASHRC" 2>/dev/null; then
    cat >> "$HOOK_BASHRC" <<'BASHEOF'

# ROODYZAIN auto-menu
if [[ $- == *i* ]] && [ -n "$SSH_TTY" ] && command -v menu >/dev/null 2>&1; then
    menu
fi
BASHEOF
    ok "Menu otomatis saat login SSH aktif ($HOOK_BASHRC)."
else
    ok "Menu otomatis saat login SSH sudah aktif."
fi

# ------------------------------------------------------------------
# 15. Nyalakan semua service — gagal di satu service = instalasi gagal
# ------------------------------------------------------------------
judul "Menyalakan service"

LAYANAN=(
    "xray.service"
    "haproxy.service"
    "nginx.service"
    "dropbear.service"
    "ssh.service"
    "ws-stunnel.service"
)
if [ "${OPENVPN_SIAP:-false}" = true ]; then
    LAYANAN+=("openvpn-server@server.service")
fi

for svc in "${LAYANAN[@]}"; do
    echo -ne "Menyalakan ${svc}...\r"
    if ! systemctl enable "$svc" >/dev/null 2>&1; then
        gagal "systemctl enable ${svc} gagal. Periksa: journalctl -u ${svc} -n 50"
    fi
    if ! timeout 120 systemctl restart "$svc" >/dev/null 2>&1; then
        gagal "systemctl restart ${svc} gagal. Periksa: systemctl status ${svc} --no-pager ; journalctl -u ${svc} -n 50"
    fi
done

# fail2ban: pasang aturan ROODYZAIN (sshd + dropbear) bila ada di repo,
# lalu nyalakan. Best-effort, bukan penentu sukses instalasi.
# Tanpa jail.local ini, fail2ban hanya melindungi sshd (bawaan Ubuntu)
# dan Dropbear (port 109, 143, 222, 444, 2082, 2086, 2095, 8443)
# tidak diblokir saat brute-force password.
if [ -f "${REPO_DIR}/fodder/fail2ban/jail.local" ]; then
    cp "${REPO_DIR}/fodder/fail2ban/jail.local" /etc/fail2ban/jail.local
    ok "Aturan fail2ban (sshd + dropbear) terpasang."
fi
systemctl enable fail2ban >/dev/null 2>&1 || true
timeout 120 systemctl restart fail2ban >/dev/null 2>&1 || true

# UDP Custom + BadVPN: nyalakan hanya bila binernya ada (best-effort).
if [ -x /usr/bin/udp-custom ]; then
    # Binary membaca ./config.json dari WorkingDirectory service
    # (/etc/udp-custom). Tanpa file ini dia FATAL dan service restart
    # loop selamanya (16 Des 2026) — buat config bawaan bila belum ada,
    # jangan timpa config yang sudah diubah operator.
    mkdir -p /etc/udp-custom
    if [ ! -f /etc/udp-custom/config.json ]; then
        cat > /etc/udp-custom/config.json <<'EOF'
{
  "listen": ":36712",
  "stream_buffer": 33554432,
  "receive_buffer": 83886080,
  "auth": {
    "mode": "passwords"
  }
}
EOF
    fi
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable udp-custom.service >/dev/null 2>&1 || true
    timeout 120 systemctl restart udp-custom.service >/dev/null 2>&1 || peringatan "udp-custom.service gagal start."
fi
if [ -x /usr/bin/badvpn-udpgw ]; then
    for p in 7100 7200 7300; do
        systemctl enable "badvpn-${p}.service" >/dev/null 2>&1 || true
        timeout 120 systemctl restart "badvpn-${p}.service" >/dev/null 2>&1 || peringatan "badvpn-${p}.service gagal start."
    done
fi

# Hysteria2: nyalakan hanya bila binernya ada (best-effort).
if [ -x /usr/local/bin/hysteria ] && [ -f /etc/systemd/system/hysteria2.service ]; then
    systemctl enable hysteria2.service >/dev/null 2>&1 || true
    timeout 120 systemctl restart hysteria2.service >/dev/null 2>&1 || peringatan "hysteria2.service gagal start."
fi

ok "Semua service berjalan."

# ------------------------------------------------------------------
# 15b. SlowDNS 1FTunnel (opsional, best-effort — binary dibundel repo)
# ------------------------------------------------------------------
judul "SlowDNS 1FTunnel (opsional)"

# Template service + bagian bundel binary (base64) disalin ke
# /usr/share/roodyzain supaya installer bisa dipanggil ulang dari
# menu (Features [16]) / fix setelah instalasi, tanpa repo lokal.
mkdir -p /usr/share/roodyzain/slowdns-1ftunnel
cp "${REPO_DIR}/fodder/slowdns-1ftunnel/"*.service /usr/share/roodyzain/slowdns-1ftunnel/ 2>/dev/null || true
cp "${REPO_DIR}/fodder/slowdns-1ftunnel/"*.b64.part* /usr/share/roodyzain/slowdns-1ftunnel/ 2>/dev/null || true

# Binary dirangkai installer dari bundel repo (SHA-256 diverifikasi).
# Bila bagian bundel tidak ada, installer LEWATI SlowDNS dengan
# peringatan (exit 0) — instalasi utama tetap jalan.
if [ -x /usr/bin/install-slowdns-1ftunnel ]; then
    RZ_SLOWDNS_DOMAIN="$DOMAIN_DNSTT" RZ_DOMAIN="$DOMAIN" \
        /usr/bin/install-slowdns-1ftunnel --auto \
        || peringatan "SlowDNS 1FTunnel belum aktif — pasang belakangan lewat menu Features [16] (install-slowdns-1ftunnel)."
else
    peringatan "install-slowdns-1ftunnel tidak ditemukan di /usr/bin — SlowDNS dilewati."
fi

# ------------------------------------------------------------------
# 16. Ringkasan selesai
# ------------------------------------------------------------------
clear
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo -e "${HIJAU}        ROODYZAIN v${ROODYZAIN_VERSI} — INSTALASI SELESAI        ${RESET}"
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo ""
echo -e "  Domain        : ${BIRU}${DOMAIN}${RESET}"
echo -e "  Domain DNSTT  : ${BIRU}${DOMAIN_DNSTT}${RESET}  (buat record NS ke VPS ini)"
echo -e "  Kota / ISP    : $(cat /etc/xray/city) / $(cat /etc/xray/isp)"
echo ""
echo -e "  Port yang dipakai:"
echo -e "    HAProxy     : 80, 443, 8080"
echo -e "    Xray WS     : 10001 (vmess)  10002 (vless)  10003 (trojan)  10004 (ss)"
echo -e "    Xray gRPC   : 10005 (vmess)  10006 (vless)  10007 (trojan)  10008 (ss)"
echo -e "    Nginx       : 1010 (WS)  1013 (gRPC)"
echo -e "    SSH-WS      : 10015  (path /rzssh)"
echo -e "    DNSTT       : 53 (UDP)"
echo -e "    SSH         : 22     Dropbear: 109, 143, 222, 444, 2082, 2086, 2095, 8443"
echo -e "    OpenVPN     : 1194 (TCP)"
echo -e "    Hysteria2   : 443 (UDP)  user: hysteria (ganti password di /etc/hysteria2/config.yaml)"
echo -e "    UDP cadang  : 7100, 7200, 7300"
echo ""
echo -e "  Sertifikat    : /etc/haproxy/roodyzain.pem (auto-renew via cron jam 01:00)"
echo -e "  Database akun : /etc/xray/{vmess,vless,trojan,shadowsocks,ssh}/"
echo ""
echo -e "  Buka menu admin dengan perintah:  ${HIJAU}menu${RESET}"
echo ""
echo -e "  Kontak: ${UNGU}t.me/Uudhh_bot${RESET}"
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
