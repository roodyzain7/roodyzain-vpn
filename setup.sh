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

# Cek arsitektur PALING AWAL (22 Des 2026), sebelum lock/password/apt:
# semua binary bundel + unduhan (Xray DNSTT, dnstt-server, slowdns,
# udp-custom, hysteria) adalah x86-64. Di ARM/lainnya instalasi dulu
# jalan jauh lalu gagal di binary/service — sekarang ditolak jelas
# sebelum apa pun diubah.
RZ_ARCH="$(uname -m 2>/dev/null || echo tidak-diketahui)"
case "$RZ_ARCH" in
    x86_64|amd64) ;;
    *)
        echo "[GAGAL] Arsitektur ${RZ_ARCH} tidak didukung — ROODYZAIN butuh VPS x86_64 (Intel/AMD 64-bit). Binary bundelnya x86-64, jadi instalasi dihentikan sebelum apa pun diubah." >&2
        exit 1
        ;;
esac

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

# HOME kokoh (22 Des 2026): installer bisa dijalankan dari service
# systemd (panel ROODYZAIN) yang HOME-nya "/". Tanpa ini acme.sh
# terinstall ke /.acme.sh lalu langkah sertifikat gagal mencari
# /root/.acme.sh/acme.sh, dan hook auto-menu menulis ke /.bashrc.
# Installer ini wajib root, jadi HOME root memang /root.
if [ "$(id -u)" -eq 0 ]; then
    export HOME=/root USER=root LOGNAME=root
fi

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

# === RZ-REINSTALL-FUNGSI-MULAI ===
# Keamanan install ulang di VPS berisi akun (22 Des 2026). Dulu config
# Xray/HAProxy/Nginx ditimpa template fresh diam-diam dan akun Xray
# lama hilang dari config. Sekarang: akun lama terdeteksi di awal,
# config lama di-backup bertimestamp sebelum ditimpa, dan client lama
# (yang ber-email = akun asli; client awal tanpa email dibuang)
# digabung ke config baru per tag inbound sebelum marker
# // __RZ_CLIENTS__. Bila penggabungan tidak bisa divalidasi,
# instalasi BERHENTI sebelum menimpa apa pun — lebih aman daripada
# akun pembeli hilang. Pengaturan khusus di config lama (WARP,
# domain kedua) tidak ikut tergabung; pasang ulang lewat
# Features [18]/[19] sesudah instalasi.

# rz_hitung_client_lama <config> — cetak jumlah client ber-email di
# semua inbound. Exit 1 bila config tidak bisa di-parse.
rz_hitung_client_lama() {
    RZ_CFG_LAMA="$1" python3 - <<'PYEOF'
import json, os, sys
try:
    with open(os.environ["RZ_CFG_LAMA"]) as f:
        text = f.read()
except OSError:
    print(0)
    sys.exit(0)
stripped = "\n".join(
    ln for ln in text.splitlines()
    if not ln.strip().startswith("//") and not ln.strip().startswith("###")
)
try:
    cfg = json.loads(stripped)
except ValueError:
    sys.exit(1)
n = 0
for ib in cfg.get("inbounds", []):
    for c in (ib.get("settings") or {}).get("clients") or []:
        if isinstance(c, dict) and c.get("email"):
            n += 1
print(n)
PYEOF
}

# rz_gabung_client_lama <config-lama> <config-baru>
# Sisipkan client ber-email config lama ke config baru per tag
# inbound, tepat sebelum marker // __RZ_CLIENTS__ (pola rzlib).
# Semua dibangun di memori + divalidasi JSON dulu; config baru hanya
# ditulis bila seluruhnya valid. Cetak jumlah client yang digabung.
# Exit 1 (config baru tidak disentuh) bila parse/tag/marker gagal.
rz_gabung_client_lama() {
    RZ_CFG_LAMA="$1" RZ_CFG_BARU="$2" python3 - <<'PYEOF'
import json, os, re, sys, tempfile

marker = "// __RZ_CLIENTS__"

def baca(path):
    with open(path) as f:
        return f.read()

def parse(text):
    stripped = "\n".join(
        ln for ln in text.splitlines()
        if not ln.strip().startswith("//") and not ln.strip().startswith("###")
    )
    return json.loads(stripped)

try:
    lama = parse(baca(os.environ["RZ_CFG_LAMA"]))
    baru_text = baca(os.environ["RZ_CFG_BARU"])
    parse(baru_text)
except (OSError, ValueError) as e:
    print("gabung client lama: config tidak bisa di-parse: %s" % e, file=sys.stderr)
    sys.exit(1)

per_tag = {}
for ib in lama.get("inbounds", []):
    tag = ib.get("tag")
    if not tag:
        continue
    seen = set()
    for c in (ib.get("settings") or {}).get("clients") or []:
        if not (isinstance(c, dict) and c.get("email")):
            continue
        kunci = (c.get("email"), c.get("id") or c.get("password") or "")
        if kunci in seen:
            continue
        seen.add(kunci)
        per_tag.setdefault(tag, []).append(c)

total = 0
for tag, clients in per_tag.items():
    m = re.search(r'"tag"\s*:\s*"' + re.escape(tag) + r'"', baru_text)
    if not m:
        print("gabung client lama: tag '%s' tidak ada di config baru" % tag, file=sys.stderr)
        sys.exit(1)
    mi = baru_text.find(marker, m.start())
    if mi < 0:
        print("gabung client lama: marker tidak ditemukan setelah tag '%s'" % tag, file=sys.stderr)
        sys.exit(1)
    sisipan = ",\n          ".join(
        json.dumps(c, separators=(",", ":")) for c in clients
    )
    head, tail = baru_text[:mi], baru_text[mi:]
    h = head.rstrip()
    if not h.endswith(",") and not h.endswith("["):
        h += ","
    baru_text = h + "\n          " + sisipan + "\n          " + tail
    total += len(clients)

try:
    parse(baru_text)
except ValueError as e:
    print("gabung client lama: hasil gabungan bukan JSON valid: %s" % e, file=sys.stderr)
    sys.exit(1)

cfg_baru = os.environ["RZ_CFG_BARU"]
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(cfg_baru) or ".", prefix=".rz-cfg-")
try:
    with os.fdopen(fd, "w") as f:
        f.write(baru_text)
    try:
        os.chmod(tmp, os.stat(cfg_baru).st_mode & 0o7777)
    except OSError:
        pass
    os.replace(tmp, cfg_baru)
except BaseException:
    try:
        os.unlink(tmp)
    except OSError:
        pass
    raise
print(total)
PYEOF
}

# rz_backup_sebelum_timpa <prefix> <dir-backup>
# Salin config yang akan ditimpa installer (Xray, HAProxy, Nginx,
# DB akun, OpenVPN) ke dir backup, mempertahankan struktur path.
# Prefix kosong di produksi; mock mengarahkannya ke /tmp.
# Dir backup mode 700 — isinya UUID/password akun + kunci OpenVPN.
rz_backup_sebelum_timpa() {
    local prefix="$1" tujuan="$2" berkas rel
    mkdir -p "$tujuan" || return 1
    chmod 700 "$tujuan" || return 1
    for rel in etc/xray/config.json etc/xray/domain etc/xray/domain2 \
               etc/xray/slowdns-domain etc/xray/limitip.db \
               etc/haproxy/haproxy.cfg etc/nginx/nginx.conf \
               etc/nginx/conf.d/xray.conf; do
        if [ -f "${prefix}/${rel}" ]; then
            mkdir -p "${tujuan}/$(dirname "$rel")" || return 1
            cp -a "${prefix}/${rel}" "${tujuan}/${rel}" || return 1
        fi
    done
    if [ -d "${prefix}/etc/xray" ]; then
        while IFS= read -r berkas; do
            [ -n "$berkas" ] || continue
            rel="${berkas#"${prefix}/"}"
            mkdir -p "${tujuan}/$(dirname "$rel")" || return 1
            cp -a "$berkas" "${tujuan}/${rel}" || return 1
        done <<EOF
$(find "${prefix}/etc/xray" -name '*.db' -type f 2>/dev/null)
EOF
    fi
    for rel in etc/openvpn/server etc/openvpn/easy-rsa/pki; do
        if [ -d "${prefix}/${rel}" ]; then
            mkdir -p "${tujuan}/$(dirname "$rel")" || return 1
            cp -a "${prefix}/${rel}" "${tujuan}/${rel}" || return 1
        fi
    done
    return 0
}

# Daftar komponen opsional yang gagal (22 Des 2026): dulu kegagalan
# SlowDNS/binary DNSTT/UDP Custom/Hysteria2 hanya peringatan di
# tengah log lalu ringkasan tetap bilang INSTALASI SELESAI penuh.
# Sekarang tiap kegagalan dicatat dan ditampilkan lagi di ringkasan
# akhir beserta cara pasang belakangan.
RZ_GAGAL_OPSIONAL=()
catat_gagal_opsional() { # catat_gagal_opsional <nama> <cara-pasang-belakangan>
    local nama="$1" cara="$2" entri
    for entri in "${RZ_GAGAL_OPSIONAL[@]:-}"; do
        [ "${entri%%|*}" = "$nama" ] && return 0
    done
    RZ_GAGAL_OPSIONAL+=("${nama}|${cara}")
}

rz_judul_selesai() {
    if [ "${#RZ_GAGAL_OPSIONAL[@]}" -gt 0 ]; then
        echo "ROODYZAIN v${ROODYZAIN_VERSI} — INSTALASI SELESAI DENGAN CATATAN (BELUM LENGKAP)"
    else
        echo "ROODYZAIN v${ROODYZAIN_VERSI} — INSTALASI SELESAI"
    fi
}

rz_tampil_gagal_opsional() {
    [ "${#RZ_GAGAL_OPSIONAL[@]}" -gt 0 ] || return 0
    echo -e "  ${KUNING}BELUM AKTIF — pasang belakangan:${RESET}"
    local entri
    for entri in "${RZ_GAGAL_OPSIONAL[@]}"; do
        echo -e "    ${MERAH}✗ ${entri%%|*}${RESET}"
        echo -e "      ${entri#*|}"
    done
    echo ""
}
# === RZ-REINSTALL-FUNGSI-SELESAI ===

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
    [ -n "$DOMAIN_DNSTT" ] || DOMAIN_DNSTT="dnstt.${DOMAIN}"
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
# 2b. Deteksi install ulang di VPS berisi akun (22 Des 2026)
# ------------------------------------------------------------------
# Config Xray/HAProxy/Nginx akan ditimpa template baru di langkah
# 8-9. Bila ada akun lama, client-nya WAJIB bisa digabung ke config
# baru — divalidasi kering di sini, sebelum apt/domain apa pun
# diubah. Tidak bisa divalidasi = berhenti, minta backup/restore
# manual, akun pembeli tidak hilang diam-diam. Backup bertimestamp
# dibuat di langkah 8 tepat sebelum config ditimpa.
AKUN_LAMA=0
JUMLAH_CLIENT_LAMA=0
DB_LAMA_BERISI=0
for _db in /etc/xray/*/.vmess.db /etc/xray/*/.vless.db /etc/xray/*/.trojan.db \
           /etc/xray/*/.shadowsocks.db /etc/xray/*/.ssh.db \
           /etc/xray/*/.trial.db; do
    if [ -f "$_db" ] && grep -q '^###' "$_db" 2>/dev/null; then
        DB_LAMA_BERISI=1
        break
    fi
done
unset _db
if [ -f /etc/xray/config.json ]; then
    if JUMLAH_CLIENT_LAMA="$(rz_hitung_client_lama /etc/xray/config.json)"; then
        :
    else
        JUMLAH_CLIENT_LAMA=0
        if [ "$DB_LAMA_BERISI" = "1" ]; then
            gagal "Akun lama terdeteksi di database, tapi /etc/xray/config.json tidak bisa dibaca — client lama tidak bisa dipertahankan otomatis. Instalasi dihentikan sebelum apa pun ditimpa. Backup dulu (menu backup), perbaiki config, atau restore dari backup, lalu ulangi."
        fi
        peringatan "Config Xray lama tidak bisa dibaca (tidak ada akun di database) — akan di-backup lalu ditimpa template baru."
    fi
fi
if [ "$DB_LAMA_BERISI" = "1" ] || [ "${JUMLAH_CLIENT_LAMA:-0}" -gt 0 ]; then
    AKUN_LAMA=1
    peringatan "INSTALL ULANG DI VPS BERISI AKUN terdeteksi (${JUMLAH_CLIENT_LAMA} client Xray di config lama)."
    peringatan "Config lama akan di-backup bertimestamp di /root sebelum ditimpa, client lama digabung ke config baru, database akun + akun SSH dipertahankan."
    peringatan "Pengaturan khusus config lama (WARP, domain kedua) tidak ikut — pasang ulang lewat Features [18]/[19] sesudah instalasi. Sertifikat OpenVPN dibuat ulang, config client OpenVPN lama tidak berlaku lagi."
    if [ "${JUMLAH_CLIENT_LAMA:-0}" -eq 0 ]; then
        gagal "Database akun berisi tapi tidak ada client ber-email di config lama — akun tidak bisa dipertahankan otomatis. Instalasi dihentikan sebelum apa pun ditimpa. Backup dulu (menu backup) / restore dari backup, lalu ulangi."
    fi
    # Validasi kering: gabung ke salinan template di /tmp. Gagal di
    # sini = berhenti sekarang, bukan sesudah config tertimpa.
    _UJI_GABUNG="$(mktemp /tmp/rz-uji-gabung.XXXXXX)"
    cp "${REPO_DIR}/fodder/xray/xray.json" "$_UJI_GABUNG"
    if ! rz_gabung_client_lama /etc/xray/config.json "$_UJI_GABUNG" >/dev/null; then
        rm -f "$_UJI_GABUNG"
        gagal "Client lama tidak bisa digabung ke template config baru (tag/marker berubah?). Instalasi dihentikan sebelum apa pun ditimpa. Backup dulu (menu backup), lalu hubungi pemilik script."
    fi
    rm -f "$_UJI_GABUNG"
    unset _UJI_GABUNG
    ok "Client lama terverifikasi bisa dipertahankan ke config baru."
fi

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

# Domain DNSTT DeemXray (butuh record NS menunjuk ke VPS ini).
# Default: dnstt.<domain>. Domain SlowDNS HC terpisah: slow.<domain>.
read -rp "Domain DNSTT DeemXray (kosongkan = dnstt.${DOMAIN}): " DOMAIN_DNSTT
DOMAIN_DNSTT="$(echo "${DOMAIN_DNSTT:-dnstt.${DOMAIN}}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
info "Domain DNSTT: ${DOMAIN_DNSTT}"
info "Pastikan record NS ${DOMAIN_DNSTT} dan slow.${DOMAIN} sudah menunjuk ke VPS ini."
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
    # DPkg::Lock::Timeout=300 (audit fresh 23 Des 2026): VPS baru
    # sering apt-nya sedang dipegang cloud-init/unattended-upgrades;
    # tunggu lock lepas daripada langsung gagal "Could not get lock".
    DEBIAN_FRONTEND=noninteractive \
        timeout "$_batas" apt-get -o DPkg::Lock::Timeout=300 \
                        -o Dpkg::Options::="--force-confdef" \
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
apt update -y || apt update -y \
    || gagal "apt update gagal/timeout 300 dtk (sudah dicoba 2x). Periksa jaringan/mirror, lalu ulangi instalasi."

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

# Domain SlowDNS HC (slow.<domain>) + DNSTT DeemXray (dnstt.<domain>)
# — dua domain berbeda, jangan dicampur: HC dipakai setslowdns +
# installer 1FTunnel, DNSTT dibaca panel untuk output DeemXray.
printf 'slow.%s\n' "$DOMAIN" > /etc/xray/slowdns-domain
printf '%s\n' "$DOMAIN_DNSTT" > /etc/xray/dnstt-domain
# IP publik untuk kolom DNS Server output SlowDNS/DNSTT panel.
IP_PUBLIK="$(curl -fsS --max-time 10 https://ipinfo.io/ip 2>/dev/null || true)"
[ -n "$IP_PUBLIK" ] && printf '%s\n' "$IP_PUBLIK" > /etc/xray/server-ip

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
    # Coba ulang (audit fresh 23 Des 2026): GitHub hiccup sesaat dulu
    # langsung menggagalkan instalasi sesudah apt belasan menit.
    for _coba in 1 2 3; do
        if curl -fsSL --retry 2 --retry-delay 2 --max-time 120 \
                -o /tmp/xray-install.sh \
                https://github.com/XTLS/Xray-install/raw/main/install-release.sh \
            && timeout 300 bash /tmp/xray-install.sh install \
            && [ -x /usr/local/bin/xray ]; then
            break
        fi
        [ "$_coba" -lt 3 ] && peringatan "Instal Xray resmi gagal (percobaan ${_coba}/3), coba lagi..."
        sleep 3
    done
    unset _coba
fi

if [ ! -x /usr/local/bin/xray ]; then
    gagal "Binary Xray tidak ditemukan setelah instalasi (/usr/local/bin/xray)."
fi

# Pasang Xray DNSTT dari repo (base64 dipecah 5 bagian + checksum
# SHA-256). Bila gagal, instalasi tetap lanjut pakai Xray resmi.
# 22 Des 2026: bundel diganti build 4c63e95-dirty (xray.bin dari
# pemilik aplikasi DeemXray) — build lama 676eaf6-dirty DNSTT-nya
# tidak connect di DeemXray versi update, build baru terbukti
# connect di HP (109 + noob). Idempoten: SHA sama = dilewati.
# Sebelum ganti: verifikasi SHA + tes config; binary lama dibackup
# ke xray.official; binary baru gagal jalan = rollback backup.
RZ_XRAY_CUSTOM_SHA="ac2dd379934834b8fd9c5d1bc72fe74db88d5f374db739affca4b82e8c7c5371"
RZ_XRAY_SHA_SKRG="$(sha256sum /usr/local/bin/xray 2>/dev/null | awk '{print $1}')"
if [ "$RZ_XRAY_SHA_SKRG" = "$RZ_XRAY_CUSTOM_SHA" ]; then
    ok "Xray DNSTT custom sudah terpasang (SHA sama) — dilewati."
elif ls "${REPO_DIR}"/fodder/xray/xray-dnstt.b64.part* >/dev/null 2>&1; then
    RZ_XRAY_CFG_UJI="/etc/xray/config.json"
    [ -f "$RZ_XRAY_CFG_UJI" ] || RZ_XRAY_CFG_UJI="${REPO_DIR}/fodder/xray/xray.json"
    if cat "${REPO_DIR}"/fodder/xray/xray-dnstt.b64.part* | base64 -d > /tmp/xray-dnstt 2>/dev/null \
        && [ "$(sha256sum /tmp/xray-dnstt 2>/dev/null | awk '{print $1}')" = "$RZ_XRAY_CUSTOM_SHA" ] \
        && chmod 755 /tmp/xray-dnstt \
        && /tmp/xray-dnstt run -test -config "$RZ_XRAY_CFG_UJI" >/dev/null 2>&1 \
        && cp -a /usr/local/bin/xray /usr/local/bin/xray.official \
        && install -m 755 /tmp/xray-dnstt /usr/local/bin/xray.new \
        && mv /usr/local/bin/xray.new /usr/local/bin/xray; then
        if /usr/local/bin/xray version >/dev/null 2>&1; then
            ok "Xray DNSTT terpasang (custom 26.11.9 build 4c63e95, DNSTT DeemXray aktif)."
        else
            peringatan "Xray custom gagal jalan — rollback ke binary lama."
            install -m 755 /usr/local/bin/xray.official /usr/local/bin/xray.new \
                && mv /usr/local/bin/xray.new /usr/local/bin/xray
            catat_gagal_opsional "Binary Xray DNSTT (custom)" "Update script lewat Features [17], lalu jalankan ulang setup.sh supaya binary bundel terpasang."
        fi
    else
        peringatan "Xray DNSTT gagal dipasang — lanjut pakai Xray resmi, DNSTT DeemXray tidak connect."
        catat_gagal_opsional "Binary Xray DNSTT (custom)" "Update script lewat Features [17], lalu jalankan ulang setup.sh supaya binary bundel terpasang."
    fi
    rm -f /tmp/xray-dnstt
else
    peringatan "File xray-dnstt.b64.part* tidak ada di repo — lanjut pakai Xray resmi, DNSTT DeemXray tidak connect."
    catat_gagal_opsional "Binary Xray DNSTT (custom)" "Update script lewat Features [17], lalu jalankan ulang setup.sh supaya binary bundel terpasang."
fi
ok "Xray terinstal: $(/usr/local/bin/xray version 2>/dev/null | head -n 1)"

# ------------------------------------------------------------------
# 7. Sertifikat TLS lewat acme.sh (standalone, gabung jadi satu .pem)
# ------------------------------------------------------------------
judul "Menerbitkan sertifikat TLS untuk ${DOMAIN}"

# acme.sh TIDAK dibundel di repo — diambil dari installer resminya.
# Coba ulang + cadangan tarball GitHub (audit fresh 23 Des 2026):
# dulu get.acme.sh hiccup sekali = instalasi mati total di sini.
if [ ! -x /root/.acme.sh/acme.sh ]; then
    info "Menginstal acme.sh..."
    for _coba in 1 2 3; do
        curl -fsSL --retry 2 --retry-delay 2 --max-time 120 \
            https://get.acme.sh 2>/dev/null | timeout 180 sh >/dev/null 2>&1 || true
        [ -x /root/.acme.sh/acme.sh ] && break
        [ "$_coba" -lt 3 ] && peringatan "Instal acme.sh gagal (percobaan ${_coba}/3), coba lagi..."
        sleep 3
    done
    unset _coba
    if [ ! -x /root/.acme.sh/acme.sh ]; then
        peringatan "get.acme.sh gagal — mencoba tarball acme.sh dari GitHub..."
        rm -rf /tmp/acme-src && mkdir -p /tmp/acme-src
        if curl -fsSL --retry 2 --retry-delay 2 --max-time 120 \
                -o /tmp/acme-src/acme.tar.gz \
                https://github.com/acmesh-official/acme.sh/archive/refs/heads/master.tar.gz \
            && tar xzf /tmp/acme-src/acme.tar.gz -C /tmp/acme-src \
            && timeout 180 bash /tmp/acme-src/acme.sh-master/acme.sh \
                --install --home /root/.acme.sh >/dev/null 2>&1; then
            ok "acme.sh terpasang dari tarball GitHub."
        fi
        rm -rf /tmp/acme-src
    fi
    [ -x /root/.acme.sh/acme.sh ] \
        || gagal "acme.sh gagal diinstal (get.acme.sh + GitHub sama-sama gagal). Periksa jaringan ke internet, lalu ulangi instalasi."
fi

# Port 80/443 harus kosong saat mode standalone dan nanti milik
# HAProxy. Image provider sering membawa apache2/lighttpd/caddy
# yang sudah jalan memegang 80 — dulu sertifikat gagal dua CA lalu
# HAProxy gagal bind. VPS ini khusus ROODYZAIN: matikan + disable.
for _web in apache2 lighttpd caddy; do
    if systemctl is-active --quiet "$_web" 2>/dev/null; then
        peringatan "${_web} sedang jalan memegang port web — dimatikan (port 80/443 milik HAProxy ROODYZAIN)."
        timeout 120 systemctl stop "$_web" 2>/dev/null || true
        systemctl disable "$_web" >/dev/null 2>&1 || true
    fi
done
unset _web
timeout 120 systemctl stop haproxy nginx 2>/dev/null || true

LEWATI_TERBIT=false
if [ -f /etc/haproxy/roodyzain.pem ]; then
    # Sertifikat lama masih berlaku >= 1 hari: jangan terbitkan ulang.
    # (acme.sh --issue mengembalikan kode 1 dalam kondisi ini, dan itu
    # bukan kegagalan — jadi dicek dulu di sini.)
    # Wajib cocok domain juga (audit fresh 23 Des 2026): sertifikat
    # lama domain LAIN yang masih berlaku dulu ikut dilewati, lalu
    # HAProxy menyajikan sertifikat salah domain / install-cert gagal.
    # -checkhost selalu exit 0 walau tidak cocok -> parse outputnya.
    if openssl x509 -in /etc/haproxy/roodyzain.pem -noout -checkend 86400 2>/dev/null \
        && openssl x509 -in /etc/haproxy/roodyzain.pem -noout \
            -checkhost "$DOMAIN" 2>/dev/null | grep -q "does match certificate"; then
        LEWATI_TERBIT=true
        info "Sertifikat lama masih berlaku untuk ${DOMAIN} — penerbitan dilewati."
    fi
fi

if [ "$LEWATI_TERBIT" = false ]; then
    info "Menerbitkan sertifikat (mode standalone, ECC)..."
    # timeout membunuh acme.sh bisa melewatkan post-hook — nyalakan lagi
    # HAProxy+Nginx sebelum gagal agar TLS pembeli tidak tertinggal mati.
    if ! timeout 300 /root/.acme.sh/acme.sh --issue -d "$DOMAIN" --standalone --keylength ec-256 --server letsencrypt --force --pre-hook "systemctl stop haproxy nginx" --post-hook "systemctl start haproxy nginx"; then
        # Cadangan ZeroSSL otomatis (23 Des 2026): Let's Encrypt kena
        # rate limit 5 sertifikat/domain sama/7 hari bikin instalasi
        # panel noob gagal total padahal DNS/port benar. Pola sama
        # seperti project/domain2, tapi TANPA prompt email — installer
        # panel jalan background, tidak ada yang menjawab prompt.
        # Email akun: RZ_ACME_EMAIL, lalu /etc/xray/acme-email, terakhir
        # admin@<domain>; disimpan supaya renew/domain2 memakai yang sama.
        peringatan "Let's Encrypt gagal (bisa rate limit), mencoba ZeroSSL..."
        ACME_EMAIL="${RZ_ACME_EMAIL:-}"
        [ -z "$ACME_EMAIL" ] && [ -s /etc/xray/acme-email ] && ACME_EMAIL="$(head -n 1 /etc/xray/acme-email)"
        [ -z "$ACME_EMAIL" ] && ACME_EMAIL="admin@${DOMAIN}"
        mkdir -p /etc/xray
        printf '%s\n' "$ACME_EMAIL" > /etc/xray/acme-email
        chmod 600 /etc/xray/acme-email
        timeout 120 /root/.acme.sh/acme.sh --register-account -m "$ACME_EMAIL" --server zerossl >/dev/null 2>&1 || true
        timeout 300 /root/.acme.sh/acme.sh --issue -d "$DOMAIN" --standalone --keylength ec-256 --server zerossl --force --pre-hook "systemctl stop haproxy nginx" --post-hook "systemctl start haproxy nginx" \
            || { timeout 120 systemctl start haproxy nginx 2>/dev/null || true; gagal "Gagal menerbitkan sertifikat untuk ${DOMAIN} (Let's Encrypt dan ZeroSSL sama-sama gagal). Periksa: (1) domain sudah mengarah ke IP VPS ini, (2) port 80 tidak dipakai service lain, (3) firewall VPS membuka port 80."; }
        ok "Sertifikat diterbitkan lewat ZeroSSL (cadangan)."
    fi
fi

# Pasang sertifikat + perintah reload yang dipakai acme.sh tiap renew:
# gabungkan cert + key menjadi satu file .pem untuk HAProxy.
mkdir -p /etc/haproxy
RZ_CERT_TERPASANG=0
if /root/.acme.sh/acme.sh --install-cert -d "$DOMAIN" --ecc \
    --fullchain-file /etc/haproxy/roodyzain.crt \
    --key-file /etc/haproxy/roodyzain.key \
    --reloadcmd "cat /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key > /etc/haproxy/roodyzain.pem; systemctl reload haproxy || true"; then
    RZ_CERT_TERPASANG=1
else
    # Sertifikat lama valid+cocok tapi acme.sh tidak mengenalnya
    # (home acme.sh hilang/baru): pem yang ada tetap bisa dipakai,
    # jangan gagalkan instalasi. Renew otomatis mungkin tidak jalan
    # sampai sertifikat diterbitkan ulang — catat sebagai opsional.
    if [ "$LEWATI_TERBIT" = true ] \
        && openssl x509 -in /etc/haproxy/roodyzain.pem -noout \
            -checkend 86400 >/dev/null 2>&1 \
        && openssl x509 -in /etc/haproxy/roodyzain.pem -noout \
            -checkhost "$DOMAIN" 2>/dev/null | grep -q "does match certificate"; then
        peringatan "acme.sh tidak mengenal sertifikat lama — pem lama tetap dipakai, renew otomatis belum tentu jalan."
        catat_gagal_opsional "Renew otomatis sertifikat" "Jalankan ulang setup.sh sesudah sertifikat lama kedaluwarsa, atau terbitkan ulang lewat menu ganti domain."
    else
        gagal "Gagal memasang sertifikat ke /etc/haproxy/."
    fi
fi

# Gabung ulang hanya bila crt/key hasil install-cert ada; jalur
# sertifikat lama di atas pem-nya sudah utuh, jangan ditimpa kosong.
if [ "$RZ_CERT_TERPASANG" = "1" ] && [ -s /etc/haproxy/roodyzain.crt ] \
    && [ -s /etc/haproxy/roodyzain.key ]; then
    cat /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key > /etc/haproxy/roodyzain.pem
fi
unset RZ_CERT_TERPASANG
[ -s /etc/haproxy/roodyzain.pem ] \
    || gagal "File sertifikat /etc/haproxy/roodyzain.pem kosong/tidak ada."
chmod 600 /etc/haproxy/roodyzain.pem
ok "Sertifikat tersimpan di /etc/haproxy/roodyzain.pem"

# ------------------------------------------------------------------
# 8. Pasang config Xray (template -> config jadi, UUID fresh)
# ------------------------------------------------------------------
judul "Menyiapkan config Xray"

# Backup config lama SEBELUM ditimpa (22 Des 2026): Xray, HAProxy,
# Nginx, DB akun, OpenVPN — bertimestamp di /root, mode 700.
# Berlaku juga bila tidak ada akun (config custom operator selamat).
RZ_BACKUP_REINSTALL=""
if [ -f /etc/xray/config.json ] || [ -f /etc/haproxy/haproxy.cfg ] \
    || [ -f /etc/nginx/nginx.conf ]; then
    RZ_BACKUP_REINSTALL="/root/roodyzain-backup-reinstall-$(date +%Y%m%d-%H%M%S)"
    [ -e "$RZ_BACKUP_REINSTALL" ] && RZ_BACKUP_REINSTALL="${RZ_BACKUP_REINSTALL}-$$"
    if rz_backup_sebelum_timpa "" "$RZ_BACKUP_REINSTALL"; then
        peringatan "Config lama di-backup ke ${RZ_BACKUP_REINSTALL} sebelum ditimpa."
    else
        gagal "Backup config lama ke ${RZ_BACKUP_REINSTALL} gagal — instalasi dihentikan, config lama belum ditimpa."
    fi
fi

# Template memakai satu UUID nol (00000000-...) sebagai identitas awal
# di semua inbound. Ganti semuanya dengan SATU UUID baru yang sama,
# supaya satu identitas awal berlaku di semua protokol.
UUID_AWAL="$(cat /proc/sys/kernel/random/uuid)"
cp "${REPO_DIR}/fodder/xray/xray.json" /etc/xray/config.json
sed -i "s/00000000-0000-0000-0000-000000000000/${UUID_AWAL}/g" /etc/xray/config.json
# Domain DNSTT DeemXray di inbound vless-dnstt (placeholder template).
sed -i "s/dnstt\.invalid/${DOMAIN_DNSTT}/g" /etc/xray/config.json
chmod 644 /etc/xray/config.json

# Install ulang berisi akun: gabung client lama dari backup ke
# config baru. Sudah divalidasi kering di langkah 2b; bila tetap
# gagal di sini, config lama dipulihkan dan instalasi berhenti —
# akun pembeli tidak hilang.
if [ "${AKUN_LAMA:-0}" = "1" ]; then
    if _DIGABUNG="$(rz_gabung_client_lama "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" /etc/xray/config.json)"; then
        ok "${_DIGABUNG} client lama dipertahankan ke config baru."
    else
        cp -a "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" /etc/xray/config.json
        gagal "Penggabungan client lama gagal — config lama dipulihkan dari ${RZ_BACKUP_REINSTALL}, instalasi dihentikan."
    fi
    unset _DIGABUNG
fi

# Periksa dulu config-nya valid sebelum service dinyalakan.
# Inbound vless-dnstt listen 127.0.0.1:5353 (bukan UDP 53) — query
# DNSTT diteruskan binary SlowDNS gabungan dari UDP 53, jadi tidak
# bentrok bind seperti DNSTT Xray lama yang dihapus 11 Des 2026.
if ! /usr/local/bin/xray run -test -config /etc/xray/config.json >/dev/null 2>&1; then
    if [ -n "$RZ_BACKUP_REINSTALL" ] && [ -f "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" ]; then
        cp -a "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" /etc/xray/config.json
        gagal "Config baru tidak valid menurut 'xray run -test' — config lama dipulihkan dari ${RZ_BACKUP_REINSTALL}, instalasi dihentikan."
    fi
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
# Best-effort (audit fresh 23 Des 2026): gen-dh di 1 CPU lambat bisa
# lewat timeout 600, easy-rsa layout beda, atau /dev/net/tun tidak
# ada (VPS container/NAT) — dulu semua itu membunuh instalasi total
# padahal Xray/panel/SSH sudah siap. Gagal OpenVPN = catatan
# opsional, instalasi utama lanjut.
OPENVPN_SIAP=false
if [ ! -e /dev/net/tun ]; then
    peringatan "/dev/net/tun tidak ada — OpenVPN dilewati (VPS container/NAT tanpa TUN)."
    catat_gagal_opsional "OpenVPN" "Aktifkan TUN di panel provider VPS, lalu jalankan ulang setup.sh."
elif (
    set -e
    # PKI dibuat dengan easy-rsa (batch, tanpa prompt). Config server
    # diutamakan dari fodder/openvpn/server.conf (TCP); bila tidak ada,
    # ditulis inline (UDP) sebagai cadangan.
    info "Membuat PKI OpenVPN (easy-rsa)..."
    rm -rf /etc/openvpn/easy-rsa
    cp -r /usr/share/easy-rsa /etc/openvpn/easy-rsa || exit 1
    cd /etc/openvpn/easy-rsa || exit 1
    export EASYRSA_BATCH=1
    export EASYRSA_REQ_CN="ROODYZAIN-CA"
    ./easyrsa init-pki >/dev/null 2>&1 || exit 1
    ./easyrsa build-ca nopass >/dev/null 2>&1 || exit 1
    # build-server-full TIDAK mendukung EASYRSA_REQ_CN eksternal (error:
    # "does not support setting an external commonName") — lepas dulu
    # supaya CN server diambil dari argumen ("server"). Tanpa ini,
    # instalasi gagal diam-diam di Debian 12 (easy-rsa 3.1.0) karena
    # output dibuang ke /dev/null dan set -e menghentikan script.
    unset EASYRSA_REQ_CN
    ./easyrsa build-server-full server nopass >/dev/null 2>&1 || exit 1
    info "Membuat parameter Diffie-Hellman (bisa 1-2 menit, mohon tunggu)..."
    timeout 600 ./easyrsa gen-dh >/dev/null 2>&1 || exit 1
    openvpn --genkey secret /etc/openvpn/ta.key || exit 1
    cd "$REPO_DIR"

    mkdir -p /etc/openvpn/server || exit 1
    if [ -f "${REPO_DIR}/fodder/openvpn/server.conf" ]; then
        cp /etc/openvpn/easy-rsa/pki/ca.crt /etc/openvpn/server/ca.crt || exit 1
        cp /etc/openvpn/easy-rsa/pki/issued/server.crt /etc/openvpn/server/server.crt || exit 1
        cp /etc/openvpn/easy-rsa/pki/private/server.key /etc/openvpn/server/server.key || exit 1
        cp /etc/openvpn/easy-rsa/pki/dh.pem /etc/openvpn/server/dh.pem || exit 1
        cp /etc/openvpn/ta.key /etc/openvpn/server/ta.key || exit 1
        cp "${REPO_DIR}/fodder/openvpn/server.conf" /etc/openvpn/server/server.conf || exit 1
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

); then
    OPENVPN_SIAP=true
else
    peringatan "OpenVPN gagal disiapkan — dilewati, instalasi utama lanjut."
    catat_gagal_opsional "OpenVPN" "Cek easy-rsa/OpenVPN, lalu jalankan ulang setup.sh."
    cd "$REPO_DIR" || true
fi
ok "Dropbear (109/143) dan SSH (22) siap."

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
# Buffer UDP DISENGAJA kecil: cap 212992, kernel menggandakan jadi
# rb/tb 425984 (416KB) di ss. Buffer besar (4MB apalagi 25MB) bikin
# paket DNS antre lama (bufferbloat) -> SlowDNS berat/RTO (tes HP
# Saitama 22 Des 2026: 416KB paling enak).
net.core.rmem_max=212992
net.core.wmem_max=212992
net.core.rmem_default=212992
net.core.wmem_default=212992
net.ipv4.udp_mem=4096 16384 33554432
EOF
fi
# Cap buffer UDP 416KB di file zz-* supaya diproses TERAKHIR dan
# menang dari bbr.conf (16MB) / file sysctl lain yang menaikkan buffer.
cat > /etc/sysctl.d/zz-roodyzain-udp-buffer.conf <<'EOF'
# Buffer UDP SlowDNS/DNSTT cap 212992 -> ss rb/tb 425984 (416KB).
# Buffer besar terasa berat di HP (bufferbloat), tes 22 Des 2026.
net.core.rmem_max=212992
net.core.wmem_max=212992
net.core.rmem_default=212992
net.core.wmem_default=212992
EOF
sysctl --system >/dev/null 2>&1 || true

# Buka port yang dipakai ROODYZAIN (tambah bila belum ada), lalu simpan
# supaya aturan bertahan setelah reboot.
RZ_IPTABLES_GAGAL=0
tambah_aturan() { # tambah_aturan <proto> <port>
    local proto="$1" port="$2"
    if ! iptables -C INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null; then
        # Best-effort (audit fresh 23 Des 2026): VPS container tanpa
        # CAP_NET_ADMIN iptables-nya menolak — dulu set -e membunuh
        # instalasi di sini padahal port bisa saja sudah terbuka
        # dari firewall provider. Peringatkan sekali, lanjut.
        if ! iptables -I INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null; then
            if [ "$RZ_IPTABLES_GAGAL" = "0" ]; then
                RZ_IPTABLES_GAGAL=1
                peringatan "iptables menolak aturan (VPS container?) — buka port 22/80/443/8080/53/1194 manual di firewall provider bila belum terbuka."
                catat_gagal_opsional "Aturan iptables" "Buka port ROODYZAIN di firewall/security group provider."
            fi
        fi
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
        catat_gagal_opsional "UDP Custom (UDP HC)" "Jalankan ulang setup.sh untuk unduh ulang; bila checksum upstream berubah, perbarui UDP_CUSTOM_SHA256 di setup.sh dulu."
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
        catat_gagal_opsional "BadVPN (badvpn-udpgw)" "Jalankan ulang: RZ_INSTALL_BADVPN=1 bash setup.sh"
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
            catat_gagal_opsional "Hysteria2" "Jalankan ulang setup.sh untuk unduh ulang; bila checksum upstream berubah, perbarui HYSTERIA_SHA256 di setup.sh dulu."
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
                catat_gagal_opsional "Hysteria2" "Cek: systemctl status hysteria2 --no-pager ; journalctl -u hysteria2 -n 50 — lalu jalankan ulang setup.sh."
            fi
        else
            peringatan "Sertifikat Hysteria2 tidak bisa dipisah — Hysteria2 dilewati."
            catat_gagal_opsional "Hysteria2" "Periksa sertifikat /etc/haproxy/roodyzain.pem, lalu jalankan ulang setup.sh."
        fi
    fi
else
    peringatan "Sertifikat /etc/haproxy/roodyzain.pem tidak ada — Hysteria2 dilewati."
    catat_gagal_opsional "Hysteria2" "Terbitkan sertifikat dulu (jalankan ulang setup.sh), Hysteria2 ikut terpasang sesudahnya."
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

# nginx WAJIB restart sebelum HAProxy: nginx yang jalan dari config
# bawaan paket (post-hook acme menyalakannya lagi) masih memegang
# port 80, HAProxy gagal bind "Address already in use" (tes fresh
# panel noob 22 Des 2026). Config nginx baru hanya listen loopback.
timeout 120 systemctl stop haproxy nginx >/dev/null 2>&1 || true

LAYANAN=(
    "xray.service"
    "nginx.service"
    "haproxy.service"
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
        # OpenVPN opsional (TUN bisa tidak ada di VPS container/NAT):
        # gagalnya dicatat, bukan menggagalkan instalasi panel/Xray.
        if [ "$svc" = "openvpn-server@server.service" ]; then
            peringatan "OpenVPN gagal enable — dilewati."
            catat_gagal_opsional "OpenVPN" "Aktifkan TUN di panel provider, lalu jalankan ulang setup.sh."
            continue
        fi
        gagal "systemctl enable ${svc} gagal. Periksa: journalctl -u ${svc} -n 50"
    fi
    if ! timeout 120 systemctl restart "$svc" >/dev/null 2>&1; then
        if [ "$svc" = "openvpn-server@server.service" ]; then
            peringatan "OpenVPN gagal start — dilewati."
            catat_gagal_opsional "OpenVPN" "Cek: journalctl -u openvpn-server@server -n 50 ; pastikan /dev/net/tun ada, lalu jalankan ulang setup.sh."
            continue
        fi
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
    timeout 120 systemctl restart udp-custom.service >/dev/null 2>&1 || { peringatan "udp-custom.service gagal start."; catat_gagal_opsional "UDP Custom (UDP HC)" "Cek: systemctl status udp-custom --no-pager ; journalctl -u udp-custom -n 50"; }
fi
if [ -x /usr/bin/badvpn-udpgw ]; then
    for p in 7100 7200 7300; do
        systemctl enable "badvpn-${p}.service" >/dev/null 2>&1 || true
        timeout 120 systemctl restart "badvpn-${p}.service" >/dev/null 2>&1 || { peringatan "badvpn-${p}.service gagal start."; catat_gagal_opsional "BadVPN (badvpn-udpgw)" "Cek: systemctl status badvpn-${p} --no-pager ; journalctl -u badvpn-${p} -n 50"; }
    done
fi

# Hysteria2: nyalakan hanya bila binernya ada (best-effort).
if [ -x /usr/local/bin/hysteria ] && [ -f /etc/systemd/system/hysteria2.service ]; then
    systemctl enable hysteria2.service >/dev/null 2>&1 || true
    timeout 120 systemctl restart hysteria2.service >/dev/null 2>&1 || { peringatan "hysteria2.service gagal start."; catat_gagal_opsional "Hysteria2" "Cek: systemctl status hysteria2 --no-pager ; journalctl -u hysteria2 -n 50 — lalu jalankan ulang setup.sh."; }
fi

ok "Service inti berjalan."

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
    RZ_SLOWDNS_DOMAIN="slow.${DOMAIN}" RZ_DNSTT_DOMAIN="$DOMAIN_DNSTT" RZ_DOMAIN="$DOMAIN" \
        /usr/bin/install-slowdns-1ftunnel --auto \
        || peringatan "SlowDNS 1FTunnel belum aktif — pasang belakangan lewat menu Features [16] (install-slowdns-1ftunnel)."
else
    peringatan "install-slowdns-1ftunnel tidak ditemukan di /usr/bin — SlowDNS dilewati."
fi
# apt sslh bisa ikut menarik apache2 (tercatat 12 Des 2026) yang
# sesudah reboot bisa merebut port 80 dari HAProxy — matikan lagi.
if systemctl is-active --quiet apache2 2>/dev/null; then
    peringatan "apache2 ikut terpasang/berjalan — dimatikan (port 80 milik HAProxy)."
    timeout 120 systemctl stop apache2 2>/dev/null || true
    systemctl disable apache2 >/dev/null 2>&1 || true
fi
# Installer SlowDNS bisa exit 0 walau DILEWATI (bundel tidak lolos
# SHA) — jadi status akhir diverifikasi dari service-nya langsung,
# bukan dari kode keluar. Begitu juga Hysteria2 + UDP Custom:
# ringkasan akhir tidak boleh bilang lengkap bila belum aktif.
if ! systemctl is-active --quiet slowdns-1ftunnel 2>/dev/null; then
    catat_gagal_opsional "SlowDNS 1FTunnel (UDP 53)" "Pasang belakangan lewat menu Features [16] (install-slowdns-1ftunnel), pastikan record NS slow.${DOMAIN} + ${DOMAIN_DNSTT} menunjuk ke VPS ini."
fi
if ! systemctl is-active --quiet hysteria2 2>/dev/null; then
    catat_gagal_opsional "Hysteria2" "Jalankan ulang setup.sh; cek: systemctl status hysteria2 --no-pager"
fi
if [ ! -x /usr/bin/udp-custom ] || ! systemctl is-active --quiet udp-custom 2>/dev/null; then
    catat_gagal_opsional "UDP Custom (UDP HC)" "Jalankan ulang setup.sh untuk unduh ulang; cek: systemctl status udp-custom --no-pager"
fi

# ------------------------------------------------------------------
# 16. Ringkasan selesai
# ------------------------------------------------------------------
# clear GAGAL (exit 1) bila TERM=dumb/tidak ada TTY — jalur panel
# mengoper TERM=dumb, dan set -e membuat installer mati di sini
# sesudah semua service aktif (tes fresh noob 22 Des 2026).
clear 2>/dev/null || true
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo -e "${HIJAU}        $(rz_judul_selesai)        ${RESET}"
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo ""
echo -e "  Domain        : ${BIRU}${DOMAIN}${RESET}"
echo -e "  Domain DNSTT  : ${BIRU}${DOMAIN_DNSTT}${RESET}  (buat record NS ke VPS ini)"
echo -e "  Kota / ISP    : $(cat /etc/xray/city) / $(cat /etc/xray/isp)"
if [ -n "${RZ_BACKUP_REINSTALL:-}" ]; then
    echo -e "  Backup lama   : ${RZ_BACKUP_REINSTALL}"
fi
echo ""
rz_tampil_gagal_opsional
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
