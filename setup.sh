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
#   - Xray core resmi XTLS HANYA sebagai cadangan bila bundel core
#     sendiri di repo gagal dipasang (bundel dipasang dulu, langkah 6)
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
    mkdir -p /var/lock 2>/dev/null || true
    if [ ! -d /var/lock ] || [ ! -w /var/lock ]; then
        echo "[GAGAL] /var/lock tidak bisa ditulis — lock instalasi tidak bisa dibuat. Periksa /var/lock (symlink ke /run/lock), lalu ulangi." >&2
        exit 1
    fi
    exec 9>/var/lock/roodyzain-install.lock
    if [ -n "${RZ_LOCK_HELD:-}" ]; then
        flock -w 30 9 || { echo "[GAGAL] Instalasi ROODYZAIN lain sedang berjalan." | tee -a /var/log/roodyzain-install.log >&2; exit 1; }
    elif ! flock -n 9; then
        echo "[GAGAL] Instalasi ROODYZAIN lain sedang berjalan. Tunggu selesai (tail -f /var/log/roodyzain-install.log), jangan jalankan dua kali." >&2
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
    RZ_GAGAL_TERCETAK=1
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
# Penanda gagal global (audit terminal): set -e membunuh script di
# perintah bare (cp/mkdir/systemctl) TANPA pesan [GAGAL] — log
# background tidak memuat SELESAI maupun GAGAL sehingga instalasi
# yang sudah mati tampak masih jalan/nyangkut. Trap EXIT ini
# mencetak [GAGAL] untuk setiap exit non-nol yang belum mencetaknya
# (gagal() memasang flag), lalu menutup+menunggu tee log supaya
# baris terakhir tidak hilang di buffer.
RZ_GAGAL_TERCETAK=0
RZ_TEE_PID=""
rz_trap_exit() {
    local rc=$?
    if [ "$rc" -ne 0 ] && [ "${RZ_GAGAL_TERCETAK:-0}" != "1" ]; then
        echo -e "${MERAH}[GAGAL]${RESET} Instalasi berhenti tak terduga (kode ${rc}) — lihat baris terakhir di atas / ${LOG_INSTALL:-/var/log/roodyzain-install.log}, betulkan penyebabnya lalu jalankan ulang setup.sh." >&2
    fi
    if [ -n "${RZ_TEE_PID:-}" ]; then
        exec 1>&- 2>&-
        wait "$RZ_TEE_PID" 2>/dev/null || true
    fi
    exit "$rc"
}
trap rz_trap_exit EXIT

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
    command -v python3 >/dev/null 2>&1 || { echo "python3 belum terpasang" >&2; return 127; }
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

# rz_proto_tags <proto> — semua tag inbound protokol itu di template
# baru, TERMASUK *-ws-proxy dan *-ws-slowdns/xhttp/dnstt. rzlib
# rz_proto_inbounds tidak memuat ws-proxy (mirror terpisah di
# rz_xray_add), jadi daftar di sini eksplisit lengkap.
rz_proto_tags() {
    case "$1" in
        vmess)       echo "vmess-ws vmess-ws-proxy vmess-grpc vmess-httpupgrade vmess-xhttp vmess-slowdns vmess-ws-slowdns" ;;
        vless)       echo "vless-ws vless-ws-proxy vless-grpc vless-httpupgrade vless-xhttp vless-slowdns vless-ws-slowdns vless-dnstt vless-dnstt-alias" ;;
        trojan)      echo "trojan-ws trojan-ws-proxy trojan-grpc trojan-httpupgrade trojan-xhttp trojan-slowdns trojan-ws-slowdns" ;;
        shadowsocks) echo "ss-ws ss-ws-proxy ss-grpc" ;;
        *)           echo "" ;;
    esac
}

# rz_gabung_client_lama <config-lama> <config-baru> [prefix]
# FAN-OUT (audit terminal 23 Des 2026): dulu client hanya disalin ke
# tag yang sama persis di config lama — akun lama yang dulu hanya ada
# di *-ws (install sebelum ws-proxy/xhttp/ws-slowdns ada) tidak masuk
# inbound baru, jadi jalur baru akun itu mati walau akunnya "selamat".
# Sekarang client unik per protokol (email+id/password) disisipkan ke
# SEMUA inbound protokolnya di config baru yang punya marker, lalu
# diverifikasi per user: tiap user wajib ada di tiap inbound
# protokolnya. Semua dibangun di memori + divalidasi JSON dulu;
# config baru hanya ditulis (atomik, mode 600) bila seluruhnya valid.
# Cetak jumlah client unik yang digabung. Exit 1 (config baru tidak
# disentuh) bila parse/marker/verifikasi gagal. Client expired
# (DB utama), terkunci limitip (lockfile), dan trial kedaluwarsa
# (epoch .trial.db) DISARING memakai DB+lockfile di bawah prefix
# (default produksi "") dan jumlah saringannya dilaporkan ke
# stderr — restore config lama tidak menghidupkan mereka lagi.
# Client tanpa baris DB tetap digabung (tidak terbukti expired;
# selisihnya dilaporkan rz_cocok_db_config), kredensial lama yang
# tidak cocok DB user yang sama disaring.
rz_gabung_client_lama() {
    command -v python3 >/dev/null 2>&1 || { echo "python3 belum terpasang" >&2; return 127; }
    RZ_CFG_LAMA="$1" RZ_CFG_BARU="$2" RZ_GABUNG_PREFIX="${3:-}" \
        python3 - <<'PYEOF'
import datetime, json, os, re, sys, tempfile, time

marker = "// __RZ_CLIENTS__"
TAGS = {
    "vmess": "vmess-ws vmess-ws-proxy vmess-grpc vmess-httpupgrade vmess-xhttp vmess-slowdns vmess-ws-slowdns".split(),
    "vless": "vless-ws vless-ws-proxy vless-grpc vless-httpupgrade vless-xhttp vless-slowdns vless-ws-slowdns vless-dnstt vless-dnstt-alias".split(),
    "trojan": "trojan-ws trojan-ws-proxy trojan-grpc trojan-httpupgrade trojan-xhttp trojan-slowdns trojan-ws-slowdns".split(),
    "shadowsocks": "ss-ws ss-ws-proxy ss-grpc".split(),
}

def baca(path):
    with open(path) as f:
        return f.read()

def parse(text):
    stripped = "\n".join(
        ln for ln in text.splitlines()
        if not ln.strip().startswith("//") and not ln.strip().startswith("###")
    )
    return json.loads(stripped)

def normalisasi(proto, c):
    email = c.get("email")
    if proto == "vmess":
        return {"id": c.get("id"), "alterId": c.get("alterId", 0), "email": email}
    if proto == "vless":
        out = {"id": c.get("id"), "email": email}
        if c.get("flow"):
            out["flow"] = c["flow"]
        return out
    if proto == "trojan":
        return {"password": c.get("password"), "email": email}
    if proto == "shadowsocks":
        return {"method": c.get("method") or "aes-128-gcm",
                "password": c.get("password"), "email": email}
    return None

try:
    lama = parse(baca(os.environ["RZ_CFG_LAMA"]))
    baru_text = baca(os.environ["RZ_CFG_BARU"])
    baru = parse(baru_text)
except (OSError, ValueError) as e:
    print("gabung client lama: config tidak bisa di-parse: %s" % e, file=sys.stderr)
    sys.exit(1)

# DB + lockfile untuk saringan expired/terkunci/trial.
prefix = os.environ.get("RZ_GABUNG_PREFIX", "")
now_epoch = int(os.environ.get("RZ_NOW_EPOCH") or time.time())
today = os.environ.get("RZ_TODAY") or datetime.date.today().isoformat()
db_utama, db_trial, user_db = {}, {}, {}
for proto in TAGS:
    for nama, tujuan in ((".%s.db" % proto, db_utama),
                         (".trial.db", db_trial)):
        try:
            lines = open("%s/etc/xray/%s/%s" % (prefix, proto, nama)).read().splitlines()
        except OSError:
            continue
        for ln in lines:
            b = ln.split()
            if len(b) == 4 and b[0] == "###":
                tujuan[(proto, b[1], b[3])] = b[2]
                user_db.setdefault((proto, b[1]), set()).add(b[3])

def alasan_saring(proto, email, cred):
    lock = "%s/etc/xray/limitip-state/locked/%s" % (prefix, email)
    if os.path.isfile(lock):
        return "terkunci limitip"
    epoch = db_trial.get((proto, email, cred))
    if epoch is not None:
        if not epoch.isdigit() or not (1577836800 <= int(epoch) < 4102444800):
            return "trial tidak terparse"
        if int(epoch) <= now_epoch:
            return "trial kedaluwarsa"
        return ""  # trial masih berlaku: aktif walau tanggal DB lewat
    exp = db_utama.get((proto, email, cred))
    if exp is not None:
        try:
            datetime.date.fromisoformat(exp)
        except ValueError:
            return "exp DB tidak valid"
        if exp < today:
            return "expired"
        return ""
    if (proto, email) in user_db:
        return "kredensial tidak cocok DB"
    return ""

# Client unik per protokol dari config lama (tag lama apa pun),
# sesudah saringan expired/terkunci/trial kedaluwarsa.
per_proto = {}
tersaring = {}
for ib in lama.get("inbounds", []):
    proto = ib.get("protocol")
    if proto not in TAGS:
        continue
    for c in (ib.get("settings") or {}).get("clients") or []:
        if not (isinstance(c, dict) and c.get("email")):
            continue
        kunci = (c.get("email"), c.get("id") or c.get("password") or "")
        if not kunci[1]:
            continue
        if kunci in per_proto.get(proto, {}) or \
                (proto, kunci) in tersaring:
            continue
        alasan = alasan_saring(proto, kunci[0], kunci[1])
        if alasan:
            tersaring[(proto, kunci)] = alasan
            continue
        per_proto.setdefault(proto, {})[kunci] = normalisasi(proto, c)
if tersaring:
    per_alasan = {}
    for (proto, (email, _cred)), alasan in sorted(tersaring.items()):
        per_alasan[alasan] = per_alasan.get(alasan, 0) + 1
        print("gabung client lama: disaring %s user %s (%s)"
              % (proto, email, alasan), file=sys.stderr)
    print("gabung client lama: %d client disaring (%s)"
          % (len(tersaring),
             ", ".join("%s %d" % kv for kv in sorted(per_alasan.items()))),
          file=sys.stderr)

# Tag tujuan yang benar-benar ada di config baru.
tag_baru = {}
for ib in baru.get("inbounds", []):
    if ib.get("tag"):
        tag_baru[ib["tag"]] = ib.get("protocol")

total = 0
for proto, clients_map in per_proto.items():
    clients = list(clients_map.values())
    if not clients:
        continue
    tujuan = [t for t in TAGS[proto] if t in tag_baru]
    if not tujuan:
        print("gabung client lama: tidak ada inbound %s di config baru" % proto,
              file=sys.stderr)
        sys.exit(1)
    hilang = [t for t in TAGS[proto] if t not in tag_baru]
    if hilang:
        print("gabung client lama: inbound %s hilang di config baru: %s"
              % (proto, ",".join(hilang)), file=sys.stderr)
        sys.exit(1)
    for tag in tujuan:
        m = re.search(r'"tag"\s*:\s*"' + re.escape(tag) + r'"', baru_text)
        mi = baru_text.find(marker, m.start()) if m else -1
        if mi < 0:
            print("gabung client lama: marker tidak ditemukan setelah tag '%s'" % tag,
                  file=sys.stderr)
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
    hasil = parse(baru_text)
except ValueError as e:
    print("gabung client lama: hasil gabungan bukan JSON valid: %s" % e, file=sys.stderr)
    sys.exit(1)

# Verifikasi per user: tiap client wajib ada di SEMUA inbound
# protokolnya, tepat satu kali per inbound.
isi = {}
for ib in hasil.get("inbounds", []):
    emails = [c.get("email") for c in (ib.get("settings") or {}).get("clients") or []
              if isinstance(c, dict) and c.get("email")]
    isi[ib.get("tag")] = emails
for proto, clients_map in per_proto.items():
    for (email, _id) in clients_map:
        for tag in TAGS[proto]:
            if isi.get(tag, []).count(email) != 1:
                print("gabung client lama: verifikasi gagal, user '%s' (%s) "
                      "tidak tepat satu di inbound '%s'" % (email, proto, tag),
                      file=sys.stderr)
                sys.exit(1)

cfg_baru = os.environ["RZ_CFG_BARU"]
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(cfg_baru) or ".", prefix=".rz-cfg-")
try:
    with os.fdopen(fd, "w") as f:
        f.write(baru_text)
    os.chmod(tmp, 0o600)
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

# rz_verifikasi_fanout <config> — tiap email ber-protokol wajib ada
# tepat satu kali di semua inbound protokolnya. Cetak baris masalah,
# return 1 bila ada. Dipakai sesudah gabung di langkah 8.
rz_verifikasi_fanout() {
    command -v python3 >/dev/null 2>&1 || { echo "python3 belum terpasang" >&2; return 127; }
    RZ_CFG_UJI="$1" python3 - <<'PYEOF'
import json, os, sys
TAGS = {
    "vmess": "vmess-ws vmess-ws-proxy vmess-grpc vmess-httpupgrade vmess-xhttp vmess-slowdns vmess-ws-slowdns".split(),
    "vless": "vless-ws vless-ws-proxy vless-grpc vless-httpupgrade vless-xhttp vless-slowdns vless-ws-slowdns vless-dnstt vless-dnstt-alias".split(),
    "trojan": "trojan-ws trojan-ws-proxy trojan-grpc trojan-httpupgrade trojan-xhttp trojan-slowdns trojan-ws-slowdns".split(),
    "shadowsocks": "ss-ws ss-ws-proxy ss-grpc".split(),
}
try:
    with open(os.environ["RZ_CFG_UJI"]) as f:
        text = f.read()
    cfg = json.loads("\n".join(
        ln for ln in text.splitlines()
        if not ln.strip().startswith("//") and not ln.strip().startswith("###")))
except (OSError, ValueError) as e:
    print("config tidak bisa di-parse: %s" % e)
    sys.exit(1)
isi, user_proto = {}, {}
for ib in cfg.get("inbounds", []):
    proto, tag = ib.get("protocol"), ib.get("tag")
    emails = [c.get("email") for c in (ib.get("settings") or {}).get("clients") or []
              if isinstance(c, dict) and c.get("email")]
    isi[tag] = emails
    if proto in TAGS:
        for e in emails:
            user_proto.setdefault((proto, e), set()).add(tag)
masalah = []
for (proto, email) in sorted(user_proto):
    for tag in TAGS[proto]:
        n = isi.get(tag, []).count(email)
        if n != 1:
            masalah.append("%s user %s di inbound %s: %d kali (wajib 1)"
                           % (proto, email, tag, n))
for m in masalah:
    print(m)
sys.exit(1 if masalah else 0)
PYEOF
}

# rz_backup_sebelum_timpa <prefix> <dir-backup>
# Salin config yang akan ditimpa installer (Xray, HAProxy, Nginx,
# DB akun, OpenVPN) ke dir backup, mempertahankan struktur path.
# Prefix kosong di produksi; mock mengarahkannya ke /tmp.
# Dir backup mode 700 — isinya UUID/password akun + kunci OpenVPN.
rz_backup_sebelum_timpa() {
    local prefix="$1" tujuan="$2" berkas rel
    case "$tujuan" in ''|/) return 1 ;; esac
    mkdir -p "$tujuan" || return 1
    chmod 700 "$tujuan" || return 1
    # cp -aL (audit terminal): cp -a mempertahankan symlink, jadi
    # backup config yang berupa symlink menunjuk file live yang lalu
    # ditimpa installer — isi backup ikut berubah, bukan salinan.
    # Daftar file dilengkapi yang ikut ditimpa installer tapi dulu
    # tidak di-backup: token Telegram, sertifikat HAProxy/Hysteria2,
    # default Dropbear, jail fail2ban, cron ROODYZAIN.
    for rel in etc/xray/config.json etc/xray/domain etc/xray/domain2 \
               etc/xray/dnstt-domain etc/xray/slowdns-domain \
               etc/xray/slowdns-x1ft-domain \
               etc/xray/slowdns-ns1ft-domain \
               etc/xray/slowdns-surya-domain \
               etc/xray/slowdns-max-domain \
               etc/xray/limitip.db etc/xray/limitip.conf \
               etc/xray/telegram.conf etc/xray/acme-email \
               etc/systemd/resolved.conf \
               etc/haproxy/haproxy.cfg etc/haproxy/roodyzain.pem \
               etc/haproxy/roodyzain.crt etc/haproxy/roodyzain.key \
               etc/nginx/nginx.conf etc/nginx/conf.d/xray.conf \
               etc/hysteria2/config.yaml etc/hysteria2/fullchain.cer \
               etc/hysteria2/key.pem etc/ssh/sshd_config \
               etc/default/dropbear etc/dropbear/banner \
               etc/fail2ban/jail.local etc/cron.d/roodyzain \
               etc/openvpn/ta.key; do
        if [ -f "${prefix}/${rel}" ]; then
            mkdir -p "${tujuan}/$(dirname "$rel")" || return 1
            cp -aL "${prefix}/${rel}" "${tujuan}/${rel}" || return 1
        fi
    done
    if [ -d "${prefix}/etc/xray" ]; then
        while IFS= read -r berkas; do
            [ -n "$berkas" ] || continue
            rel="${berkas#"${prefix}/"}"
            mkdir -p "${tujuan}/$(dirname "$rel")" || return 1
            cp -aL "$berkas" "${tujuan}/${rel}" || return 1
        done <<EOF
$(find "${prefix}/etc/xray" -name '*.db' \( -type f -o -type l \) 2>/dev/null)
EOF
    fi
    for rel in etc/openvpn/server etc/openvpn/easy-rsa/pki \
               etc/xray/limitip-state etc/nginx/conf.d; do
        if [ -d "${prefix}/${rel}" ]; then
            mkdir -p "${tujuan}/$(dirname "$rel")" || return 1
            # Tujuan bisa sudah ada (conf.d dari salinan xray.conf di
            # atas): cp -a ke dir yang ada menyarang jadi conf.d/conf.d.
            # Hapus dulu salinan parsialnya, baru salin dir utuh.
            rm -rf "${tujuan}/${rel}" || return 1
            cp -aL "${prefix}/${rel}" "${tujuan}/${rel}" || return 1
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
# ------------------------------------------------------------------
# Fungsi audit instalasi ulang / fresh (23 Des 2026)
# ------------------------------------------------------------------
# Semua fungsi di bawah menerima path/prefix sebagai argumen (atau
# override env RZ_PF_*/RZ_*_BIN) supaya bisa diuji mock di /tmp tanpa
# menyentuh sistem live. Produksi memanggilnya dengan path asli.

# rz_domain_valid <domain> — format FQDN ketat (label 1-63, total
# <=253, ada titik, tidak mulai/akhir hyphen/titik).
rz_domain_valid() {
    local d="${1:-}"
    [ -n "$d" ] && [ "${#d}" -le 253 ] || return 1
    [[ "$d" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$ ]]
}

# rz_normalisasi_domain <domain> — huruf kecil, tanpa spasi, titik
# akhir (FQDN root) dibuang.
rz_normalisasi_domain() {
    printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]' \
        | sed 's/\.$//'
}

# rz_deteksi_db_lama <prefix> — isi RZ_DB_XRAY_BERISI /
# RZ_DB_NONXRAY_BERISI (1 bila ada baris ### di DB terkait).
# Non-Xray = SSH + Hysteria2: akunnya hidup di /etc/passwd dan
# /etc/hysteria2/config.yaml, bukan di client config.json, jadi
# install ulang SSH/Hysteria-saja TIDAK boleh ditolak hanya karena
# tidak ada client Xray ber-email.
rz_deteksi_db_lama() {
    local prefix="$1" db
    RZ_DB_XRAY_BERISI=0
    RZ_DB_NONXRAY_BERISI=0
    for db in "${prefix}/etc/xray/vmess/.vmess.db" \
              "${prefix}/etc/xray/vmess/.trial.db" \
              "${prefix}/etc/xray/vless/.vless.db" \
              "${prefix}/etc/xray/vless/.trial.db" \
              "${prefix}/etc/xray/trojan/.trojan.db" \
              "${prefix}/etc/xray/trojan/.trial.db" \
              "${prefix}/etc/xray/shadowsocks/.shadowsocks.db" \
              "${prefix}/etc/xray/shadowsocks/.trial.db"; do
        if [ -f "$db" ] && grep -q '^###' "$db" 2>/dev/null; then
            RZ_DB_XRAY_BERISI=1
            break
        fi
    done
    for db in "${prefix}/etc/xray/ssh/.ssh.db" \
              "${prefix}/etc/xray/ssh/.trial.db" \
              "${prefix}/etc/xray/hysteria2/.hysteria.db" \
              "${prefix}/etc/xray/hysteria2/.trial.db"; do
        if [ -f "$db" ] && grep -q '^###' "$db" 2>/dev/null; then
            RZ_DB_NONXRAY_BERISI=1
            break
        fi
    done
}

# rz_keputusan_reinstall <db-xray> <db-nonxray> <client-lama> [semua-terkunci]
# Cetak: fresh | gabung | pertahankan | terkunci | tolak
# - ada client ber-email        -> gabung (wajib dipertahankan)
# - DB Xray berisi, client 0, SEMUA user DB terkunci limitip
#                                -> terkunci (lanjut; lockfile tetap,
#                                   akun tidak dihidupkan lagi)
# - DB Xray berisi, client 0     -> tolak (akun Xray tak bisa selamat)
# - hanya SSH/Hysteria2 berisi   -> pertahankan (jangan ditolak)
# - tidak ada apa-apa            -> fresh
rz_keputusan_reinstall() {
    local db_xray="${1:-0}" db_nonxray="${2:-0}" client="${3:-0}" terkunci="${4:-0}"
    if [ "$client" -gt 0 ] 2>/dev/null; then
        echo "gabung"
    elif [ "$db_xray" = "1" ] && [ "$terkunci" = "1" ]; then
        echo "terkunci"
    elif [ "$db_xray" = "1" ]; then
        echo "tolak"
    elif [ "$db_nonxray" = "1" ]; then
        echo "pertahankan"
    else
        echo "fresh"
    fi
}

# rz_hysteria_preserve_config <config.yaml> <domain>
# Install ulang: config Hysteria2 lama DIPERTAHANKAN — semua
# auth.userpass (password akun pembeli + password default yang sudah
# diganti operator) dan setting lain tidak ditimpa template. Yang
# disegarkan hanya listen/tls (cert hasil split terbaru) dan URL
# masquerade mengikuti domain. User default hanya ditambah bila
# userpass kosong sama sekali. Cetak jumlah user yang dipertahankan.
# Exit 2 bila YAML tidak bisa dibaca — pemanggil WAJIB membiarkan
# file lama utuh (jangan timpa template) supaya password selamat.
rz_hysteria_preserve_config() {
    RZ_HY_CFG="$1" RZ_HY_DOMAIN="$2" python3 - <<'PYEOF'
import os, secrets, sys, tempfile
try:
    import yaml
except ImportError:
    print("hysteria preserve: PyYAML tidak tersedia", file=sys.stderr)
    sys.exit(2)
cfg = os.environ["RZ_HY_CFG"]
domain = os.environ["RZ_HY_DOMAIN"]
try:
    with open(cfg) as f:
        data = yaml.safe_load(f)
except Exception as e:
    print("hysteria preserve: config tidak bisa dibaca: %s" % e, file=sys.stderr)
    sys.exit(2)
if not isinstance(data, dict):
    print("hysteria preserve: config bukan mapping YAML", file=sys.stderr)
    sys.exit(2)
data.setdefault("listen", ":443")
tls = data.get("tls")
if not isinstance(tls, dict):
    tls = {}
    data["tls"] = tls
tls["cert"] = "/etc/hysteria2/fullchain.cer"
tls["key"] = "/etc/hysteria2/key.pem"
auth = data.get("auth")
if not isinstance(auth, dict):
    auth = {}
    data["auth"] = auth
auth["type"] = "userpass"
up = auth.get("userpass")
if not isinstance(up, dict):
    up = {}
    auth["userpass"] = up
if not up:
    # Acak, bukan bawaan publik hysteria123 (audit 26 Des 2026):
    # user awal ini bukan akun jualan, passwordnya tidak perlu
    # diketahui siapa pun; akun pembeli dibuat lewat addhysteria2.
    up["hysteria"] = secrets.token_hex(18)
elif up.get("hysteria") == "hysteria123":
    # Config lama yang belum sempat dirotasi fix: password publik
    # dari repo tidak boleh ikut hidup lagi sesudah reinstall.
    up["hysteria"] = secrets.token_hex(18)
masq = data.get("masquerade")
if not isinstance(masq, dict):
    masq = {}
    data["masquerade"] = masq
masq.setdefault("type", "proxy")
proxy = masq.get("proxy")
if not isinstance(proxy, dict):
    proxy = {}
    masq["proxy"] = proxy
proxy["url"] = "https://%s" % domain
proxy["rewriteHost"] = True
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(cfg) or ".", prefix=".rz-hy-")
try:
    with os.fdopen(fd, "w") as f:
        yaml.safe_dump(data, f, sort_keys=False, default_flow_style=False,
                       allow_unicode=True)
    os.chmod(tmp, 0o600)
    os.replace(tmp, cfg)
except BaseException:
    try:
        os.unlink(tmp)
    except OSError:
        pass
    raise
print(len(up))
PYEOF
}

# rz_openvpn_backup <prefix> <dir-tujuan>
# Salin PKI/server/ta.key OpenVPN lama SEBELUM rm -rf easy-rsa.
# Penanda .rz-openvpn-ada ditulis bila memang ada yang di-backup,
# supaya restore tahu beda "dulu tidak ada" vs "backup gagal".
rz_openvpn_backup() {
    local prefix="$1" tujuan="$2" rel ada=0
    case "$prefix" in *..*) return 1 ;; esac
    mkdir -p "${tujuan}/etc/openvpn" || return 1
    chmod 700 "$tujuan" 2>/dev/null || true
    for rel in easy-rsa server ta.key; do
        if [ -e "${prefix}/etc/openvpn/${rel}" ]; then
            cp -aL "${prefix}/etc/openvpn/${rel}" \
                "${tujuan}/etc/openvpn/${rel}" || return 1
            ada=1
        fi
    done
    if [ "$ada" = "1" ]; then
        : > "${tujuan}/.rz-openvpn-ada" || return 1
    fi
    return 0
}

# rz_openvpn_restore <prefix> <dir-backup>
# PKI baru gagal dibuat -> kembalikan persis keadaan lama (komponen
# yang dulu tidak ada dihapus lagi), supaya config client OpenVPN
# lama tetap berlaku dan service lama bisa jalan lagi.
# Exit 1 bila tidak ada backup (tidak ada yang perlu dipulihkan).
rz_openvpn_restore() {
    local prefix="$1" sumber="$2" rel
    case "$prefix" in *..*) return 1 ;; esac
    [ -f "${sumber}/.rz-openvpn-ada" ] || return 1
    mkdir -p "${prefix}/etc/openvpn" || return 1
    for rel in easy-rsa server ta.key; do
        rm -rf "${prefix}/etc/openvpn/${rel}" || return 1
        if [ -e "${sumber}/etc/openvpn/${rel}" ]; then
            cp -a "${sumber}/etc/openvpn/${rel}" \
                "${prefix}/etc/openvpn/${rel}" || return 1
        fi
    done
    return 0
}

# rz_preflight_sistem — cek systemd/disk/RAM/port/jam SEBELUM apt
# atau perubahan apa pun. Gagal = return 1 + pesan jelas (pemanggil
# berhenti), bukan instalasi mati di tengah sesudah belasan menit.
# Override mock: RZ_PF_SYSTEMD, RZ_PF_DISK_MB, RZ_PF_RAM_MB,
# RZ_PF_EPOCH, RZ_PF_NTP, RZ_PF_SS_FILE (isi output `ss -H -tulnp`).
rz_preflight_sistem() {
    local gagal_pf=0 systemd_ok disk_mb ram_mb epoch ntp
    # --- systemd: installer + semua service bergantung padanya.
    if [ -n "${RZ_PF_SYSTEMD:-}" ]; then
        systemd_ok="$RZ_PF_SYSTEMD"
    elif [ -d /run/systemd/system ] \
        && [ "$(ps -p 1 -o comm= 2>/dev/null | tr -d '[:space:]')" = "systemd" ]; then
        systemd_ok=1
    else
        systemd_ok=0
    fi
    if [ "$systemd_ok" != "1" ]; then
        peringatan "Preflight: systemd tidak berjalan sebagai PID 1 (container tanpa systemd?) — service ROODYZAIN tidak akan bisa dinyalakan."
        gagal_pf=1
    fi
    # --- disk: apt + Xray + bundel + log butuh ruang; disk penuh di
    # tengah apt = dpkg rusak.
    if [ -n "${RZ_PF_DISK_MB:-}" ]; then
        disk_mb="$RZ_PF_DISK_MB"
    else
        disk_mb="$(timeout 15 df -Pk / 2>/dev/null | awk 'NR==2 {print int($4/1024)}')"
    fi
    case "${disk_mb:-}" in ''|*[!0-9]*) disk_mb=0 ;; esac
    if [ "$disk_mb" -lt 2048 ]; then
        peringatan "Preflight: ruang disk bebas hanya ${disk_mb} MB (butuh minimal 2048 MB di /). Bersihkan disk / perbesar VPS dulu."
        gagal_pf=1
    elif [ "$disk_mb" -lt 4096 ]; then
        peringatan "Preflight: ruang disk bebas ${disk_mb} MB — cukup, tapi mepet untuk apt + log."
    fi
    # --- RAM: di bawah 512 MB apt/gen-dh rawan OOM-kill di tengah.
    if [ -n "${RZ_PF_RAM_MB:-}" ]; then
        ram_mb="$RZ_PF_RAM_MB"
    else
        ram_mb="$(awk '/^MemTotal:/ {print int($2/1024)}' /proc/meminfo 2>/dev/null)"
    fi
    case "${ram_mb:-}" in ''|*[!0-9]*) ram_mb=0 ;; esac
    if [ "$ram_mb" -lt 512 ]; then
        peringatan "Preflight: RAM hanya ${ram_mb} MB (butuh minimal 512 MB, disarankan 1 GB)."
        gagal_pf=1
    elif [ "$ram_mb" -lt 900 ]; then
        peringatan "Preflight: RAM ${ram_mb} MB — di bawah 1 GB, instalasi bisa lambat."
    fi
    # --- jam: jam meleset jauh = sertifikat TLS ditolak CA/client.
    epoch="${RZ_PF_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
    case "${epoch:-}" in ''|*[!0-9-]*) epoch=0 ;; esac
    if [ "$epoch" -lt 1735689600 ] || [ "$epoch" -gt 4102444800 ]; then
        peringatan "Preflight: jam sistem tidak masuk akal ($(date 2>/dev/null)). Betulkan jam/NTP VPS dulu — sertifikat TLS akan gagal bila jam meleset."
        gagal_pf=1
    else
        ntp="${RZ_PF_NTP:-}"
        if [ -z "$ntp" ] && command -v timedatectl >/dev/null 2>&1; then
            ntp="$(timeout 10 timedatectl show -p NTPSynchronized --value 2>/dev/null || true)"
        fi
        if [ "$ntp" = "no" ]; then
            peringatan "Preflight: NTP belum sinkron — bila jam VPS meleset, penerbitan sertifikat bisa gagal. Cek: timedatectl status"
        fi
    fi
    # --- inode + partisi /var /root /tmp (audit terminal): disk
    # bebas cukup tapi inode habis / partisi kecil terpisah bikin apt
    # atau backup gagal di tengah. Partisi sama dengan / dilewati.
    local inode_bebas partisi part_mb dev_root dev_part batas_mb
    if [ -n "${RZ_PF_INODE_FREE:-}" ]; then
        inode_bebas="$RZ_PF_INODE_FREE"
    else
        inode_bebas="$(timeout 15 df -Pi / 2>/dev/null | awk 'NR==2 {print $4}')"
    fi
    case "${inode_bebas:-}" in ''|*[!0-9]*) inode_bebas=0 ;; esac
    if [ "$inode_bebas" -lt 10000 ]; then
        peringatan "Preflight: inode bebas di / hanya ${inode_bebas} (butuh minimal 10000) — bersihkan file kecil/log dulu."
        gagal_pf=1
    fi
    dev_root="$(timeout 15 df -P / 2>/dev/null | awk 'NR==2 {print $1}')"
    for partisi in /var /root /tmp; do
        batas_mb=512; [ "$partisi" = "/var" ] && batas_mb=1024
        case "$partisi" in
            /var)  part_mb="${RZ_PF_VAR_MB:-}" ;;
            /root) part_mb="${RZ_PF_ROOT_MB:-}" ;;
            /tmp)  part_mb="${RZ_PF_TMP_MB:-}" ;;
        esac
        if [ -z "$part_mb" ]; then
            dev_part="$(timeout 15 df -P "$partisi" 2>/dev/null | awk 'NR==2 {print $1}')"
            [ -n "$dev_part" ] && [ "$dev_part" = "$dev_root" ] && continue
            part_mb="$(timeout 15 df -Pk "$partisi" 2>/dev/null | awk 'NR==2 {print int($4/1024)}')"
        fi
        case "${part_mb:-}" in ''|*[!0-9]*) part_mb=0 ;; esac
        if [ "$part_mb" -lt "$batas_mb" ]; then
            peringatan "Preflight: ruang bebas ${partisi} hanya ${part_mb} MB (butuh minimal ${batas_mb} MB di partisi itu)."
            gagal_pf=1
        fi
    done
    # --- port SEMUA bind template (audit terminal): dulu hanya port
    # inti publik; proses asing di 1010/10001-10015/222/8443/36712
    # dll baru ketahuan sebagai service gagal bind di akhir.
    # Proses ROODYZAIN sendiri (install ulang) + apache2/lighttpd/
    # caddy (dimatikan installer) + stub resolved diizinkan.
    RZ_PF_SS_TIDAK_ADA=0
    local bentrok rc_port=0
    bentrok="$(rz_cek_port_bentrok)" || rc_port=$?
    if [ "$rc_port" = "2" ]; then
        RZ_PF_SS_TIDAK_ADA=1
        peringatan "Preflight: perintah ss tidak ada — cek port DITUNDA, diulang sesudah apt (iproute2 terpasang)."
    elif [ "$rc_port" = "1" ]; then
        peringatan "Preflight: port template ROODYZAIN sudah dipakai proses lain:"
        printf '  - %s\n' "$bentrok" >&2
        peringatan "Matikan proses itu dulu, lalu ulangi instalasi."
        gagal_pf=1
    fi
    [ "$gagal_pf" = "0" ]
}

# rz_cek_file_repo <repo-dir> — cetak file wajib yang hilang/kosong,
# return 1 bila ada. Lengkap: semua fodder yang dipakai/disalin
# installer + semua project/* (termasuk menu) + menu.sh. Dulu hanya
# 5 file dicek, sisanya gagal diam-diam di tengah/akhir instalasi
# (menu tidak ada, template Hysteria2/OpenVPN hilang, dst).
# Tambah script project baru = tambah juga ke daftar ini.
rz_cek_file_repo() {
    local repo="$1" berkas hilang=0
    local wajib=(
        "menu.sh"
        "fodder/Haproxy/haproxy.cfg"
        "fodder/nginx/nginx.conf"
        "fodder/nginx/xray.conf"
        "fodder/xray/xray.json"
        "fodder/websocket/ws-stunnel"
        "fodder/dropbear/dropbear"
        "fodder/examples/banner"
        "fodder/fail2ban/jail.local"
        "fodder/hysteria2/config.yaml"
        "fodder/hysteria2/hysteria2.service"
        "fodder/openvpn/server.conf"
        "fodder/sysctl/bbr.conf"
        "fodder/sysctl/dnstt.conf"
        "fodder/systemd/badvpn-7100.service"
        "fodder/systemd/badvpn-7200.service"
        "fodder/systemd/badvpn-7300.service"
        "fodder/systemd/badvpn-7400.service"
        "fodder/systemd/badvpn-7500.service"
        "fodder/systemd/badvpn-7600.service"
        "fodder/systemd/udp-custom.service"
        "fodder/systemd/ws-stunnel.service"
        "fodder/systemd/xray.service"
        "fodder/slowdns-1ftunnel/slowdns-1ftunnel.service"
        "fodder/slowdns-1ftunnel/slowdns-hc-loopback.service"
        "fodder/slowdns-1ftunnel/slowdns-surya-loopback.service"
        "project/addhysteria2" "project/addss" "project/addssh"
        "project/addtrojan" "project/addvless" "project/addvmess"
        "project/autokill" "project/backup"
        "project/checkhysteria2" "project/checkss" "project/checkssh"
        "project/checktrojan" "project/checkvless" "project/checkvmess"
        "project/dellhysteria2" "project/dellss" "project/dellssh"
        "project/delltrojan" "project/dellvless" "project/dellvmess"
        "project/deltrojan"
        "project/detailss" "project/detailssh" "project/detailtrojan"
        "project/detailvless" "project/detailvmess"
        "project/domain2" "project/editbannerssh"
        "project/editresponsews" "project/exp" "project/exp-warning"
        "project/features" "project/fix" "project/guard"
        "project/install-slowdns-1ftunnel" "project/limitip"
        "project/limitipssh" "project/limitquotassh" "project/lockssh"
        "project/logclear" "project/manage-hostnames" "project/menu"
        "project/menuhysteria2" "project/menushadowsocks"
        "project/menussh" "project/menutrojan" "project/menuvless"
        "project/menuvmess" "project/onlinessh" "project/quota"
        "project/recoveryssh"
        "project/renewhysteria2" "project/renewss" "project/renewssh"
        "project/renewtrojan" "project/renewvless" "project/renewvmess"
        "project/rz-migrate-ws-proxy" "project/rzlib"
        "project/selfupdate" "project/setnameserver"
        "project/setslowdns" "project/settelegram" "project/sitestat"
        "project/sshquota"
        "project/trialhysteria2" "project/trialss" "project/trialssh"
        "project/trialtrojan" "project/trialvless" "project/trialvmess"
        "project/tuneslowdns" "project/udp-custom-guard"
        "project/udpgw" "project/warp"
    )
    for berkas in "${wajib[@]}"; do
        if [ ! -f "${repo}/${berkas}" ]; then
            echo "${berkas} (tidak ada)"
            hilang=1
        elif [ ! -s "${repo}/${berkas}" ] \
            && [ "$berkas" != "fodder/examples/banner" ]; then
            echo "${berkas} (kosong)"
            hilang=1
        fi
    done
    # Bundel binary base64 berpotongan: minimal part00 dan nomornya
    # urut tanpa lubang (lubang = rakitan rusak, baru ketahuan SHA).
    local awalan jumlah i nama_part
    for awalan in "fodder/xray/xray-dnstt.b64.part" \
                  "fodder/slowdns-1ftunnel/dnstt-server.b64.part" \
                  "fodder/slowdns-1ftunnel/slowdns-roodyzain.b64.part" \
                  "fodder/slowdns-1ftunnel/slowdns.b64.part" \
                  "fodder/slowdns-1ftunnel/slowdns-surya.b64.part"; do
        jumlah=0
        for berkas in "${repo}/${awalan}"*; do
            [ -f "$berkas" ] && jumlah=$((jumlah + 1))
        done
        if [ "$jumlah" -eq 0 ]; then
            echo "${awalan}00 (bundel tidak ada)"
            hilang=1
            continue
        fi
        i=0
        while [ "$i" -lt "$jumlah" ]; do
            nama_part="$(printf '%s%02d' "$awalan" "$i")"
            if [ ! -s "${repo}/${nama_part}" ]; then
                echo "${nama_part} (bundel berlubang/kosong)"
                hilang=1
            fi
            i=$((i + 1))
        done
    done
    [ "$hilang" = "0" ]
}

# rz_cek_sintaks_repo <repo-dir> — bash -n menu.sh + semua project/*.
# Script rusak ketahuan sebelum apt/menimpa /usr/bin, bukan saat
# operator mengetik menu sesudah instalasi "selesai".
rz_cek_sintaks_repo() {
    local repo="$1" berkas rusak=0 baris1
    for berkas in "${repo}/menu.sh" "${repo}"/project/*; do
        [ -f "$berkas" ] || continue
        baris1="$(head -n 1 "$berkas" 2>/dev/null)"
        case "$baris1" in
            '#!'*bash*) ;;
            *) echo "${berkas#"${repo}/"} (shebang bash hilang: ${baris1})"; rusak=1 ;;
        esac
        if grep -qU "$(printf '\r')" "$berkas" 2>/dev/null; then
            echo "${berkas#"${repo}/"} (CRLF — file Windows, bash akan gagal)"
            rusak=1
        fi
        if ! bash -n "$berkas" 2>/dev/null; then
            echo "${berkas#"${repo}/"} (sintaks bash rusak)"
            rusak=1
        fi
    done
    [ "$rusak" = "0" ]
}

# rz_sshd_config_aman <sshd_config> <banner>
# Tambah Port 22 + Banner TANPA merusak sshd_config operator:
# - disisipkan SEBELUM blok Match pertama (append di akhir file yang
#   ber-Match membuat Port jatuh ke dalam Match = sshd menolak
#   config, SSH mati saat restart);
# - tidak dobel bila sudah ada (termasuk di sshd_config.d/*.conf —
#   nilai pertama menang untuk Banner, Port menumpuk);
# - divalidasi sshd -t di file sementara dulu; gagal = file asli
#   utuh tidak disentuh. Backup asli sekali di <file>.roodyzain.bak.
# RZ_SSHD_BERUBAH=1 bila file diubah. Return: 0 ok, 2 file tidak
# ada, 3 validasi gagal (asli dipertahankan).
rz_sshd_config_aman() {
    local berkas="$1" banner="$2" dropin_dir tmp tambah=""
    RZ_SSHD_BERUBAH=0
    [ -f "$berkas" ] || return 2
    dropin_dir="$(dirname "$berkas")/sshd_config.d"
    local ada_port22=0 ada_banner=0 f
    for f in "$berkas" "${dropin_dir}"/*.conf; do
        [ -f "$f" ] || continue
        if grep -qE '^[[:space:]]*Port[[:space:]]+22([[:space:]]|$)' "$f" 2>/dev/null; then
            ada_port22=1
        fi
        if grep -qE '^[[:space:]]*Banner[[:space:]]+[^[:space:]]' "$f" 2>/dev/null; then
            ada_banner=1
        fi
    done
    [ "$ada_port22" = "0" ] && tambah="${tambah}Port 22
"
    [ "$ada_banner" = "0" ] && tambah="${tambah}Banner ${banner}
"
    if [ -z "$tambah" ]; then
        mkdir -p /run/sshd 2>/dev/null || true
        chmod 755 /run/sshd 2>/dev/null || true
        timeout 15 "${RZ_SSHD_BIN:-sshd}" -t -f "$berkas" >/dev/null 2>&1 || return 3
        return 0
    fi
    tmp="$(mktemp /tmp/rz-sshd-config.XXXXXX)" || return 3
    RZ_SSHD_TAMBAH="$tambah" awk '
        BEGIN { tambah = ENVIRON["RZ_SSHD_TAMBAH"]; sudah = 0 }
        /^[[:space:]]*Match[[:space:]]/ && !sudah {
            printf "%s", tambah; sudah = 1
        }
        { print }
        END { if (!sudah) printf "%s", tambah }
    ' "$berkas" > "$tmp" || { rm -f "$tmp"; return 3; }
    mkdir -p /run/sshd 2>/dev/null || true
    chmod 755 /run/sshd 2>/dev/null || true
    if ! timeout 15 "${RZ_SSHD_BIN:-sshd}" -t -f "$tmp" >/dev/null 2>&1; then
        rm -f "$tmp"
        return 3
    fi
    if [ ! -f "${berkas}.roodyzain.bak" ]; then
        cp -a "$berkas" "${berkas}.roodyzain.bak" 2>/dev/null || true
    fi
    # Atomik tmp+mv (audit terminal): cat > memotong file di tempat,
    # putus di tengah = sshd_config terpotong dan SSH mati. Symlink
    # operator tetap diikuti (cat >) supaya targetnya yang berubah.
    if [ -L "$berkas" ]; then
        cat "$tmp" > "$berkas" || { rm -f "$tmp"; return 3; }
        rm -f "$tmp"
    else
        chmod 600 "$tmp" 2>/dev/null || true
        mv -f "$tmp" "$berkas" || { rm -f "$tmp"; return 3; }
    fi
    RZ_SSHD_BERUBAH=1
    return 0
}

# rz_validasi_config_inti <haproxy.cfg> <nginx.conf>
# Validasi kering HAProxy + Nginx sesudah config disalin, SEBELUM
# service dinyalakan. Dulu config rusak baru ketahuan sebagai
# restart gagal di langkah terakhir. Kedua-duanya dicek supaya
# pesan errornya lengkap sekali jalan.
rz_validasi_config_inti() {
    local haproxy_cfg="$1" nginx_conf="$2" rc=0
    mkdir -p /run/haproxy 2>/dev/null || true
    chown haproxy:haproxy /run/haproxy 2>/dev/null || true
    if ! timeout 30 "${RZ_NGINX_BIN:-nginx}" -t -c "$nginx_conf" >/dev/null 2>&1; then
        peringatan "Config Nginx tidak valid: $(timeout 30 "${RZ_NGINX_BIN:-nginx}" -t -c "$nginx_conf" 2>&1 | tail -n 3)"
        rc=1
    fi
    if ! timeout 30 "${RZ_HAPROXY_BIN:-haproxy}" -c -f "$haproxy_cfg" >/dev/null 2>&1; then
        peringatan "Config HAProxy tidak valid: $(timeout 30 "${RZ_HAPROXY_BIN:-haproxy}" -c -f "$haproxy_cfg" 2>&1 | tail -n 3)"
        rc=1
    fi
    return "$rc"
}

# rz_layanan_gagal <service...> — cetak service yang TIDAK active,
# return 1 bila ada. Restart exit 0 tidak cukup (service bisa crash
# sesaat sesudahnya) — status akhir yang menentukan.
rz_layanan_gagal() {
    local svc gagal_svc=0
    for svc in "$@"; do
        if ! timeout 15 "${RZ_SYSTEMCTL_BIN:-systemctl}" is-active --quiet "$svc" 2>/dev/null; then
            echo "$svc"
            gagal_svc=1
        fi
    done
    [ "$gagal_svc" = "0" ]
}

# rz_log_install_baru <logfile> — putar log lama ke <log>.1 dan mulai
# log bersih berpenanda waktu. Tanpa ini log background menumpuk
# (tee -a) dan "INSTALASI SELESAI" dari instalasi LAMA membuat cek
# selesai/gagal membaca hasil basi.
rz_log_install_baru() {
    local log="$1"
    if [ -s "$log" ]; then
        mv -f "$log" "${log}.1" 2>/dev/null || true
    fi
    printf '=== ROODYZAIN install mulai %s (pid %s) ===\n' \
        "$(date '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null)" "$$" > "$log"
}

# rz_mulai_tee_log <logfile> — semua output ke terminal + log, tee
# di-flush per baris (stdbuf -oL) dan ditunggu saat exit supaya
# baris terakhir (SELESAI/GAGAL) tidak hilang di buffer tee.
rz_mulai_tee_log() {
    local log="$1"
    exec > >(stdbuf -oL tee -a "$log") 2>&1
    RZ_TEE_PID=$!
    # Trap EXIT global (rz_trap_exit) yang menutup+menunggu tee ini;
    # jangan timpa trap di sini, penanda [GAGAL] harus tetap tercetak.
}

# rz_proses_hidup <pid> — verifikasi anak background benar-benar
# jalan sesudah diluncurkan (screen/nohup bisa exit 0 walau anaknya
# langsung mati).
rz_proses_hidup() {
    [ -n "${1:-}" ] && kill -0 "$1" 2>/dev/null
}


# --- Audit terminal 23 Des 2026: helper tambahan ---
# Port bind semua template (HAProxy/Nginx/Xray/ws-stunnel/Dropbear/
# SSH/OpenVPN/Hysteria2/SlowDNS/UDP Custom/BadVPN loopback).
RZ_PORT_TCP_SEMUA="80 443 8080 22 109 143 222 444 2082 2086 2095 8443 1194 1010 1013 18080 2222 2223 10001 10002 10003 10004 10005 10006 10007 10008 10009 10010 10011 10012 10013 10014 10015 10085 10086 10087 10088 10089 10090 10091 10092 10101 10102 10103 10104 7100 7200 7300 7400 7500 7600"
RZ_PORT_UDP_SEMUA="53 443 1194 5301 5302 5353 5354 7100 7200 7300 7400 7500 7600 36712"
# Port listen inti yang wajib hidup di verifikasi akhir. 5353
# (vless-dnstt) + 5354 (vless-dnstt-alias, alias standar DNSTT)
# HANYA UDP (transport dnstt/udp, terverifikasi binary bundel
# 26 Des 2026) — dulu 5353 ikut daftar TCP sehingga verifikasi
# akhir SELALU gagal tcp/5353 walau instalasi sehat, dan 5354
# belum masuk daftar mana pun (alias mati tidak ketahuan).
RZ_PORT_TCP_INTI="80 443 8080 22 109 143 222 444 2082 2086 2095 8443 1010 1013 18080 10001 10002 10003 10004 10005 10006 10007 10008 10009 10010 10011 10012 10013 10014 10015 10085 10086 10087 10088 10089 10090 10091 10092 10101 10102 10103 10104"
RZ_PORT_UDP_INTI="5353 5354"

# --- Mode panel (audit silang 26 Des 2026) ---
# 8 file menu terminal yang tidak ada di mode panel (samakan dengan
# daftar di project/selfupdate).
RZ_MENU_FILES="menu menussh menuvless menuvmess menutrojan menushadowsocks menuhysteria2 features"

# rz_mode_panel — 0 bila penanda panel ROODYZAIN ada di server ini
# (unit/env roodyzain-panel, atau unit terdaftar di systemd).
# RZ_MODE_PANEL=1/0 memaksa (pengujian / operator). Samakan logika
# ini dengan _mode_panel di project/selfupdate. Mode panel berarti:
# menu terminal + auto-menu TIDAK dikembalikan saat reinstall, dan
# routing /panel/ dipertahankan/dipasang ulang (lihat langkah 9+15).
rz_penanda_panel_ada() {
    local f
    for f in "${RZ_PANEL_UNIT_FILE:-/etc/systemd/system/roodyzain-panel.service}" \
             /lib/systemd/system/roodyzain-panel.service \
             /usr/lib/systemd/system/roodyzain-panel.service \
             "${RZ_PANEL_ENV_FILE:-/etc/roodyzain-panel.env}" \
             /etc/default/roodyzain-panel \
             /etc/roodyzain-panel/roodyzain-panel.env \
             /opt/roodyzain-panel/roodyzain-panel.env; do
        [ -e "$f" ] && return 0
    done
    if command -v systemctl >/dev/null 2>&1; then
        timeout 10 systemctl cat roodyzain-panel >/dev/null 2>&1 && return 0
    fi
    return 1
}

rz_mode_panel() {
    case "${RZ_MODE_PANEL:-}" in
        1) return 0 ;;
        0) return 1 ;;
    esac
    case "${RZ_PANEL_MODE:-}" in
        1) return 0 ;;
    esac
    rz_penanda_panel_ada
}

# rz_panel_port_efektif — port panel dari env / panel.env
# (pola apply-panel-routing.py), default 3000.
rz_panel_port_efektif() {
    local port="${RZ_PANEL_PORT:-}" f
    if [ -z "$port" ]; then
        for f in "${RZ_PANEL_ENV:-/etc/roodyzain-panel/panel.env}" \
                 /etc/roodyzain-panel/panel.env \
                 /etc/roodyzain-panel.env; do
            [ -f "$f" ] || continue
            port="$(sed -n 's/^[[:space:]]*RZ_PANEL_PORT=//p' "$f" 2>/dev/null | tail -n 1 | tr -d ' \t\r\"\047')"
            [ -n "$port" ] && break
        done
    fi
    case "${port:-}" in
        ''|*[!0-9]*) port=3000 ;;
        *) [ "$port" -ge 1 ] && [ "$port" -le 65535 ] || port=3000 ;;
    esac
    printf '%s' "$port"
}

# rz_file_menu <basename> — 0 bila file menu terminal.
rz_file_menu() {
    case " $RZ_MENU_FILES " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

# rz_cari_apply_panel_routing — cetak path apply-panel-routing.py
# panel bila ada di server (override RZ_PANEL_ROUTING_SCRIPT),
# kosong bila tidak ditemukan. Pencarian dibatasi folder panel yang
# masuk akal, bukan find seluruh filesystem.
rz_cari_apply_panel_routing() {
    local f d
    if [ -n "${RZ_PANEL_ROUTING_SCRIPT:-}" ]; then
        [ -f "$RZ_PANEL_ROUTING_SCRIPT" ] && printf '%s' "$RZ_PANEL_ROUTING_SCRIPT"
        return 0
    fi
    for f in /opt/roodyzain-panel/apply-panel-routing.py \
             /usr/local/lib/roodyzain-panel/apply-panel-routing.py \
             /usr/share/roodyzain-panel/apply-panel-routing.py \
             /root/roodyzain-panel/apply-panel-routing.py \
             /etc/roodyzain-panel/apply-panel-routing.py \
             /usr/local/bin/apply-panel-routing.py; do
        if [ -f "$f" ]; then printf '%s' "$f"; return 0; fi
    done
    for d in /opt/roodyzain-panel /usr/local/lib/roodyzain-panel \
             /usr/share/roodyzain-panel /root/roodyzain-panel \
             /etc/roodyzain-panel; do
        [ -d "$d" ] || continue
        f="$(find "$d" -maxdepth 3 -name apply-panel-routing.py -type f 2>/dev/null | head -n 1)"
        if [ -n "$f" ]; then printf '%s' "$f"; return 0; fi
    done
    return 0
}

# rz_simpan_blok_panel <haproxy-lama> <nginx-xray-lama> <nginx-lama> <dir>
# Simpan blok routing panel dari config lama SEBELUM ditimpa
# template: acl /panel + use_backend panel_backend + backend
# panel_backend (HAProxy) dan location /panel/ (nginx). File hasil
# di <dir>: haproxy-acl.txt, haproxy-use.txt, haproxy-backend.txt,
# nginx-location.txt (hanya yang ditemukan). Return 0 bila ada
# blok tersimpan, 1 bila tidak ada.
rz_simpan_blok_panel() {
    command -v python3 >/dev/null 2>&1 || return 1
    RZ_PANEL_HA_LAMA="$1" RZ_PANEL_NG_XRAY_LAMA="$2" \
    RZ_PANEL_NG_LAMA="$3" RZ_PANEL_BLOK_DIR="$4" python3 - <<'PYEOF'
import os, re, sys
ha, ngx, ng, out = (os.environ["RZ_PANEL_HA_LAMA"],
                    os.environ["RZ_PANEL_NG_XRAY_LAMA"],
                    os.environ["RZ_PANEL_NG_LAMA"],
                    os.environ["RZ_PANEL_BLOK_DIR"])
os.makedirs(out, exist_ok=True)
ada = False
def baca(path):
    try:
        with open(path) as f: return f.read()
    except OSError:
        return ""
def simpan(nama, isi):
    global ada
    if isi.strip():
        with open(os.path.join(out, nama), "w") as f:
            f.write(isi.rstrip("\n") + "\n")
        ada = True
text = baca(ha)
if text:
    acl = [ln for ln in text.splitlines()
           if re.match(r"\s*acl\s+\S+\s+.*(/panel|panel_backend)", ln)]
    use = [ln for ln in text.splitlines()
           if re.match(r"\s*use_backend\s+panel_backend\b", ln)]
    simpan("haproxy-acl.txt", "\n".join(acl))
    simpan("haproxy-use.txt", "\n".join(use))
    m = re.search(r"^backend\s+panel_backend\s*$", text, re.M)
    if m:
        rest = text[m.start():]
        akhir = re.search(
            r"^(backend|frontend|listen|defaults|global|resolvers|peers|"
            r"program|http-errors|mailers|ring|log-forward|fcgi-app|"
            r"crt-store)\b", rest.split("\n", 1)[1] if "\n" in rest else "", re.M)
        blok = rest[:akhir.start() + len(rest.split("\n", 1)[0]) + 1] if akhir else rest
        simpan("haproxy-backend.txt", blok)
for path in (ngx, ng):
    text = baca(path)
    if not text:
        continue
    m = re.search(r"^[ \t]*location\s+(?:=\s+|\^~\s+)?/panel/\s*\{", text, re.M)
    if not m:
        continue
    i = text.index("{", m.start()); depth = 0; j = i
    while j < len(text):
        if text[j] == "{": depth += 1
        elif text[j] == "}":
            depth -= 1
            if depth == 0: break
        j += 1
    if depth == 0:
        simpan("nginx-location.txt", text[m.start():j + 1])
        break
sys.exit(0 if ada else 1)
PYEOF
}

# rz_pasang_blok_panel <dir> <haproxy.cfg> <nginx-xray.conf>
# Pasang kembali blok routing panel hasil rz_simpan_blok_panel ke
# config template baru (idempotent: yang sudah ada dilewati).
# Sukses HANYA bila hasil akhir LENGKAP: acl /panel + use_backend
# panel_backend yang merujuk acl itu + backend panel_backend
# server 127.0.0.1:<port panel efektif> + location /panel/ nginx
# proxy_pass port yang sama. Blok simpanan sebagian / port basi
# = return 1 TANPA menulis config (routing setengah tidak
# diklaim terpasang). Return 2 gagal menulis.
rz_pasang_blok_panel() {
    command -v python3 >/dev/null 2>&1 || return 2
    RZ_PANEL_BLOK_DIR="$1" RZ_PANEL_HA_BARU="$2" \
    RZ_PANEL_NG_BARU="$3" \
    RZ_PANEL_PORT_EFEKTIF="$(rz_panel_port_efektif)" \
        python3 - <<'PYEOF'
import os, re, sys
blok = os.environ["RZ_PANEL_BLOK_DIR"]
ha_path, ng_path = os.environ["RZ_PANEL_HA_BARU"], os.environ["RZ_PANEL_NG_BARU"]
port = os.environ.get("RZ_PANEL_PORT_EFEKTIF") or "3000"
def baca(path):
    try:
        with open(path) as f: return f.read()
    except OSError:
        return ""
def tulis(path, isi):
    tmp = path + ".rz-panel.tmp"
    with open(tmp, "w") as f: f.write(isi)
    os.chmod(tmp, 0o644); os.replace(tmp, path)
acl = baca(os.path.join(blok, "haproxy-acl.txt")).strip("\n")
use = baca(os.path.join(blok, "haproxy-use.txt")).strip("\n")
backend = baca(os.path.join(blok, "haproxy-backend.txt")).strip("\n")
loc = baca(os.path.join(blok, "nginx-location.txt")).strip("\n")
ha, ng = baca(ha_path), baca(ng_path)
if not ha or not ng:
    sys.exit(1)
baru = ha
if acl:
    for ln in acl.splitlines():
        nama = ln.split()[1] if len(ln.split()) > 1 else ""
        if nama and not re.search(r"^\s*acl\s+%s\b" % re.escape(nama), baru, re.M):
            garis = list(re.finditer(r"^\s*acl\s+.*$", baru, re.M))
            if garis:
                pos = garis[-1].end()
                baru = baru[:pos] + "\n" + ln + baru[pos:]
if use and not re.search(r"^\s*use_backend\s+panel_backend\b", baru, re.M):
    dikenal = set(re.findall(r"^\s*acl\s+(\S+)", baru, re.M))
    for ln in use.splitlines():
        rujuk = re.findall(r"\bif\s+(.+)$", ln)
        nama = [t for t in re.split(r"\s+", rujuk[0]) if t and t != "if"] if rujuk else []
        nama = [t.lstrip("!") for t in nama if not t.startswith("{")]
        if "{" in ln:
            nama = []
        if nama and not all(t in dikenal for t in nama):
            continue
        m = re.search(r"^\s*default_backend\b.*$", baru, re.M)
        if m:
            baru = baru[:m.start()] + ln + "\n" + baru[m.start():]
if backend and not re.search(r"^backend\s+panel_backend\s*$", baru, re.M):
    baru = baru.rstrip("\n") + "\n\n" + backend + "\n"
ng_baru = ng
if loc and not re.search(r"location\s+(?:=\s+|\^~\s+)?/panel/\s*\{", ng_baru):
    m = re.search(r"^[ \t]*location\s+/\s*\{", ng_baru, re.M)
    if not m:
        sys.exit(1)
    ng_baru = ng_baru[:m.start()] + loc + "\n\n" + ng_baru[m.start():]
# Verifikasi kelengkapan hasil akhir SEBELUM menulis apa pun.
ha_nyata = "\n".join(ln for ln in baru.splitlines()
                     if not ln.lstrip().startswith("#"))
acl_panel = set(re.findall(
    r"(?m)^\s*acl\s+(\S+)\s+.*(?:path[^\s]*\s+/panel\b|/panel/)",
    ha_nyata))
use_ok = False
for ln in ha_nyata.splitlines():
    m = re.match(r"\s*use_backend\s+panel_backend\b(.*)$", ln)
    if not m:
        continue
    rujuk = re.findall(r"\bif\s+(.+)$", m.group(1))
    nama = [t.lstrip("!") for t in re.split(r"\s+", rujuk[0])
            if t and t != "if" and not t.startswith("{")] if rujuk else []
    if "/panel" in m.group(1) or (nama and all(t in acl_panel for t in nama)):
        use_ok = True
backend_ok = False
m = re.search(r"(?m)^backend\s+panel_backend\s*$", ha_nyata)
if m:
    rest = ha_nyata[m.end():]
    akhir = re.search(
        r"(?m)^(backend|frontend|listen|defaults|global|resolvers|"
        r"peers|program)\b", rest)
    seksi = rest[:akhir.start()] if akhir else rest
    backend_ok = bool(re.search(
        r"(?m)^\s*server\s+\S+\s+127\.0\.0\.1:%s\b" % port, seksi))
loc_ok = False
m = re.search(r"location\s+(?:=\s+|\^~\s+)?/panel/\s*\{", ng_baru)
if m:
    i = ng_baru.index("{", m.start()); depth = 0; j = i
    while j < len(ng_baru):
        if ng_baru[j] == "{": depth += 1
        elif ng_baru[j] == "}":
            depth -= 1
            if depth == 0: break
        j += 1
    if depth == 0:
        isi = ng_baru[i:j + 1]
        loc_ok = bool(re.search(
            r"proxy_pass[ \t]+http://127\.0\.0\.1:%s(?:[ \t;/]|$)"
            % port, isi))
if not (acl_panel and use_ok and backend_ok and loc_ok):
    print("blok routing panel tidak lengkap (acl=%s use_backend=%s "
          "backend port %s=%s location /panel/=%s) — config tidak "
          "ditulis" % (bool(acl_panel), use_ok, port, backend_ok,
                       loc_ok), file=sys.stderr)
    sys.exit(1)
try:
    if baru != ha:
        tulis(ha_path, baru)
    if ng_baru != ng:
        tulis(ng_path, ng_baru)
except OSError:
    sys.exit(2)
sys.exit(0)
PYEOF
}

# rz_routing_panel_dari_blok — pasang blok routing panel
# simpanan (RZ_PANEL_BLOK_DIR/RZ_PANEL_BLOK_ADA) + validasi
# config + restart HAProxy/Nginx saja (bukan panel) + active.
# Return 0 hanya bila routing lengkap terpasang dan jalan.
rz_routing_panel_dari_blok() {
    [ "${RZ_PANEL_BLOK_ADA:-0}" = "1" ] || return 1
    rz_pasang_blok_panel "$RZ_PANEL_BLOK_DIR" \
        /etc/haproxy/haproxy.cfg /etc/nginx/conf.d/xray.conf \
        || return 1
    rz_validasi_config_inti /etc/haproxy/haproxy.cfg \
        /etc/nginx/nginx.conf || return 1
    timeout 120 systemctl restart nginx >/dev/null 2>&1 || return 1
    timeout 120 systemctl restart haproxy >/dev/null 2>&1 || return 1
    timeout 15 systemctl is-active --quiet haproxy 2>/dev/null \
        || return 1
    timeout 15 systemctl is-active --quiet nginx 2>/dev/null \
        || return 1
    ok "Routing panel dipasang dari blok simpanan lengkap (acl/use_backend/backend port panel/location /panel/) + HAProxy/Nginx direstart + active. Bootstrap panel tetap terbuka."
    return 0
}

# rz_hapus_auto_menu <bashrc> — buang blok hook auto-menu ROODYZAIN
# (mode panel: login SSH tidak membuka menu terminal). Idempotent.
rz_hapus_auto_menu() {
    [ -f "$1" ] || return 0
    grep -q "ROODYZAIN auto-menu" "$1" 2>/dev/null || return 0
    command -v python3 >/dev/null 2>&1 || return 1
    RZ_BASHRC="$1" python3 - <<'PYEOF'
import os, sys
path = os.environ["RZ_BASHRC"]
try:
    lines = open(path).read().splitlines(keepends=True)
except OSError:
    sys.exit(1)
out, i = [], 0
while i < len(lines):
    if "ROODYZAIN auto-menu" in lines[i]:
        # Lewati komentar marker + blok if..fi sesudahnya.
        i += 1
        while i < len(lines) and lines[i].strip() != "fi":
            i += 1
        i += 1  # baris fi
        continue
    out.append(lines[i]); i += 1
tmp = path + ".rz-panel.tmp"
with open(tmp, "w") as f: f.writelines(out)
os.chmod(tmp, os.stat(path).st_mode & 0o7777)
os.replace(tmp, path)
PYEOF
}

# rz_user_db_xray <prefix> — cetak "proto user" unik dari DB Xray.
rz_user_db_xray() {
    local prefix="$1" proto db
    for proto in vmess vless trojan shadowsocks; do
        for db in "${prefix}/etc/xray/${proto}/.${proto}.db" \
                  "${prefix}/etc/xray/${proto}/.trial.db"; do
            [ -f "$db" ] || continue
            awk -v p="$proto" '$1 == "###" && $2 != "" { print p, $2 }' "$db" 2>/dev/null
        done
    done | sort -u
}

# rz_semua_xray_terkunci <prefix> — return 0 bila DB Xray berisi dan
# SETIAP user-nya punya lockfile limitip (client memang sengaja
# dihapus dari config oleh limitip). Reinstall tidak boleh ditolak
# dan tidak boleh menghidupkan mereka lagi.
rz_semua_xray_terkunci() {
    local prefix="$1" proto user ada=0
    while read -r proto user; do
        [ -n "$user" ] || continue
        ada=1
        [ -f "${prefix}/etc/xray/limitip-state/locked/${user}" ] || return 1
    done <<EOF
$(rz_user_db_xray "$prefix")
EOF
    [ "$ada" = "1" ]
}

# rz_cocok_db_config <prefix> <config> — cocokkan email DB vs config
# per user+protokol. Cetak baris selisih (DB tanpa client & tidak
# terkunci; client tanpa DB), return 1 bila ada selisih. Laporan
# saja — pemanggil tidak menggagalkan instalasi karenanya.
rz_cocok_db_config() {
    local prefix="$1" config="$2"
    command -v python3 >/dev/null 2>&1 || { echo "python3 belum terpasang" >&2; return 127; }
    RZ_PREFIX_UJI="$prefix" RZ_CFG_UJI="$config" python3 - <<'PYEOF'
import json, os, sys
prefix, cfg_path = os.environ["RZ_PREFIX_UJI"], os.environ["RZ_CFG_UJI"]
db = set()
for proto in ("vmess", "vless", "trojan", "shadowsocks"):
    for nama in (".%s.db" % proto, ".trial.db"):
        try:
            with open("%s/etc/xray/%s/%s" % (prefix, proto, nama)) as f:
                for ln in f:
                    b = ln.split()
                    if len(b) >= 2 and b[0] == "###":
                        db.add((proto, b[1]))
        except OSError:
            pass
try:
    with open(cfg_path) as f:
        text = f.read()
    cfg = json.loads("\n".join(
        ln for ln in text.splitlines()
        if not ln.strip().startswith("//") and not ln.strip().startswith("###")))
except (OSError, ValueError):
    print("config tidak bisa di-parse untuk pencocokan DB")
    sys.exit(1)
di_cfg = set()
for ib in cfg.get("inbounds", []):
    proto = ib.get("protocol")
    if proto not in ("vmess", "vless", "trojan", "shadowsocks"):
        continue
    for c in (ib.get("settings") or {}).get("clients") or []:
        if isinstance(c, dict) and c.get("email"):
            di_cfg.add((proto, c["email"]))
selisih = []
for proto, user in sorted(db - di_cfg):
    lock = "%s/etc/xray/limitip-state/locked/%s" % (prefix, user)
    if os.path.isfile(lock):
        selisih.append("%s user %s: di DB, tidak di config (TERKUNCI limitip — wajar)" % (proto, user))
    else:
        selisih.append("%s user %s: di DB, TIDAK di config (akun tidak bisa connect)" % (proto, user))
for proto, user in sorted(di_cfg - db):
    selisih.append("%s user %s: di config, TIDAK di DB (tidak tercatat masa aktifnya)" % (proto, user))
for s in selisih:
    print(s)
# Terkunci-wajar bukan selisih yang perlu catatan opsional.
nyata = [s for s in selisih if "TERKUNCI" not in s]
sys.exit(1 if nyata else 0)
PYEOF
}

# rz_cek_port_bentrok — cetak "proto/port dipakai proses" untuk port
# template yang dipegang proses asing. Return: 0 bersih, 1 bentrok,
# 2 ss tidak tersedia (pemanggil wajib ulang cek sesudah apt).
# Override mock: RZ_PF_SS_FILE. Proses ROODYZAIN sendiri + web
# server yang dimatikan installer + stub resolved diizinkan;
# panel tidak dikecualikan bila memegang port template.
rz_cek_port_bentrok() {
    local ss_out=""
    if [ -n "${RZ_PF_SS_FILE:-}" ]; then
        [ -f "$RZ_PF_SS_FILE" ] || return 2
        ss_out="$(cat "$RZ_PF_SS_FILE" 2>/dev/null || true)"
    elif command -v ss >/dev/null 2>&1; then
        ss_out="$(timeout 15 ss -H -tulnp 2>/dev/null || true)"
    else
        return 2
    fi
    [ -n "$ss_out" ] || return 2
    local bentrok
    bentrok="$(printf '%s\n' "$ss_out" | RZ_TCP="$RZ_PORT_TCP_SEMUA" \
        RZ_UDP="$RZ_PORT_UDP_SEMUA" awk '
        BEGIN {
            n = split(ENVIRON["RZ_TCP"], a, " ")
            for (i = 1; i <= n; i++) izin["tcp/" a[i]] = 1
            n = split(ENVIRON["RZ_UDP"], a, " ")
            for (i = 1; i <= n; i++) izin["udp/" a[i]] = 1
        }
        {
            proto = $1; lokal = $5
            n = split(lokal, bagian, ":"); port = bagian[n]
            kunci = proto "/" port
            if (!(kunci in izin)) next
            proc = ""
            if (match($0, /users:\(\("[^"]+"/)) {
                proc = substr($0, RSTART + 9, RLENGTH - 10)
            }
            if (proc ~ /^(haproxy|nginx|xray|dropbear|sshd|openvpn|hysteria|sslh|apache2|lighttpd|caddy|udp-custom|badvpn-udpgw)$/) next
            if (proc ~ /^(slowdns|dnstt|surya|systemd-resolve)/) next
            # Panel TIDAK dikecualikan: panel yang memegang port
            # template adalah bentrok nyata yang wajib dilaporkan
            # (port panel normal 3000 tidak ada di daftar template).
            # ws-stunnel jalan sebagai python3 di 10015 saja.
            if (proc == "python3" && kunci == "tcp/10015") next
            if (proc == "python3") {
                print kunci " dipakai python3 (bukan ws-stunnel; cek panel.py/proses python lain, matikan/pindah portnya dulu)"
                next
            }
            print kunci " dipakai " (proc == "" ? "proses tak dikenal" : proc)
        }' | sort -u)"
    if [ -n "$bentrok" ]; then
        printf '%s\n' "$bentrok"
        return 1
    fi
    return 0
}

# rz_validasi_template <repo-dir> — validasi isi template fodder di
# preflight (audit terminal): xray.json parse + marker tiap inbound
# client + tag/port unik + tag wajib; haproxy/nginx cek tekstual dan,
# bila binary-nya ada, validasi kering di salinan sementara (cert
# dummy, path include diarahkan ke template) supaya config rusak
# ketahuan sebelum apt/menimpa apa pun. Cetak masalah, return 1.
rz_validasi_template() {
    local repo="$1" masalah=0 tmpd
    # Fresh Debian minimal bisa belum punya python3 (baru dipasang
    # apt langkah 4): dulu validasi ini gagal 127 dan instalasi
    # fresh ditolak seolah template rusak. Lewati bagian python di
    # sini — fungsi ini dipanggil ulang sesudah apt, saat python3
    # sudah ada, dan di sanalah validasi penuh menentukan.
    if ! command -v python3 >/dev/null 2>&1; then
        echo "python3 belum ada — validasi isi xray.json ditunda sampai sesudah apt." >&2
    elif ! RZ_REPO_UJI="$repo" python3 - <<'PYEOF'
import json, os, sys
repo = os.environ["RZ_REPO_UJI"]
try:
    with open(repo + "/fodder/xray/xray.json") as f:
        text = f.read()
except OSError as e:
    print("fodder/xray/xray.json tidak bisa dibaca: %s" % e); sys.exit(1)
try:
    cfg = json.loads("\n".join(
        ln for ln in text.splitlines()
        if not ln.strip().startswith("//") and not ln.strip().startswith("###")))
except ValueError as e:
    print("fodder/xray/xray.json bukan JSON valid: %s" % e); sys.exit(1)
wajib = set(("vmess-ws vmess-ws-proxy vmess-grpc vmess-httpupgrade vmess-xhttp "
             "vmess-slowdns vmess-ws-slowdns vless-ws vless-ws-proxy vless-grpc "
             "vless-httpupgrade vless-xhttp vless-slowdns vless-ws-slowdns "
             "vless-dnstt vless-dnstt-alias trojan-ws trojan-ws-proxy trojan-grpc "
             "trojan-httpupgrade trojan-xhttp trojan-slowdns trojan-ws-slowdns "
             "ss-ws ss-ws-proxy ss-grpc").split())
tags, ports, client_ib = {}, {}, 0
for ib in cfg.get("inbounds", []):
    tag, port = ib.get("tag"), ib.get("port")
    if tag in tags:
        print("xray.json: tag dobel %s" % tag); sys.exit(1)
    tags[tag] = ib.get("protocol")
    if port is not None:
        kunci = (ib.get("protocol"), port)
        # Port sama antar protokol beda inbound tetap bentrok bind TCP.
        if port in ports and ports[port] != tag:
            print("xray.json: port %s dipakai %s dan %s" % (port, ports[port], tag))
            sys.exit(1)
        ports[port] = tag
    if (ib.get("settings") or {}).get("clients") is not None:
        client_ib += 1
hilang = wajib - set(tags)
if hilang:
    print("xray.json: inbound wajib hilang: %s" % ",".join(sorted(hilang)))
    sys.exit(1)
marker = text.count("// __RZ_CLIENTS__")
if marker != client_ib:
    print("xray.json: marker __RZ_CLIENTS__ ada %d, inbound client %d" % (marker, client_ib))
    sys.exit(1)
if "dnstt.invalid" not in text:
    print("xray.json: placeholder dnstt.invalid hilang"); sys.exit(1)
if "dnstt-alias.invalid" not in text:
    print("xray.json: placeholder dnstt-alias.invalid hilang (alias DNSTT 5354 tidak akan terisi domain)"); sys.exit(1)
PYEOF
    then
        masalah=1
    fi
    # Tekstual haproxy/nginx: bind/listen inti wajib ada.
    local pola berkas
    for pola in "bind \*:80" "bind \*:443" "bind \*:8080"; do
        grep -qE "$pola" "${repo}/fodder/Haproxy/haproxy.cfg" 2>/dev/null \
            || { echo "haproxy.cfg: pola '${pola}' hilang"; masalah=1; }
    done
    for pola in "listen 127.0.0.1:1010" "listen 127.0.0.1:1013" "listen 127.0.0.1:18080"; do
        grep -qF "$pola" "${repo}/fodder/nginx/xray.conf" 2>/dev/null \
            || { echo "nginx/xray.conf: '${pola}' hilang"; masalah=1; }
    done
    # Assert regresi routing 31 Des 2026 (audit terminal): bufsize
    # HAProxy wajib 65536 (1MB/koneksi bikin antrean di server
    # ramai), dan rewrite custom-payload *-httpupgrade -> WS +
    # proxy_method GET di nginx wajib utuh di kedua blok server
    # (1010 + 1013) — hilang satu = custom DeemXray putus sesudah
    # 101 / method PATCH dkk ditolak inbound WS.
    grep -qE '^[[:space:]]*tune\.bufsize[[:space:]]+65536([[:space:]#]|$)' \
        "${repo}/fodder/Haproxy/haproxy.cfg" 2>/dev/null \
        || { echo "haproxy.cfg: tune.bufsize wajib 65536"; masalah=1; }
    local _proto _n
    for _proto in vless vmess trojan; do
        _n="$(grep -cF "rewrite ^/${_proto}-httpupgrade\$ /${_proto} last;" \
            "${repo}/fodder/nginx/xray.conf" 2>/dev/null || true)"
        [ "${_n:-0}" -ge 2 ] 2>/dev/null \
            || { echo "nginx/xray.conf: rewrite /${_proto}-httpupgrade -> /${_proto} wajib ada 2x (blok 1010+1013), ditemukan ${_n:-0}"; masalah=1; }
    done
    _n="$(grep -cF 'proxy_method GET;' "${repo}/fodder/nginx/xray.conf" 2>/dev/null || true)"
    [ "${_n:-0}" -ge 14 ] 2>/dev/null \
        || { echo "nginx/xray.conf: proxy_method GET; wajib >=14 (WS+httpupgrade kedua blok), ditemukan ${_n:-0}"; masalah=1; }
    unset _proto _n
    # Validasi kering bila binary tersedia (sebelum apt mungkin belum;
    # dipanggil ulang sesudah apt). Semua di tmp, sistem tidak disentuh.
    tmpd="$(mktemp -d /tmp/rz-tpl-uji.XXXXXX 2>/dev/null || true)"
    if [ -n "$tmpd" ]; then
        if command -v haproxy >/dev/null 2>&1 && command -v openssl >/dev/null 2>&1; then
            if timeout 30 openssl req -x509 -newkey rsa:2048 -nodes \
                    -keyout "${tmpd}/k.pem" -out "${tmpd}/c.pem" -days 1 \
                    -subj "/CN=uji.invalid" >/dev/null 2>&1; then
                cat "${tmpd}/c.pem" "${tmpd}/k.pem" > "${tmpd}/roodyzain.pem"
                sed -e "s|/etc/haproxy/roodyzain.pem|${tmpd}/roodyzain.pem|g" \
                    -e '/^[[:space:]]*user[[:space:]]/d' \
                    -e '/^[[:space:]]*group[[:space:]]/d' \
                    -e "s|/run/haproxy/admin.sock|${tmpd}/admin.sock|g" \
                    -e "s|/run/haproxy.pid|${tmpd}/haproxy.pid|g" \
                    "${repo}/fodder/Haproxy/haproxy.cfg" > "${tmpd}/haproxy.cfg"
                if ! timeout 30 haproxy -c -f "${tmpd}/haproxy.cfg" >/dev/null 2>&1; then
                    echo "haproxy.cfg: validasi kering haproxy -c gagal:"
                    timeout 30 haproxy -c -f "${tmpd}/haproxy.cfg" 2>&1 | tail -n 3
                    masalah=1
                fi
            fi
        fi
        if command -v nginx >/dev/null 2>&1 && [ -f /etc/nginx/mime.types ]; then
            sed -e "s|include /etc/nginx/conf.d/\*.conf;|include ${repo}/fodder/nginx/xray.conf;|" \
                -e "s|error_log /var/log/nginx/error.log|error_log ${tmpd}/nginx-error.log|" \
                -e "s|pid /var/run/nginx.pid;|pid ${tmpd}/nginx.pid;|" \
                -e '/^user /d' \
                "${repo}/fodder/nginx/nginx.conf" > "${tmpd}/nginx.conf"
            # access_log di xray.conf menunjuk /var/log/nginx (ada sesudah
            # apt); sebelum itu nginx -t bisa gagal bukan karena template.
            if [ -d /var/log/nginx ] \
                && ! timeout 30 nginx -t -c "${tmpd}/nginx.conf" -p "${tmpd}" >/dev/null 2>&1; then
                echo "nginx template: validasi kering nginx -t gagal:"
                timeout 30 nginx -t -c "${tmpd}/nginx.conf" -p "${tmpd}" 2>&1 | tail -n 3
                masalah=1
            fi
        fi
        rm -rf "$tmpd"
    fi
    [ "$masalah" = "0" ]
}

# rz_verifikasi_akhir <service-inti...> — is-enabled + is-active +
# listen port inti. Cetak masalah, return 1 bila ada. Enabled yang
# diterima: enabled/static/indirect/generated/alias (unit SysV
# dropbear tampil generated); disabled/masked/not-found = gagal.
# Override mock: RZ_SYSTEMCTL_BIN, RZ_PF_SS_FILE.
rz_verifikasi_akhir() {
    local svc status masalah=0 ss_out="" port
    for svc in "$@"; do
        status="$(timeout 15 "${RZ_SYSTEMCTL_BIN:-systemctl}" is-enabled "$svc" 2>/dev/null || true)"
        case "$status" in
            enabled|static|indirect|generated|alias) ;;
            *) echo "${svc}: tidak enabled (${status:-tidak dikenal})"; masalah=1 ;;
        esac
        if ! timeout 15 "${RZ_SYSTEMCTL_BIN:-systemctl}" is-active --quiet "$svc" 2>/dev/null; then
            echo "${svc}: tidak active"; masalah=1
        fi
    done
    if [ -n "${RZ_PF_SS_FILE:-}" ]; then
        ss_out="$(cat "$RZ_PF_SS_FILE" 2>/dev/null || true)"
    elif command -v ss >/dev/null 2>&1; then
        # WAJIB -tulnp (audit 26 Des 2026): `ss -tlnp` saja kolom
        # pertamanya "LISTEN" (tanpa proto) dan $5 = alamat peer,
        # jadi parser $1=="tcp"/$5-lokal tidak pernah cocok dan
        # verifikasi akhir selalu gagal semua port. Format -tulnp:
        # "tcp LISTEN 0 0 <lokal> <peer> users:(...)".
        ss_out="$(timeout 15 ss -H -tulnp 2>/dev/null || true)"
    fi
    if [ -z "$ss_out" ]; then
        echo "ss tidak tersedia/kosong — listen port inti tidak bisa diverifikasi"
        masalah=1
    else
        for port in $RZ_PORT_TCP_INTI; do
            if ! printf '%s\n' "$ss_out" | awk -v p="$port" '
                $1 == "tcp" { n = split($5, b, ":"); if (b[n] == p) ada = 1 }
                END { exit(ada ? 0 : 1) }'; then
                echo "tcp/${port}: tidak ada yang listen"; masalah=1
            fi
        done
        # UDP inti (5353 vless-dnstt + 5354 alias) hanya wajib bila binary Xray
        # custom terpasang; jalur fallback Xray resmi inbound-nya
        # dihapus di langkah 8 dan DNSTT memang belum aktif.
        if [ "${RZ_XRAY_CUSTOM_OK:-1}" = "1" ]; then
            for port in $RZ_PORT_UDP_INTI; do
                if ! printf '%s\n' "$ss_out" | awk -v p="$port" '
                    $1 == "udp" { n = split($5, b, ":"); if (b[n] == p) ada = 1 }
                    END { exit(ada ? 0 : 1) }'; then
                    echo "udp/${port}: tidak ada yang listen"; masalah=1
                fi
            done
        fi
    fi
    [ "$masalah" = "0" ]
}

# rz_sshd_efektif — verifikasi sshd -T: port 22 + passwordauth yes
# (akun SSH pembeli login pakai password). Cetak masalah, return 1.
rz_sshd_efektif() {
    local out masalah=0
    mkdir -p /run/sshd 2>/dev/null || true
    out="$(timeout 15 "${RZ_SSHD_BIN:-sshd}" -T \
        -C user=root,host=localhost,addr=127.0.0.1 2>/dev/null || true)"
    if [ -z "$out" ]; then
        echo "sshd -T gagal jalan"
        return 1
    fi
    printf '%s\n' "$out" | grep -qx "port 22" \
        || { echo "sshd efektif tidak listen port 22"; masalah=1; }
    printf '%s\n' "$out" | grep -qx "passwordauthentication yes" \
        || { echo "sshd efektif passwordauthentication bukan yes (akun SSH pembeli tidak bisa login password)"; masalah=1; }
    [ "$masalah" = "0" ]
}

# rz_resolved_stub_efektif <prefix> — cetak nilai DNSStubListener
# efektif (main lalu drop-in urut abjad, yang terakhir menang).
rz_resolved_stub_efektif() {
    local prefix="$1" f nilai="" v
    for f in "${prefix}/etc/systemd/resolved.conf" \
             "${prefix}"/etc/systemd/resolved.conf.d/*.conf; do
        [ -f "$f" ] || continue
        v="$(grep -E '^[[:space:]]*DNSStubListener=' "$f" 2>/dev/null | tail -n 1 \
             | sed 's/.*=//' | tr -d '[:space:]')"
        [ -n "$v" ] && nilai="$v"
    done
    printf '%s' "${nilai:-default}"
}

# rz_inventaris_asing <prefix> <dir-backup> — pindahkan config asing
# yang bisa membentrok ROODYZAIN ke dir backup + cetak daftarnya:
# nginx conf.d selain xray.conf, sites-enabled selain default, unit
# inti asing (nginx/haproxy/dropbear/ssh/cron/fail2ban) dan drop-in
# *.service.d untuk service inti/opsional ROODYZAIN. Return 0 selalu
# (laporan); pemanggil mencatat catatan opsional bila ada yang pindah.
rz_inventaris_asing() {
    local prefix="$1" tujuan="$2" f nama rel
    mkdir -p "$tujuan" || return 0
    chmod 700 "$tujuan" 2>/dev/null || true
    for f in "${prefix}"/etc/nginx/conf.d/*.conf \
             "${prefix}"/etc/nginx/sites-enabled/*; do
        [ -e "$f" ] || continue
        nama="$(basename "$f")"
        case "$f" in
            */conf.d/xray.conf) continue ;;
            */sites-enabled/default) continue ;;
        esac
        # Routing panel (location /panel/) bukan config asing —
        # jangan dipindah saat reinstall mode panel.
        if grep -qs "location.*/panel" "$f" 2>/dev/null; then
            continue
        fi
        rel="${f#"${prefix}/"}"
        mkdir -p "${tujuan}/$(dirname "$rel")" 2>/dev/null || continue
        if mv "$f" "${tujuan}/${rel}" 2>/dev/null; then
            echo "${rel} (nginx asing, dipindah ke backup)"
        fi
    done
    for nama in nginx haproxy dropbear ssh cron fail2ban; do
        f="${prefix}/etc/systemd/system/${nama}.service"
        if [ -f "$f" ]; then
            mkdir -p "${tujuan}/etc/systemd/system" 2>/dev/null || continue
            if mv "$f" "${tujuan}/etc/systemd/system/${nama}.service" 2>/dev/null; then
                echo "etc/systemd/system/${nama}.service (unit asing menimpa paket, dipindah ke backup)"
            fi
        fi
    done
    local svc
    for svc in xray nginx haproxy dropbear ssh ws-stunnel hysteria2 \
               udp-custom slowdns-1ftunnel slowdns-hc-loopback \
               badvpn-7100 badvpn-7200 badvpn-7300 badvpn-7400 \
               badvpn-7500 badvpn-7600 cron fail2ban; do
        for f in "${prefix}/etc/systemd/system/${svc}.service.d"/*.conf; do
            [ -f "$f" ] || continue
            rel="${f#"${prefix}/"}"
            mkdir -p "${tujuan}/$(dirname "$rel")" 2>/dev/null || continue
            if mv "$f" "${tujuan}/${rel}" 2>/dev/null; then
                echo "${rel} (drop-in asing, dipindah ke backup)"
            fi
        done
    done
    return 0
}

# rz_openvpn_pki_valid <prefix> — PKI lama masih valid (file lengkap,
# cert belum kedaluwarsa, ditandatangani CA-nya, key cocok) =
# pertahankan, jangan buat ulang (config client lama tetap berlaku).
rz_openvpn_pki_valid() {
    local prefix="$1" d="${1}/etc/openvpn"
    local ca="${d}/easy-rsa/pki/ca.crt" crt="${d}/easy-rsa/pki/issued/server.crt"
    local key="${d}/easy-rsa/pki/private/server.key" dh="${d}/easy-rsa/pki/dh.pem"
    [ -s "$ca" ] && [ -s "$crt" ] && [ -s "$key" ] && [ -s "$dh" ] \
        && [ -s "${d}/ta.key" ] || return 1
    command -v openssl >/dev/null 2>&1 || return 1
    timeout 15 openssl x509 -in "$crt" -noout -checkend 86400 >/dev/null 2>&1 || return 1
    timeout 15 openssl verify -CAfile "$ca" "$crt" >/dev/null 2>&1 || return 1
    local pub_crt pub_key
    pub_crt="$(timeout 15 openssl x509 -in "$crt" -pubkey -noout 2>/dev/null)"
    pub_key="$(timeout 15 openssl pkey -in "$key" -pubout 2>/dev/null)"
    [ -n "$pub_crt" ] && [ "$pub_crt" = "$pub_key" ]
}

# rz_nama_1ft <awalan> <domain> — do.contoh.com -> x1ft-do.contoh.com
rz_nama_1ft() {
    local awalan="$1" domain="$2"
    printf '%s-%s.%s' "$awalan" "${domain%%.*}" "${domain#*.}"
}

# --- Nameserver custom lama (audit panel 27 Des 2026) ---
# Nameserver efektif tinggal di unit slowdns-1ftunnel (flag
# -hc-domain/-xray-domain, pasangan -dnstt-domain/-dnstt-forward,
# positional domain sebelum 127.0.0.1:2222), bukan hanya file
# /etc/xray/*-domain. Installer SlowDNS menurunkan x1ft/ns1ft dari
# domain utama, jadi custom lama (Edit Nameserver panel /
# setnameserver) hilang diam-diam saat reinstall bila setup tidak
# menangkapnya SEBELUM unit ditimpa lalu memasangnya kembali.
# Helper di bawah menerima path unit sebagai argumen (mock /tmp).

# rz_svc_flag_file <unit> <flag> — nilai flag ExecStart (bentuk
# "-flag nilai" maupun "-flag=nilai"), kosong bila tidak ada.
rz_svc_flag_file() {
    [ -f "$1" ] || return 0
    awk -v flag="$2" '/^ExecStart=/ {
        line=$0
        while (line ~ /\\$/) {
            sub(/\\$/, "", line)
            if ((getline nxt) <= 0) break
            line=line " " nxt
        }
        $0=line
        for (i=1;i<=NF;i++) {
            if ($i==flag) { print $(i+1); exit }
            if (index($i, flag "=")==1) {
                print substr($i, length(flag)+2); exit
            }
        }
    }' "$1" 2>/dev/null
}

# rz_svc_pair_domain_file <unit> <port> — domain pasangan
# -dnstt-domain yang forward-nya berakhir :<port> (5353 DNSTT
# DeemXray, 5302 Surya), kosong bila tidak ada. Pasangan dipilih
# dari port forward-nya, bukan kemunculan pertama.
rz_svc_pair_domain_file() {
    [ -f "$1" ] || return 0
    awk -v port="$2" '/^ExecStart=/ {
        line=$0
        while (line ~ /\\$/) {
            sub(/\\$/, "", line)
            if ((getline nxt) <= 0) break
            line=line " " nxt
        }
        $0=line
        dom=""; fwd=""; found=""
        for (i=1;i<=NF;i++) {
            tok=$i
            if (tok=="-dnstt-domain") {
                if (fwd ~ (":" port "$")) found=$(i+1)
                dom=$(i+1); fwd=""; i++
            }
            else if (index(tok, "-dnstt-domain=")==1) {
                if (fwd ~ (":" port "$")) found=substr(tok, 15)
                dom=substr(tok, 15); fwd=""
            }
            else if (tok=="-dnstt-forward") {
                if (dom!="" && $(i+1) ~ (":" port "$")) found=dom
                fwd=$(i+1); dom=""; i++
            }
            else if (index(tok, "-dnstt-forward=")==1) {
                if (dom!="" && substr(tok, 16) ~ (":" port "$")) found=dom
                fwd=substr(tok, 16); dom=""
            }
            else { dom=""; fwd="" }
        }
        print found }' "$1" 2>/dev/null
}

# rz_svc_ns1ft_file <unit> — domain positional sebelum
# 127.0.0.1:2222 yang TERAKHIR (installer lama menempel custom
# ns1ft sebagai pasangan positional ekstra sesudah turunan
# template; yang terakhir itu custom operatornya).
rz_svc_ns1ft_file() {
    [ -f "$1" ] || return 0
    # Positional <ns1ft> 127.0.0.1:2222 dikenali tanpa syarat
    # pasangan DNSTT di depannya; nilai flag domain/upstream yang
    # kebetulan sebelum 2222 bukan ns1ft. Terakhir yang menang.
    awk '/^ExecStart=/ {
        line=$0
        while (line ~ /\\$/) {
            sub(/\\$/, "", line)
            if ((getline nxt) <= 0) break
            line=line " " nxt
        }
        $0=line
        for (i=2;i<=NF;i++) {
            if ($i=="127.0.0.1:2222") {
                sebelum=(i>=3 ? $(i-2) : "")
                if (sebelum=="-hc-domain" || sebelum=="-xray-domain" \
                    || sebelum=="-dnstt-domain" \
                    || sebelum=="-dnstt-forward" \
                    || sebelum=="-hc-upstream" \
                    || sebelum=="-hc-forward") continue
                d=$(i-1)
            }
        }
    } END { print d }' "$1" 2>/dev/null
}

# rz_nameserver_efektif <lama> <turunan-baru> <turunan-lama> —
# custom lama dipertahankan; turunan domain baru hanya dipakai
# bila belum ada nama lama, nama lama tidak valid, atau nama lama
# memang turunan domain lama yang ditinggalkan (ganti domain).
rz_nameserver_efektif() {
    local lama="$1" turunan_baru="$2" turunan_lama="$3"
    if [ -n "$lama" ] && rz_domain_valid "$lama" \
        && [ "$lama" != "$turunan_lama" ]; then
        printf '%s' "$lama"
    else
        printf '%s' "$turunan_baru"
    fi
}

# rz_pasang_nameserver_efektif <unit> <x1ft> <ns1ft> — pasang
# x1ft/ns1ft efektif ke unit front SlowDNS sesudah installer
# SlowDNS jalan (installer menurunkan keduanya dari domain).
# Positional 127.0.0.1:2222 dinormalkan jadi SATU pasangan
# <ns1ft> (pasangan turunan basi/duplikat dibuang, positional
# upstream lain dipertahankan); flag lain (HC/DNSTT/Surya/mtu/
# bind) tidak disentuh. Cetak "berubah" bila unit ditulis,
# "sama" bila sudah persis; return nonzero = unit TIDAK ditulis.
rz_pasang_nameserver_efektif() {
    command -v python3 >/dev/null 2>&1 || return 1
    RZ_NS_UNIT="$1" RZ_NS_X1FT="$2" RZ_NS_NS1FT="$3" python3 - <<'PYEOF'
import os, re, shlex, sys, tempfile
unit = os.environ["RZ_NS_UNIT"]
x1ft = os.environ["RZ_NS_X1FT"]; ns1ft = os.environ["RZ_NS_NS1FT"]
DOM = re.compile(r"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?"
                 r"(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$")
if not (DOM.match(x1ft) and DOM.match(ns1ft)) or x1ft == ns1ft:
    sys.exit(2)
try:
    text = open(unit, encoding="utf-8", errors="replace").read()
except OSError:
    sys.exit(2)
m = re.search(r"^ExecStart=((?:[^\n]*\\\r?\n)*[^\n]*)", text, re.M)
if not m:
    sys.exit(2)
try:
    toks = shlex.split(m.group(1).replace("\\\r\n", " ")
                       .replace("\\\n", " "))
except ValueError:
    sys.exit(2)
if not toks:
    sys.exit(2)
flags, pos, i, ada_x1ft = [], [], 1, False
while i < len(toks):
    tok = toks[i]
    if tok.startswith("-") and tok != "-":
        name, eq, _val = tok.partition("=")
        if eq:
            if name == "-xray-domain":
                tok = name + "=" + x1ft; ada_x1ft = True
            flags.append(tok); i += 1
        else:
            if i + 1 >= len(toks):
                sys.exit(2)
            val = x1ft if name == "-xray-domain" else toks[i + 1]
            if name == "-xray-domain":
                ada_x1ft = True
            flags.extend([name, val]); i += 2
    else:
        if i + 1 >= len(toks):
            sys.exit(2)
        pos.append((tok, toks[i + 1])); i += 2
if not ada_x1ft:
    sys.exit(3)
baru_pos, ada_ssh = [], False
for dom, upstream in pos:
    if upstream == "127.0.0.1:2222":
        if ada_ssh:
            continue  # turunan basi/duplikat pasangan SSH
        baru_pos.append((ns1ft, upstream)); ada_ssh = True
    else:
        baru_pos.append((dom, upstream))
if not ada_ssh:
    baru_pos.append((ns1ft, "127.0.0.1:2222"))
baru = [toks[0]] + flags + [t for pair in baru_pos for t in pair]
line = "ExecStart=" + shlex.join(baru)
new = text[:m.start()] + line + text[m.end():]
if new == text:
    print("sama"); sys.exit(0)
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(unit) or ".",
                           prefix=".rz-ns-")
try:
    with os.fdopen(fd, "w") as f:
        f.write(new)
    os.chmod(tmp, 0o644); os.replace(tmp, unit)
except BaseException:
    try:
        os.unlink(tmp)
    except OSError:
        pass
    raise
print("berubah")
PYEOF
}

# rz_cek_ns_akhir <domain> <dnstt> <slowdns> [x1ft] [ns1ft] [surya] [max] [dnstt-alias]
# — cek record NS nameserver EFEKTIF (custom lama ikut dicek,
# bukan turunan domain saja). Cetak nama yang NS-nya belum
# menunjuk domain utama; return 1 bila ada. Override mock:
# RZ_NS_FILE ("nama target" per baris). Tanpa dig/host: semua
# dilaporkan belum terverifikasi.
rz_cek_ns_akhir() {
    local domain="$1" dnstt="$2" slowdns="$3" nama target masalah=0
    local x1ft="${4:-$(rz_nama_1ft x1ft "$domain")}"
    local ns1ft="${5:-$(rz_nama_1ft ns1ft "$domain")}"
    local daftar="${slowdns} ${dnstt} ${x1ft} ${ns1ft}"
    [ -n "${6:-}" ] && daftar="${daftar} $6"
    [ -n "${7:-}" ] && daftar="${daftar} $7"
    [ -n "${8:-}" ] && daftar="${daftar} $8"
    for nama in $daftar; do
        target=""
        if [ -n "${RZ_NS_FILE:-}" ]; then
            target="$(awk -v n="$nama" '$1 == n { print $2 }' "$RZ_NS_FILE" 2>/dev/null | head -n 1)"
        elif command -v dig >/dev/null 2>&1; then
            target="$(timeout 10 dig +short +time=3 +tries=1 NS "$nama" 2>/dev/null | head -n 1 | sed 's/\.$//')"
        elif command -v host >/dev/null 2>&1; then
            target="$(timeout 10 host -t NS "$nama" 2>/dev/null \
                | awk '/name server/ { print $NF }' | head -n 1 | sed 's/\.$//')"
        fi
        if [ "$target" != "$domain" ]; then
            echo "${nama} (NS: ${target:-tidak ada/belum terverifikasi}, wajib ${domain})"
            masalah=1
        fi
    done
    [ "$masalah" = "0" ]
}

# rz_cek_aaaa <domain> — cetak record AAAA bila ada (HAProxy bind
# IPv4; AAAA ke tempat lain bikin sebagian client gagal connect).
# Override mock: RZ_AAAA_FILE.
rz_cek_aaaa() {
    local domain="$1"
    if [ -n "${RZ_AAAA_FILE:-}" ]; then
        cat "$RZ_AAAA_FILE" 2>/dev/null
        return 0
    fi
    if command -v dig >/dev/null 2>&1; then
        timeout 10 dig +short +time=3 +tries=1 AAAA "$domain" 2>/dev/null
    elif command -v getent >/dev/null 2>&1; then
        timeout 10 getent ahostsv6 "$domain" 2>/dev/null \
            | awk '{ print $1 }' | sort -u
    fi
    return 0
}

# rz_binary_sehat <path> <jenis> — binary ada tapi korup tidak boleh
# dilewati: tes version (xray/acme/hysteria) / SHA tercatat
# (udp-custom, tanpa subcommand version yang aman dijalankan).
rz_binary_sehat() {
    local path="$1" jenis="$2"
    [ -x "$path" ] || return 1
    case "$jenis" in
        xray)     timeout 15 "$path" version >/dev/null 2>&1 ;;
        acme)     timeout 15 "$path" --version >/dev/null 2>&1 ;;
        hysteria) timeout 15 "$path" version >/dev/null 2>&1 ;;
        udp-custom)
            [ -n "${UDP_CUSTOM_SHA256:-}" ] || return 0
            [ "$(sha256sum "$path" 2>/dev/null | awk '{print $1}')" = "$UDP_CUSTOM_SHA256" ] ;;
        *)        [ -s "$path" ] ;;
    esac
}

# rz_salin_atomik <sumber> <tujuan> [mode] — salin via tmp di dir
# tujuan lalu mv (tidak ada file setengah tertulis bila putus di
# tengah). Tujuan berupa DIREKTORI ditolak: mv tmp ke direktori
# memindahkan tmp KE DALAMNYA dan return 0 — sukses palsu, file
# tujuan tidak pernah terpasang (audit terminal).
rz_salin_atomik() {
    local sumber="$1" tujuan="$2" mode="${3:-755}" tmp
    [ -f "$sumber" ] || return 1
    [ ! -d "$tujuan" ] || return 1
    tmp="$(mktemp "$(dirname "$tujuan")/.rz-salin.XXXXXX" 2>/dev/null)" || return 1
    if cp "$sumber" "$tmp" && chmod "$mode" "$tmp" && mv -f "$tmp" "$tujuan"; then
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# rz_gabung_pem_atomik <crt> <key> <pem> — gabung cert+key atomik.
rz_gabung_pem_atomik() {
    local crt="$1" key="$2" pem="$3" tmp
    [ ! -d "$pem" ] || return 1
    tmp="$(mktemp "$(dirname "$pem")/.rz-pem.XXXXXX" 2>/dev/null)" || return 1
    if cat "$crt" "$key" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$pem"; then
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# rz_cek_pem_domain <pem> <domain> [domain2] — pem wajib belum
# kedaluwarsa >=1 hari, cocok checkhost domain (+ domain2/SAN
# bila ada), dan kunci di pem berpasangan dengan sertifikatnya.
rz_cek_pem_domain() {
    local pem="$1" domain="$2" domain2="${3:-}" pub_crt pub_key
    [ -s "$pem" ] || return 1
    command -v openssl >/dev/null 2>&1 || return 1
    timeout 15 openssl x509 -in "$pem" -noout -checkend 86400 \
        >/dev/null 2>&1 || return 1
    timeout 15 openssl x509 -in "$pem" -noout -checkhost "$domain" \
        2>/dev/null | grep -q "does match certificate" || return 1
    if [ -n "$domain2" ]; then
        timeout 15 openssl x509 -in "$pem" -noout \
            -checkhost "$domain2" 2>/dev/null \
            | grep -q "does match certificate" || return 1
    fi
    pub_crt="$(timeout 15 openssl x509 -in "$pem" -pubkey -noout 2>/dev/null || true)"
    pub_key="$(timeout 15 openssl pkey -in "$pem" -pubout 2>/dev/null || true)"
    [ -n "$pub_crt" ] && [ "$pub_crt" = "$pub_key" ]
}

# rz_pulihkan_backup_cert <dir-backup> — kembalikan pem/crt/key
# HAProxy + cer/key Hysteria2 dari backup rz_cert (nama
# haproxy-*/hysteria2-*). Return 0 bila pem lama pulih.
rz_pulihkan_backup_cert() {
    local dir="$1" nama
    [ -n "$dir" ] && [ -f "${dir}/haproxy-roodyzain.pem" ] || return 1
    for nama in roodyzain.pem roodyzain.crt roodyzain.key; do
        if [ -f "${dir}/haproxy-${nama}" ]; then
            cp -aL "${dir}/haproxy-${nama}" "/etc/haproxy/${nama}" \
                || return 1
        fi
    done
    for nama in fullchain.cer key.pem; do
        if [ -f "${dir}/hysteria2-${nama}" ] && [ -d /etc/hysteria2 ]; then
            cp -aL "${dir}/hysteria2-${nama}" "/etc/hysteria2/${nama}" \
                || return 1
        fi
    done
    chmod 600 /etc/haproxy/roodyzain.pem /etc/haproxy/roodyzain.key \
        2>/dev/null || true
    return 0
}

# rz_segarkan_cert_hysteria <pem> <dir> — pisah pem terbaru ke
# fullchain.cer/key.pem Hysteria2 secara atomik. Return 1 bila gagal.
rz_segarkan_cert_hysteria() {
    local pem="$1" dir="$2" tmpc tmpk
    [ -s "$pem" ] || return 1
    [ ! -d "${dir}/fullchain.cer" ] && [ ! -d "${dir}/key.pem" ] || return 1
    mkdir -p "$dir" || return 1
    tmpc="$(mktemp "${dir}/.rz-cer.XXXXXX" 2>/dev/null)" || return 1
    tmpk="$(mktemp "${dir}/.rz-key.XXXXXX" 2>/dev/null)" || { rm -f "$tmpc"; return 1; }
    awk -v c="$tmpc" -v k="$tmpk" \
        '/-----BEGIN CERTIFICATE-----/{f=c} /-----BEGIN .*PRIVATE KEY-----/{f=k} f{print > f}' \
        "$pem"
    if [ -s "$tmpc" ] && [ -s "$tmpk" ]; then
        chmod 644 "$tmpc"; chmod 600 "$tmpk"
        mv -f "$tmpc" "${dir}/fullchain.cer" && mv -f "$tmpk" "${dir}/key.pem"
        return $?
    fi
    rm -f "$tmpc" "$tmpk"
    return 1
}


# rz_ipv4_valid <alamat> — IPv4 dotted-quad ketat. Hasil curl
# ipinfo/ifconfig bisa berupa HTML captive-portal (HTTP 200) yang
# dulu ditulis apa adanya ke server-ip / dibandingkan ke domain.
rz_ipv4_valid() {
    local ip="${1:-}" o1 o2 o3 o4 sisa
    case "$ip" in *[!0-9.]*|'') return 1 ;; esac
    IFS=. read -r o1 o2 o3 o4 sisa <<<"$ip"
    [ -z "${sisa:-}" ] || return 1
    local o
    for o in "$o1" "$o2" "$o3" "$o4"; do
        case "$o" in ''|*[!0-9]*) return 1 ;; esac
        [ "${#o}" -le 3 ] && [ "$o" -le 255 ] || return 1
    done
    return 0
}

# rz_udp_listen <port> — 0 ada listener UDP, 1 tidak ada, 2 tidak
# bisa diverifikasi (ss tidak ada/kosong). Service is-active saja
# tidak membuktikan port UDP-nya bind (audit terminal).
# Override mock: RZ_PF_SS_FILE.
rz_udp_listen() {
    local port="$1" ss_out=""
    if [ -n "${RZ_PF_SS_FILE:-}" ]; then
        [ -f "$RZ_PF_SS_FILE" ] || return 2
        ss_out="$(cat "$RZ_PF_SS_FILE" 2>/dev/null || true)"
    elif command -v ss >/dev/null 2>&1; then
        # -tulnp, bukan -ulnp: tanpa -t kolom proto hilang ("UNCONN"
        # jadi $1, $5 alamat peer) dan cek ini selalu gagal —
        # SlowDNS/Hysteria2/UDP Custom selalu tercatat belum aktif
        # walau listen (audit 26 Des 2026, sama seperti verifikasi
        # akhir di rz_verifikasi_akhir).
        ss_out="$(timeout 15 ss -H -tulnp 2>/dev/null || true)"
    else
        return 2
    fi
    [ -n "$ss_out" ] || return 2
    printf '%s\n' "$ss_out" | awk -v p="$port" '
        $1 == "udp" { n = split($5, b, ":"); if (b[n] == p) ada = 1 }
        END { exit(ada ? 0 : 1) }'
}

# rz_tcp_listen <port> — sama rz_udp_listen untuk TCP.
rz_tcp_listen() {
    local port="$1" ss_out=""
    if [ -n "${RZ_PF_SS_FILE:-}" ]; then
        [ -f "$RZ_PF_SS_FILE" ] || return 2
        ss_out="$(cat "$RZ_PF_SS_FILE" 2>/dev/null || true)"
    elif command -v ss >/dev/null 2>&1; then
        ss_out="$(timeout 15 ss -H -tulnp 2>/dev/null || true)"
    else
        return 2
    fi
    [ -n "$ss_out" ] || return 2
    printf '%s\n' "$ss_out" | awk -v p="$port" '
        $1 == "tcp" { n = split($5, b, ":"); if (b[n] == p) ada = 1 }
        END { exit(ada ? 0 : 1) }'
}

# rz_listen_port <port> — listener TCP atau UDP apa pun.
rz_listen_port() {
    rz_tcp_listen "$1" || rz_udp_listen "$1"
}

# rz_cocok_db_nonxray <prefix> — akun SSH di DB wajib ada di
# /etc/passwd, akun Hysteria2 di DB wajib ada di userpass
# config.yaml. Dulu hanya Xray yang dicocokkan: DB hasil restore
# tanpa passwd/config tampil INSTALASI SELESAI padahal akun SSH/
# Hysteria2 pembeli tidak bisa login. Cetak selisih, return 1.
rz_cocok_db_nonxray() {
    local prefix="$1" db user masalah=0 _tag _sisa
    for db in "${prefix}/etc/xray/ssh/.ssh.db" \
              "${prefix}/etc/xray/ssh/.trial.db"; do
        [ -f "$db" ] || continue
        while read -r _tag user _sisa; do
            [ "$_tag" = "###" ] && [ -n "${user:-}" ] || continue
            if ! awk -F: -v u="$user" '$1 == u { ada = 1 } END { exit(ada ? 0 : 1) }' \
                    "${prefix}/etc/passwd" 2>/dev/null; then
                echo "ssh user ${user}: di DB, TIDAK di /etc/passwd (tidak bisa login)"
                masalah=1
            fi
        done < "$db"
    done
    for db in "${prefix}/etc/xray/hysteria2/.hysteria.db" \
              "${prefix}/etc/xray/hysteria2/.trial.db"; do
        [ -f "$db" ] || continue
        while read -r _tag user _sisa; do
            [ "$_tag" = "###" ] && [ -n "${user:-}" ] || continue
            case "$user" in *[!A-Za-z0-9_.-]*) continue ;; esac
            if ! grep -qE "^[[:space:]]+${user//./\\.}[[:space:]]*:" \
                    "${prefix}/etc/hysteria2/config.yaml" 2>/dev/null; then
                echo "hysteria2 user ${user}: di DB, TIDAK di config.yaml userpass (tidak bisa login)"
                masalah=1
            fi
        done < "$db"
    done
    [ "$masalah" = "0" ]
}

# rz_hapus_inbound <config> <tag> — hapus satu inbound dari config
# Xray secara tekstual (marker/komentar inbound lain dipertahankan),
# tulis atomik mode 600, validasi JSON hasil. Return 0 terhapus,
# 1 tag tidak ada, 2 gagal (config tidak disentuh). Dipakai jalur
# fallback Xray resmi: transport "dnstt" hanya dikenal binary
# custom, jadi inbound vless-dnstt WAJIB dicabut sebelum config
# dites/dijalankan Xray resmi — dulu fallback ini mati di
# `xray run -test` langkah 8 walau catatannya bilang lanjut resmi.
rz_hapus_inbound() {
    command -v python3 >/dev/null 2>&1 || return 2
    RZ_CFG_HAPUS="$1" RZ_TAG_HAPUS="$2" python3 - <<'PYEOF'
import json, os, re, sys, tempfile
cfg, tag = os.environ["RZ_CFG_HAPUS"], os.environ["RZ_TAG_HAPUS"]
try:
    text = open(cfg).read()
except OSError:
    sys.exit(2)
m = re.search(r'"tag"\s*:\s*"' + re.escape(tag) + r'"', text)
if not m:
    sys.exit(1)
# Awal objek: '{' terakhir sebelum tag yang membuka inbound ini.
awal = text.rfind("{", 0, m.start())
if awal < 0:
    sys.exit(2)
# Akhir objek: brace matching, abaikan brace di dalam string.
dalam_str = False
escape = False
kedalaman = 0
akhir = -1
for i in range(awal, len(text)):
    ch = text[i]
    if dalam_str:
        if escape:
            escape = False
        elif ch == "\\":
            escape = True
        elif ch == '"':
            dalam_str = False
        continue
    if ch == '"':
        dalam_str = True
    elif ch == "{":
        kedalaman += 1
    elif ch == "}":
        kedalaman -= 1
        if kedalaman == 0:
            akhir = i + 1
            break
if akhir < 0:
    sys.exit(2)
# Buang koma pemisah: koma sesudah objek, atau koma sebelum objek
# bila ini elemen terakhir array.
sisa = text[akhir:]
koma_sesudah = re.match(r"\s*,", sisa)
if koma_sesudah:
    baru = text[:awal] + sisa[koma_sesudah.end():]
else:
    sebelum = text[:awal].rstrip()
    if sebelum.endswith(","):
        sebelum = sebelum[:-1]
    baru = sebelum + "\n" + sisa
stripped = "\n".join(
    ln for ln in baru.splitlines()
    if not ln.strip().startswith("//") and not ln.strip().startswith("###"))
try:
    hasil = json.loads(stripped)
except ValueError:
    sys.exit(2)
if any(ib.get("tag") == tag for ib in hasil.get("inbounds", [])):
    sys.exit(2)
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(cfg) or ".", prefix=".rz-cfg-")
try:
    with os.fdopen(fd, "w") as f:
        f.write(baru)
    os.chmod(tmp, 0o600)
    os.replace(tmp, cfg)
except BaseException:
    try:
        os.unlink(tmp)
    except OSError:
        pass
    raise
sys.exit(0)
PYEOF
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
        if ! IFS= read -rs masukan && [ -z "$masukan" ]; then
            echo ""
            gagal "Input dibatalkan (stdin tertutup). Jalankan setup.sh di terminal interaktif."
        fi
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
    # Default DNSTT TIDAK ditentukan di sini: nameserver custom
    # lama di unit slowdns-1ftunnel belum ditangkap. Default
    # rz_nameserver_efektif dihitung sesudah penangkapan unit
    # lama di langkah 2b (custom lama dipertahankan).
    # Domain dari env tetap divalidasi (audit 23 Des 2026): panel/
    # pemanggil lain bisa mengoper nilai rusak yang lalu masuk ke
    # sed config, sertifikat, dan file domain tanpa pernah dicek.
    DOMAIN="$(rz_normalisasi_domain "$DOMAIN")"
    DOMAIN_DNSTT="$(rz_normalisasi_domain "$DOMAIN_DNSTT")"
    rz_domain_valid "$DOMAIN" \
        || gagal "RZ_DOMAIN tidak valid: '${DOMAIN}'. Jalankan setup.sh biasa lalu isi domain yang benar."
    if [ -n "$DOMAIN_DNSTT" ]; then
        rz_domain_valid "$DOMAIN_DNSTT" \
            || gagal "RZ_DOMAIN_DNSTT tidak valid: '${DOMAIN_DNSTT}' (contoh: dnstt.${DOMAIN})."
        [ "$DOMAIN_DNSTT" != "$DOMAIN" ] \
            || gagal "Domain DNSTT tidak boleh sama dengan domain utama (${DOMAIN}) — pakai subdomain, contoh dnstt.${DOMAIN}."
    fi
    rz_mulai_tee_log "$LOG_INSTALL"
    info "Mode background: log dicatat ke $LOG_INSTALL"
fi

# Berhenti bila ada perintah penting yang gagal.
set -e
set -o pipefail

# ------------------------------------------------------------------
# 1. Harus root, harus Ubuntu 20.04 / 22.04
# ------------------------------------------------------------------
# Mode panel dideteksi sekali di awal (penanda unit/env
# roodyzain-panel): reinstall di server panel tidak mengembalikan
# menu terminal/auto-menu dan routing /panel/ dipertahankan.
# Fresh terminal biasa tanpa penanda: perilaku lama persis.
RZ_MODE_PANEL_AKTIF=0
if rz_mode_panel; then
    RZ_MODE_PANEL_AKTIF=1
fi
# Kontrak panel<->setup (audit integrasi 27 Des 2026), eksplisit
# di kode (bukan hanya komentar): panel memanggil setup dengan
# RZ_MODE_PANEL=1 + RZ_PANEL_ROUTING_AKHIR=panel. Artinya setup
# ini HANYA boleh memasang routing panel --keep-bootstrap dan
# TIDAK boleh merestart roodyzain-panel / menutup bootstrap di
# tengah Start Installation — routing akhir + restart panel
# tanggung jawab panel sesudah setup selesai, DB dipulihkan,
# akun disinkron, NS dicek, marker final ditulis. Nilai
# RZ_PANEL_ROUTING_AKHIR selain "panel" diabaikan ke "panel"
# (tidak ada mode routing akhir lain dari setup). Tanpa
# RZ_MODE_PANEL=1 perilaku terminal seperti sebelumnya:
# deteksi penanda unit/env panel tetap menentukan mode panel,
# dan routing panel (bila ada) tetap --keep-bootstrap saja.
RZ_PANEL_PANGGILAN=0
if [ "${RZ_MODE_PANEL:-}" = "1" ] \
    && [ "${RZ_PANEL_ROUTING_AKHIR:-}" = "panel" ]; then
    RZ_PANEL_PANGGILAN=1
fi
if [ "${RZ_MODE_PANEL:-}" = "1" ]; then
    RZ_MODE_PANEL_AKTIF=1
    if [ "${RZ_PANEL_ROUTING_AKHIR:-panel}" != "panel" ]; then
        peringatan "RZ_PANEL_ROUTING_AKHIR=${RZ_PANEL_ROUTING_AKHIR} tidak dikenal — routing akhir tetap tanggung jawab panel (setup hanya --keep-bootstrap, panel tidak direstart dari sini)."
    fi
    RZ_PANEL_ROUTING_AKHIR="panel"
    export RZ_MODE_PANEL=1 RZ_PANEL_ROUTING_AKHIR
fi

judul "ROODYZAIN v${ROODYZAIN_VERSI} — Installer Panel VPN"
if [ "$RZ_MODE_PANEL_AKTIF" = "1" ]; then
    info "Mode panel terdeteksi (penanda roodyzain-panel): menu terminal + auto-menu tidak dipasang, routing /panel/ dipertahankan/dipasang ulang."
fi

if [ "$(id -u)" -ne 0 ]; then
    gagal "Jalankan sebagai root. Coba: sudo -i lalu bash setup.sh"
fi

# Setup MANUAL di server panel (penanda panel ada, tapi bukan
# panggilan panel RZ_MODE_PANEL=1+RZ_PANEL_ROUTING_AKHIR=panel):
# wajib memegang flock pemeliharaan panel non-blocking selama
# instalasi, supaya JOB/Start Installation panel tidak menimpa
# pekerjaan ini di tengah jalan (dan sebaliknya). Gagal memegang
# = berhenti jelas sebelum apa pun diubah. Panggilan panel
# dikecualikan: panel sendiri sudah memegang lock itu, setup
# anak mengambilnya lagi = deadlock/gagal palsu. Anak background
# dari setup manual ini menunggu induk melepas lock (penanda
# RZ_PANEL_MAINT_LOCK_HELD, pola RZ_LOCK_HELD install-lock).
if [ "${RZ_PANEL_PANGGILAN:-0}" != "1" ] && rz_penanda_panel_ada; then
    RZ_PANEL_MAINT_LOCK_FILE="${RZ_PANEL_MAINT_LOCK:-/var/lock/roodyzain-panel-maint.lock}"
    command -v flock >/dev/null 2>&1 \
        || gagal "Server panel terdeteksi tapi perintah flock tidak ada — lock pemeliharaan panel tidak bisa dipegang, setup manual dihentikan sebelum apa pun diubah. Pasang util-linux, lalu ulangi."
    mkdir -p "$(dirname "$RZ_PANEL_MAINT_LOCK_FILE")" 2>/dev/null || true
    exec 8>>"$RZ_PANEL_MAINT_LOCK_FILE" \
        || gagal "Lock pemeliharaan panel ${RZ_PANEL_MAINT_LOCK_FILE} tidak bisa dibuka — setup manual dihentikan sebelum apa pun diubah."
    if [ "${RZ_PANEL_MAINT_LOCK_HELD:-}" = "1" ]; then
        flock -w 30 8 \
            || gagal "Pekerjaan pemeliharaan panel sedang berjalan (lock ${RZ_PANEL_MAINT_LOCK_FILE}) — setup manual dihentikan, tunggu panel selesai lalu ulangi."
    elif ! flock -n 8; then
        gagal "Pekerjaan pemeliharaan panel sedang berjalan (lock ${RZ_PANEL_MAINT_LOCK_FILE} dipegang panel) — setup manual dihentikan sebelum apa pun diubah. Tunggu JOB/Start Installation panel selesai, lalu ulangi."
    fi
    info "Lock pemeliharaan panel dipegang selama setup manual ini (${RZ_PANEL_MAINT_LOCK_FILE})."
    unset RZ_PANEL_MAINT_LOCK_FILE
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

# Preflight sistem (audit 23 Des 2026): systemd/disk/RAM/port/jam
# dicek sebelum password, unduhan, dan apt — VPS yang tidak layak
# ditolak jelas di detik pertama, bukan mati di tengah instalasi.
judul "Preflight sistem"
if rz_preflight_sistem; then
    ok "Preflight lolos (systemd, disk, RAM, port inti, jam)."
else
    gagal "Preflight gagal — betulkan peringatan di atas, lalu ulangi instalasi. Belum ada yang diubah di sistem."
fi

# Password instalasi dicek di awal, sebelum ada yang diubah di sistem.
# Di mode background password sudah dicek di foreground sebelum detach.
if [ "$RZ_BG_RUN" = "0" ]; then
    cek_password_install
fi

# Self-bootstrap: bila file wajib APA PUN hilang (audit terminal:
# dulu hanya fodder/xray/xray.json yang memicu — repo setengah
# terunduh lolos sampai gagal di tengah), unduh repo lengkap dari
# GitHub supaya instalasi tetap jalan tanpa halangan.
# URL repo: https://github.com/roodyzain7/roodyzain-vpn
# Berlaku foreground maupun background.
if ! YANG_HILANG="$(rz_cek_file_repo "$REPO_DIR")"; then
    peringatan "File repo tidak lengkap di ${REPO_DIR}:"
    printf '%s\n' "$YANG_HILANG" | sed 's/^/  - /' >&2
    if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
        gagal "Repo tidak lengkap dan curl/tar belum terpasang untuk mengunduh repo lengkap. Jalankan: apt update && apt install -y curl tar — atau lengkapi isi repo (fodder/ + project/), lalu ulangi. Belum ada yang diubah di sistem."
    fi
    info "Mengunduh repo lengkap dari GitHub..."
    _BOOTSTRAP_DIR="$(mktemp -d /tmp/roodyzain-bootstrap.XXXXXX 2>/dev/null)"
    if [ -n "${_BOOTSTRAP_DIR}" ] \
        && curl -fsSL --retry 2 --retry-delay 2 --max-time 120 --max-filesize 209715200 -o "${_BOOTSTRAP_DIR}/repo.tar.gz" "https://github.com/roodyzain7/roodyzain-vpn/archive/refs/heads/main.tar.gz" \
        && timeout 120 tar xzf "${_BOOTSTRAP_DIR}/repo.tar.gz" -C "${_BOOTSTRAP_DIR}" \
        && rz_cek_file_repo "${_BOOTSTRAP_DIR}/roodyzain-vpn-main" >/dev/null; then
        REPO_DIR="${_BOOTSTRAP_DIR}/roodyzain-vpn-main"
        ok "Repo lengkap terunduh ke ${REPO_DIR}."
    else
        [ -n "${_BOOTSTRAP_DIR}" ] && rm -rf "${_BOOTSTRAP_DIR}"
        gagal "Repo tidak lengkap dan unduhan repo lengkap gagal. Lengkapi dulu isi repo (fodder/ + project/) sebelum instalasi. Belum ada yang diubah di sistem."
    fi
    unset _BOOTSTRAP_DIR YANG_HILANG
fi

# ------------------------------------------------------------------
# 2. Pastikan file repo yang dibutuhkan ada (sebelum mengubah apa pun)
# ------------------------------------------------------------------
# Lengkap (audit 23 Des 2026): semua fodder yang dipakai/disalin +
# semua project/* termasuk menu + bundel binary berpotongan tanpa
# lubang + sintaks bash/shebang/CRLF semua script + isi template
# fodder (xray.json marker/tag/port, haproxy/nginx kering).
if ! YANG_HILANG="$(rz_cek_file_repo "$REPO_DIR")"; then
    echo -e "${MERAH}File repo berikut hilang/kosong di ${REPO_DIR}:${RESET}" >&2
    printf '%s\n' "$YANG_HILANG" | sed 's/^/  - /' >&2
    gagal "Lengkapi dulu isi repo (fodder/ + project/) sebelum instalasi. Belum ada yang diubah di sistem."
fi
unset YANG_HILANG

if ! SCRIPT_RUSAK="$(rz_cek_sintaks_repo "$REPO_DIR")"; then
    echo -e "${MERAH}Script repo berikut rusak:${RESET}" >&2
    printf '%s\n' "$SCRIPT_RUSAK" | sed 's/^/  - /' >&2
    gagal "Perbaiki script yang rusak / unduh ulang repo sebelum instalasi."
fi
unset SCRIPT_RUSAK

if ! TEMPLATE_RUSAK="$(rz_validasi_template "$REPO_DIR")"; then
    echo -e "${MERAH}Template fodder tidak valid:${RESET}" >&2
    printf '%s\n' "$TEMPLATE_RUSAK" | sed 's/^/  - /' >&2
    gagal "Perbaiki template fodder yang rusak / unduh ulang repo sebelum instalasi. Belum ada yang diubah di sistem."
fi
unset TEMPLATE_RUSAK

ok "Semua file repo yang dibutuhkan tersedia dan sintaksnya valid."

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
rz_deteksi_db_lama ""
# python3 belum ada (fresh minimal / config lama tanpa python3):
# client lama tidak bisa dihitung/digabung/dicocokkan. Bila ada
# tanda akun (DB Xray berisi / config memuat email) BERHENTI jelas
# sebelum apt menimpa apa pun — dulu kegagalan 127 terbaca sebagai
# "config tidak bisa dibaca" dan, bila DB kosong tapi config berisi
# client, akun bisa hilang diam-diam. Tanpa tanda akun: lanjut,
# validasi penuh diulang sesudah apt memasang python3.
if [ -f /etc/xray/config.json ] && ! command -v python3 >/dev/null 2>&1; then
    if [ "$RZ_DB_XRAY_BERISI" = "1" ] \
        || grep -q '"email"' /etc/xray/config.json 2>/dev/null; then
        gagal "Akun Xray lama terdeteksi tapi python3 belum terpasang — client lama tidak bisa dipertahankan otomatis. Jalankan: apt update && apt install -y python3 — lalu ulangi setup.sh. Belum ada yang ditimpa."
    fi
    peringatan "python3 belum ada dan tidak ada tanda akun Xray lama — pencocokan DB/config ditunda sampai sesudah apt."
fi
if [ -f /etc/xray/config.json ] && command -v python3 >/dev/null 2>&1; then
    if JUMLAH_CLIENT_LAMA="$(rz_hitung_client_lama /etc/xray/config.json)"; then
        :
    else
        JUMLAH_CLIENT_LAMA=0
        if [ "$RZ_DB_XRAY_BERISI" = "1" ]; then
            gagal "Akun Xray lama terdeteksi di database, tapi /etc/xray/config.json tidak bisa dibaca — client lama tidak bisa dipertahankan otomatis. Instalasi dihentikan sebelum apa pun ditimpa. Backup dulu (menu backup), perbaiki config, atau restore dari backup, lalu ulangi."
        fi
        peringatan "Config Xray lama tidak bisa dibaca (tidak ada akun Xray di database) — akan di-backup lalu ditimpa template baru."
    fi
fi
RZ_SEMUA_TERKUNCI=0
if [ "$RZ_DB_XRAY_BERISI" = "1" ] && [ "${JUMLAH_CLIENT_LAMA:-0}" = "0" ] \
    && rz_semua_xray_terkunci ""; then
    RZ_SEMUA_TERKUNCI=1
fi
KEPUTUSAN_REINSTALL="$(rz_keputusan_reinstall "$RZ_DB_XRAY_BERISI" \
    "$RZ_DB_NONXRAY_BERISI" "${JUMLAH_CLIENT_LAMA:-0}" "$RZ_SEMUA_TERKUNCI")"
unset RZ_SEMUA_TERKUNCI
# Cocokkan email DB vs config per user (audit terminal): selisih
# dilaporkan sejak awal, bukan ketahuan dari pembeli yang gagal
# connect. Terkunci limitip = wajar, bukan selisih.
if [ -f /etc/xray/config.json ] && command -v python3 >/dev/null 2>&1; then
    if ! SELISIH_DB="$(rz_cocok_db_config "" /etc/xray/config.json)"; then
        peringatan "Selisih database akun vs config lama:"
        printf '%s\n' "$SELISIH_DB" | sed 's/^/  - /' >&2
        catat_gagal_opsional "Selisih DB akun vs config" "Periksa daftar selisih di log instalasi; buat ulang akun yang di DB tapi tidak di config, atau hapus client tanpa DB."
    elif [ -n "$SELISIH_DB" ]; then
        info "Pencocokan DB vs config: $SELISIH_DB"
    fi
    unset SELISIH_DB
fi
case "$KEPUTUSAN_REINSTALL" in
    tolak)
        gagal "Database akun Xray berisi tapi tidak ada client ber-email di config lama — akun Xray tidak bisa dipertahankan otomatis. Instalasi dihentikan sebelum apa pun ditimpa. Backup dulu (menu backup) / restore dari backup, lalu ulangi."
        ;;
    terkunci)
        # Semua akun Xray terkunci limitip (audit terminal): client
        # memang dihapus dari config oleh limitip, dulu reinstall
        # ditolak seolah akun hilang. Lanjut; lockfile dipertahankan
        # dan akun TIDAK dihidupkan lagi (buka: limitip unlock).
        AKUN_LAMA=0
        peringatan "INSTALL ULANG: semua akun Xray lama sedang TERKUNCI limitip — instalasi LANJUT, kunci dipertahankan, akun tidak dihidupkan lagi."
        peringatan "Config lama akan di-backup bertimestamp di /root sebelum ditimpa. Buka kunci sesudah instalasi: limitip unlock <user>"
        ;;
    pertahankan)
        # SSH/Hysteria2-saja (audit 23 Des 2026): dulu ikut ditolak
        # karena tidak ada client Xray, padahal akun SSH hidup di
        # /etc/passwd + DB dan Hysteria2 di config.yaml — keduanya
        # dipertahankan installer, tidak butuh penggabungan client.
        peringatan "INSTALL ULANG terdeteksi: akun SSH/Hysteria2 lama ada, akun Xray tidak ada — instalasi LANJUT, akun SSH + password Hysteria2 dipertahankan."
        peringatan "Config lama akan di-backup bertimestamp di /root sebelum ditimpa."
        ;;
    gabung)
        AKUN_LAMA=1
        peringatan "INSTALL ULANG DI VPS BERISI AKUN terdeteksi (${JUMLAH_CLIENT_LAMA} client Xray di config lama)."
        peringatan "Config lama akan di-backup bertimestamp di /root sebelum ditimpa, client lama digabung ke config baru, database akun + akun SSH + password Hysteria2 dipertahankan."
        peringatan "Pengaturan khusus config lama (WARP, domain kedua) tidak ikut — pasang ulang lewat Features [18]/[19] sesudah instalasi. PKI OpenVPN dipertahankan bila masih valid."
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
        ;;
esac
unset KEPUTUSAN_REINSTALL

# Akun SSH/Hysteria2 di DB vs passwd/config.yaml (audit terminal).
if ! SELISIH_NONXRAY="$(rz_cocok_db_nonxray "")"; then
    peringatan "Selisih database akun SSH/Hysteria2:"
    printf '%s\n' "$SELISIH_NONXRAY" | sed 's/^/  - /' >&2
    catat_gagal_opsional "Selisih DB SSH/Hysteria2" "Buat ulang akun yang di DB tapi tidak di /etc/passwd / config.yaml Hysteria2, atau hapus baris DB-nya."
fi
unset SELISIH_NONXRAY
# Domain kedua / WARP lama tidak ikut template baru (audit
# terminal): dulu hanya diperingatkan pada jalur gabung akun Xray,
# reinstall tanpa akun Xray tampil SELESAI penuh padahal domain2/
# WARP mati. Catat selalu bila tandanya ada.
# Domain kedua TIDAK dicatat di sini: setup menerbitkan ulang
# cert dengan SAN domain2 di bawah, catatan dari cert lama jadi
# basi di ringkasan akhir. Dicek ulang di akhir dari cert hasil
# instalasi (lihat sebelum ringkasan selesai).
if [ -f /etc/xray/config.json ] && grep -qi 'warp' /etc/xray/config.json 2>/dev/null; then
    catat_gagal_opsional "WARP belum aktif lagi" "Pasang ulang WARP lewat Features [18] sesudah instalasi bila masih dipakai."
fi

# State domain lama ditangkap SEBELUM ditimpa (audit terminal):
# file domain baru hanya ditulis sesudah sertifikat sukses, dan
# slowdns-domain custom lama dipertahankan saat reinstall.
# Nameserver custom (HC/x1ft/ns1ft/DNSTT/Surya) sumber kebenaran
# runtime-nya unit slowdns-1ftunnel (Edit Nameserver panel /
# setnameserver mengubah unit; file state bisa basi) — unit
# didahulukan, file state jadi cadangan. Ditangkap sekarang,
# sebelum template/installer SlowDNS menimpa unit itu.
RZ_DOMAIN_LAMA="$(head -n 1 /etc/xray/domain 2>/dev/null || true)"
RZ_SLOWDNS_LAMA="$(head -n 1 /etc/xray/slowdns-domain 2>/dev/null || true)"
RZ_DNSTT_LAMA="$(head -n 1 /etc/xray/dnstt-domain 2>/dev/null || true)"
RZ_X1FT_LAMA="$(head -n 1 /etc/xray/slowdns-x1ft-domain 2>/dev/null || true)"
RZ_NS1FT_LAMA="$(head -n 1 /etc/xray/slowdns-ns1ft-domain 2>/dev/null || true)"
RZ_SURYA_LAMA="$(head -n 1 /etc/xray/slowdns-surya-domain 2>/dev/null || true)"
RZ_MAX_LAMA="$(head -n 1 /etc/xray/slowdns-max-domain 2>/dev/null || true)"
RZ_SLOWDNS_UNIT_LAMA="${RZ_SLOWDNS_1FT_SERVICE:-/etc/systemd/system/slowdns-1ftunnel.service}"
_RZ_NS_UNIT="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -hc-domain || true)"
[ -n "$_RZ_NS_UNIT" ] && RZ_SLOWDNS_LAMA="$_RZ_NS_UNIT"
_RZ_NS_UNIT="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -xray-domain || true)"
[ -n "$_RZ_NS_UNIT" ] && RZ_X1FT_LAMA="$_RZ_NS_UNIT"
_RZ_NS_UNIT="$(rz_svc_ns1ft_file "$RZ_SLOWDNS_UNIT_LAMA" || true)"
case "$_RZ_NS_UNIT" in -*|"") ;; *) RZ_NS1FT_LAMA="$_RZ_NS_UNIT" ;; esac
_RZ_NS_UNIT="$(rz_svc_pair_domain_file "$RZ_SLOWDNS_UNIT_LAMA" 5353 || true)"
[ -n "$_RZ_NS_UNIT" ] && RZ_DNSTT_LAMA="$_RZ_NS_UNIT"
_RZ_NS_UNIT="$(rz_svc_pair_domain_file "$RZ_SLOWDNS_UNIT_LAMA" 5302 || true)"
[ -n "$_RZ_NS_UNIT" ] && RZ_SURYA_LAMA="$_RZ_NS_UNIT"
_RZ_NS_UNIT="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -max-domain || true)"
[ -n "$_RZ_NS_UNIT" ] && RZ_MAX_LAMA="$_RZ_NS_UNIT"
unset _RZ_NS_UNIT
RZ_DOMAIN_LAMA="$(rz_normalisasi_domain "$RZ_DOMAIN_LAMA")"
RZ_SLOWDNS_LAMA="$(rz_normalisasi_domain "$RZ_SLOWDNS_LAMA")"
RZ_DNSTT_LAMA="$(rz_normalisasi_domain "$RZ_DNSTT_LAMA")"
RZ_X1FT_LAMA="$(rz_normalisasi_domain "$RZ_X1FT_LAMA")"
RZ_NS1FT_LAMA="$(rz_normalisasi_domain "$RZ_NS1FT_LAMA")"
RZ_SURYA_LAMA="$(rz_normalisasi_domain "$RZ_SURYA_LAMA")"
RZ_MAX_LAMA="$(rz_normalisasi_domain "$RZ_MAX_LAMA")"
# Surya lama tidak valid = tidak diklaim/dicek (pair-nya sendiri
# di-preserve installer SlowDNS; setup tidak menulis Surya).
rz_domain_valid "$RZ_SURYA_LAMA" || RZ_SURYA_LAMA=""
rz_domain_valid "$RZ_MAX_LAMA" || RZ_MAX_LAMA=""

# ------------------------------------------------------------------
# 3. Minta domain + validasi, lalu domain DNSTT
# ------------------------------------------------------------------
# Di mode background bagian ini dilewati — domain sudah dibawa dari
# env (RZ_DOMAIN / RZ_DOMAIN_DNSTT) yang dikumpulkan di foreground.
if [ "$RZ_BG_RUN" = "0" ]; then
IP_VPS="$(curl -fsS --max-time 10 https://ipinfo.io/ip 2>/dev/null || true)"
rz_ipv4_valid "$IP_VPS" || IP_VPS=""
if [ -z "$IP_VPS" ]; then
    IP_VPS="$(curl -fsS --max-time 10 https://ifconfig.me 2>/dev/null || true)"
    rz_ipv4_valid "$IP_VPS" || IP_VPS=""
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
    DOMAIN="$(rz_normalisasi_domain "$DOMAIN")"
    if ! rz_domain_valid "$DOMAIN"; then
        peringatan "Format domain tidak valid: '${DOMAIN}'. Coba lagi."
        DOMAIN=""
        continue
    fi
    # getent dibungkus timeout 10 detik — DNS lambat/mati tidak boleh
    # menggantung instalasi (ditemukan saat audit install ulang 12 Des).
    IP_DOMAIN="$(timeout 10 getent hosts "$DOMAIN" 2>/dev/null | awk '{print $1}' | head -n 1)"
    if rz_ipv4_valid "$IP_DOMAIN" && [ -n "$IP_VPS" ] && [ "$IP_DOMAIN" != "$IP_VPS" ]; then
        peringatan "Domain ${DOMAIN} mengarah ke ${IP_DOMAIN}, bukan ke IP VPS ini (${IP_VPS})."
        peringatan "Sertifikat TLS kemungkinan besar akan GAGAL diterbitkan."
        if ! read -rp "Tetap lanjut dengan domain ini? [y/N] " JAWAB; then
            gagal "Input dibatalkan (stdin tertutup). Jalankan setup.sh di terminal interaktif."
        fi
        case "$JAWAB" in
            y|Y|ya|YA) ;;
            *) DOMAIN=""; continue ;;
        esac
    elif [ -z "$IP_DOMAIN" ]; then
        peringatan "Domain ${DOMAIN} belum bisa di-resolve dari VPS ini."
        if ! read -rp "Tetap lanjut? [y/N] " JAWAB; then
            gagal "Input dibatalkan (stdin tertutup). Jalankan setup.sh di terminal interaktif."
        fi
        case "$JAWAB" in
            y|Y|ya|YA) ;;
            *) DOMAIN=""; continue ;;
        esac
    fi
done
info "Domain utama: ${DOMAIN}"

# Domain DNSTT DeemXray (butuh record NS menunjuk ke VPS ini).
# Default: dnstt.<domain>. Domain SlowDNS HC terpisah: slow.<domain>.
# Divalidasi sama ketatnya dengan domain utama (audit 23 Des 2026):
# dulu nilai apa pun diterima lalu masuk ke sed config Xray + file
# dnstt-domain, dan EOF di prompt ini membunuh script diam-diam
# lewat set -e.
DOMAIN_DNSTT=""
# Default DNSTT: custom lama dipertahankan (bukan dnstt.<domain>
# lama> bawaan yang ditinggalkan), selain itu dnstt.<domain>.
RZ_DNSTT_DEFAULT="$(rz_nameserver_efektif "$RZ_DNSTT_LAMA" \
    "dnstt.${DOMAIN}" "dnstt.${RZ_DOMAIN_LAMA}")"
while [ -z "$DOMAIN_DNSTT" ]; do
    if ! read -rp "Domain DNSTT DeemXray (kosongkan = ${RZ_DNSTT_DEFAULT}): " DOMAIN_DNSTT; then
        gagal "Input dibatalkan (stdin tertutup). Jalankan setup.sh di terminal interaktif."
    fi
    DOMAIN_DNSTT="$(rz_normalisasi_domain "${DOMAIN_DNSTT:-$RZ_DNSTT_DEFAULT}")"
    if ! rz_domain_valid "$DOMAIN_DNSTT"; then
        peringatan "Format domain DNSTT tidak valid: '${DOMAIN_DNSTT}'. Coba lagi (contoh: dnstt.${DOMAIN})."
        DOMAIN_DNSTT=""
        continue
    fi
    if [ "$DOMAIN_DNSTT" = "$DOMAIN" ] || [ "$DOMAIN_DNSTT" = "slow.${DOMAIN}" ]; then
        peringatan "Domain DNSTT tidak boleh sama dengan domain utama / SlowDNS HC (slow.${DOMAIN}) — pakai subdomain lain, contoh dnstt.${DOMAIN}."
        DOMAIN_DNSTT=""
        continue
    fi
done
info "Domain DNSTT: ${DOMAIN_DNSTT}"
info "Pastikan record NS ${DOMAIN_DNSTT} dan slow.${DOMAIN} sudah menunjuk ke VPS ini."
fi

# Domain DNSTT background/panel yang kosong: default efektif
# SESUDAH nameserver unit lama ditangkap di langkah 2b — custom
# lama dipertahankan, turunan dnstt.<domain> hanya untuk fresh /
# turunan domain lama yang ditinggalkan.
if [ -z "${DOMAIN_DNSTT:-}" ]; then
    DOMAIN_DNSTT="$(rz_nameserver_efektif "${RZ_DNSTT_LAMA:-}" \
        "dnstt.${DOMAIN}" "dnstt.${RZ_DOMAIN_LAMA:-}")"
    rz_domain_valid "$DOMAIN_DNSTT" \
        || gagal "Domain DNSTT efektif tidak valid: '${DOMAIN_DNSTT}' — betulkan nameserver lama / domain utama, lalu ulangi. Belum ada yang diubah di sistem."
    [ "$DOMAIN_DNSTT" != "$DOMAIN" ] \
        || gagal "Domain DNSTT tidak boleh sama dengan domain utama (${DOMAIN}) — pakai subdomain, contoh dnstt.${DOMAIN}."
    info "Domain DNSTT efektif: ${DOMAIN_DNSTT}"
fi

# Domain SlowDNS efektif: custom lama dipertahankan (bukan
# slow.<domain-lama> bawaan), selain itu slow.<domain>.
SLOWDNS_DOMAIN="slow.${DOMAIN}"
if [ -n "$RZ_SLOWDNS_LAMA" ] && rz_domain_valid "$RZ_SLOWDNS_LAMA" \
    && [ "$RZ_SLOWDNS_LAMA" != "slow.${DOMAIN}" ] \
    && [ "$RZ_SLOWDNS_LAMA" != "slow.${RZ_DOMAIN_LAMA}" ]; then
    SLOWDNS_DOMAIN="$RZ_SLOWDNS_LAMA"
    peringatan "Domain SlowDNS custom lama dipertahankan: ${SLOWDNS_DOMAIN} (bukan slow.${DOMAIN})."
fi
info "Domain SlowDNS: ${SLOWDNS_DOMAIN}"
# Domain Surya efektif: custom lama dipertahankan (bukan
# surya.<domain-lama> bawaan), selain itu surya.<domain> —
# binary+unit Surya dibundel bahan sejak 28 Des 2026, fresh
# install langsung lengkap HC+Surya+DNSTT.
SURYA_DOMAIN="$(rz_nameserver_efektif "${RZ_SURYA_LAMA:-}" \
    "surya.${DOMAIN}" "surya.${RZ_DOMAIN_LAMA:-}")"
if [ "$SURYA_DOMAIN" != "surya.${DOMAIN}" ]; then
    peringatan "Domain Surya custom lama dipertahankan: ${SURYA_DOMAIN} (bukan surya.${DOMAIN})."
fi
info "Domain Surya: ${SURYA_DOMAIN}"
# Domain MaxDNS efektif: custom lama dipertahankan (bukan
# ns-max.<domain-lama> bawaan), selain itu ns-max.<domain> —
# diteruskan ke installer SlowDNS pola Surya (RZ_MAX_DOMAIN).
[ -n "${RZ_MAX_DOMAIN:-}" ] && RZ_MAX_LAMA="$(rz_normalisasi_domain "$RZ_MAX_DOMAIN")"
MAX_DOMAIN="$(rz_nameserver_efektif "${RZ_MAX_LAMA:-}" \
    "ns-max.${DOMAIN}" "ns-max.${RZ_DOMAIN_LAMA:-}")"
if [ "$MAX_DOMAIN" != "ns-max.${DOMAIN}" ]; then
    peringatan "Domain MaxDNS custom lama dipertahankan: ${MAX_DOMAIN} (bukan ns-max.${DOMAIN})."
fi
info "Domain MaxDNS: ${MAX_DOMAIN}"
# Mode background/panel tidak melewati prompt cek A record di atas
# (audit 26 Des 2026): domain yang belum mengarah ke VPS ini baru
# ketahuan gagal di langkah sertifikat sesudah apt belasan menit.
# Peringatkan sejak awal di log (tidak menghentikan: domain bisa
# saja di-proxy Cloudflare dan sertifikat tetap terbit).
if [ "$RZ_BG_RUN" = "1" ]; then
    _IP_BG="$(curl -fsS --max-time 10 https://ipinfo.io/ip 2>/dev/null || true)"
    rz_ipv4_valid "$_IP_BG" || _IP_BG=""
    _IP_DOM_BG="$(timeout 10 getent hosts "$DOMAIN" 2>/dev/null | awk '{print $1}' | head -n 1)"
    if [ -z "$_IP_DOM_BG" ]; then
        peringatan "Domain ${DOMAIN} belum bisa di-resolve dari VPS ini — sertifikat kemungkinan gagal. Buat record A ${DOMAIN} ke IP VPS ini${_IP_BG:+ (${_IP_BG})}."
    elif [ -n "$_IP_BG" ] && rz_ipv4_valid "$_IP_DOM_BG" && [ "$_IP_DOM_BG" != "$_IP_BG" ]; then
        peringatan "Domain ${DOMAIN} mengarah ke ${_IP_DOM_BG}, bukan IP VPS ini (${_IP_BG}) — sertifikat kemungkinan gagal bila bukan proxy Cloudflare. Betulkan record A-nya."
    fi
    unset _IP_BG _IP_DOM_BG
fi
# Nameserver 1FTunnel efektif: custom lama dipertahankan,
# turunan x1ft-/ns1ft-<domain> hanya untuk fresh / turunan domain
# lama yang ditinggalkan (audit panel 27 Des 2026: dulu keduanya
# selalu diturunkan ulang, custom Edit Nameserver hilang diam-
# diam saat reinstall). Dipasang kembali ke unit sesudah
# installer SlowDNS di langkah 15b.
RZ_X1FT_DOMAIN="$(rz_nameserver_efektif "$RZ_X1FT_LAMA" \
    "$(rz_nama_1ft x1ft "$DOMAIN")" \
    "$(rz_nama_1ft x1ft "${RZ_DOMAIN_LAMA:-$DOMAIN}")")"
RZ_NS1FT_DOMAIN="$(rz_nameserver_efektif "$RZ_NS1FT_LAMA" \
    "$(rz_nama_1ft ns1ft "$DOMAIN")" \
    "$(rz_nama_1ft ns1ft "${RZ_DOMAIN_LAMA:-$DOMAIN}")")"
if [ "$RZ_X1FT_DOMAIN" != "$(rz_nama_1ft x1ft "$DOMAIN")" ]; then
    peringatan "Nameserver 1FTunnel Xray custom lama dipertahankan: ${RZ_X1FT_DOMAIN}."
fi
if [ "$RZ_NS1FT_DOMAIN" != "$(rz_nama_1ft ns1ft "$DOMAIN")" ]; then
    peringatan "Nameserver 1FTunnel SSH custom lama dipertahankan: ${RZ_NS1FT_DOMAIN}."
fi
info "Nameserver 1FTunnel: Xray ${RZ_X1FT_DOMAIN}, SSH ${RZ_NS1FT_DOMAIN}."
# Semua nameserver efektif wajib valid + tidak bentrok satu sama
# lain / domain utama / Surya lama (audit terminal): nama turunan
# bisa lewat 253/63 karakter, dan DOMAIN_DNSTT dari env
# background / custom lama bisa sama dengan nameserver lain —
# SlowDNS lalu tidak akan pernah connect walau ringkasan bilang
# selesai.
for _nama_ns in "$DOMAIN_DNSTT" "$SLOWDNS_DOMAIN" \
                "$RZ_X1FT_DOMAIN" "$RZ_NS1FT_DOMAIN" \
                "$SURYA_DOMAIN" "$MAX_DOMAIN"; do
    rz_domain_valid "$_nama_ns" \
        || gagal "Nameserver '${_nama_ns}' tidak valid (terlalu panjang?) — pakai domain utama yang lebih pendek / betulkan nameserver lama, lalu ulangi. Belum ada yang diubah di sistem."
done
unset _nama_ns
for _ns_a in "$DOMAIN" "$DOMAIN_DNSTT" "$SLOWDNS_DOMAIN" \
             "$RZ_X1FT_DOMAIN" "$RZ_NS1FT_DOMAIN" \
             "$SURYA_DOMAIN" "$MAX_DOMAIN"; do
    _ns_n=0
    for _ns_b in "$DOMAIN" "$DOMAIN_DNSTT" "$SLOWDNS_DOMAIN" \
                 "$RZ_X1FT_DOMAIN" "$RZ_NS1FT_DOMAIN" \
                 "$SURYA_DOMAIN" "$MAX_DOMAIN"; do
        [ "$_ns_a" = "$_ns_b" ] && _ns_n=$((_ns_n + 1))
    done
    if [ "$_ns_n" -gt 1 ]; then
        gagal "Nameserver bentrok: ${_ns_a} dipakai lebih dari sekali (domain utama/HC/DNSTT/x1ft/ns1ft/Surya/MaxDNS wajib beda) — betulkan lewat Edit Nameserver / domain lain, lalu ulangi. Belum ada yang diubah di sistem."
    fi
done
unset _ns_a _ns_b _ns_n
# Record AAAA (audit terminal): HAProxy bind IPv4; AAAA menunjuk ke
# tempat lain bikin sebagian client gagal connect walau A benar.
AAAA_DOMAIN="$(rz_cek_aaaa "$DOMAIN" | head -n 3)"
if [ -n "$AAAA_DOMAIN" ]; then
    peringatan "Domain ${DOMAIN} punya record AAAA: $(printf '%s' "$AAAA_DOMAIN" | tr '\n' ' ')"
    peringatan "Pastikan AAAA menunjuk IPv6 VPS ini, atau hapus record AAAA-nya — HAProxy ROODYZAIN listen IPv4."
    catat_gagal_opsional "Record AAAA ${DOMAIN}" "Hapus AAAA atau arahkan ke IPv6 VPS ini di panel DNS, lalu cek lagi dari HP."
fi
unset AAAA_DOMAIN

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
    if ! read -rp "Pilih [1/2] (default 1): " PILIH_MODE; then
        gagal "Input dibatalkan (stdin tertutup). Jalankan setup.sh di terminal interaktif."
    fi
    case "${PILIH_MODE:-1}" in
        2)
            info "Install manual (foreground) — jangan tutup terminal sampai selesai."
            # Log foreground diputar + dicatat seperti background
            # (audit terminal): hasil lama tidak terbaca sebagai
            # hasil instalasi ini, dan log tetap ada bila SSH putus.
            rz_log_install_baru "$LOG_INSTALL" \
                || gagal "Tidak bisa menyiapkan log instalasi ${LOG_INSTALL}."
            rz_mulai_tee_log "$LOG_INSTALL"
            info "Log instalasi dicatat ke ${LOG_INSTALL}."
            ;;
        *)
            info "Install di balik layar — menyiapkan proses background..."
            # Sesi screen lama dicek SEBELUM log diputar, supaya log
            # instalasi yang masih jalan tidak ikut terputar.
            if command -v screen >/dev/null 2>&1 \
                && screen -ls 2>/dev/null | grep -qE '[0-9]+\.roodyzain([[:space:]]|$)'; then
                gagal "Sesi screen 'roodyzain' sudah ada (instalasi lain / sesi lama). Lihat: screen -r roodyzain — selesaikan/matikan dulu, lalu ulangi."
            fi
            # Log diputar dulu (audit 23 Des 2026): hasil
            # "INSTALASI SELESAI/GAGAL" instalasi lama tidak boleh
            # terbaca sebagai hasil instalasi ini.
            rz_log_install_baru "$LOG_INSTALL" \
                || gagal "Tidak bisa menyiapkan log instalasi ${LOG_INSTALL}."
            # screen lebih enak (bisa dilihat ulang), nohup+setsid jadi cadangan.
            if command -v screen >/dev/null 2>&1; then
                # Anak dijalankan dari $REPO_DIR/setup.sh, bukan $0
                # (audit 26 Des 2026): $0 bisa /dev/fd/63 (process
                # substitution) atau path relatif yang tidak ada di
                # cwd screen — anak langsung mati, log kosong.
                RZ_LOCK_HELD=1 RZ_DOMAIN="$DOMAIN" RZ_DOMAIN_DNSTT="$DOMAIN_DNSTT" RZ_REPO_DIR="$REPO_DIR" \
                    RZ_INSTALL_BADVPN="${RZ_INSTALL_BADVPN:-0}" RZ_ACME_EMAIL="${RZ_ACME_EMAIL:-}" \
                    RZ_MODE_PANEL="${RZ_MODE_PANEL:-}" RZ_PANEL_ROUTING_AKHIR="${RZ_PANEL_ROUTING_AKHIR:-}" \
                    RZ_PANEL_MAINT_LOCK_HELD=1 RZ_PANEL_MAINT_LOCK="${RZ_PANEL_MAINT_LOCK:-}" \
                    RZ_X1FT_DOMAIN="${RZ_X1FT_DOMAIN:-}" RZ_NS1FT_DOMAIN="${RZ_NS1FT_DOMAIN:-}" \
                    RZ_SURYA_DOMAIN="${RZ_SURYA_DOMAIN:-}" RZ_MAX_DOMAIN="${MAX_DOMAIN:-}" \
                    screen -dmS roodyzain bash "$REPO_DIR/setup.sh" --background-run
                LAUNCHER="screen"
                # Verifikasi anak benar-benar hidup: screen exit 0
                # walau anaknya langsung mati. Anak menunggu lock
                # induk lepas (maks 30 dtk), jadi sesi harus ada.
                sleep 2
                if ! screen -ls 2>/dev/null | grep -qE '[0-9]+\.roodyzain([[:space:]]|$)'; then
                    echo -e "${MERAH}Proses background langsung mati. Isi log terakhir:${RESET}" >&2
                    tail -n 20 "$LOG_INSTALL" >&2 2>/dev/null || true
                    gagal "Instalasi background gagal diluncurkan — periksa log di atas, lalu ulangi (pilih manual [2] untuk melihat error langsung)."
                fi
            else
                RZ_LOCK_HELD=1 RZ_DOMAIN="$DOMAIN" RZ_DOMAIN_DNSTT="$DOMAIN_DNSTT" RZ_REPO_DIR="$REPO_DIR" \
                    RZ_INSTALL_BADVPN="${RZ_INSTALL_BADVPN:-0}" RZ_ACME_EMAIL="${RZ_ACME_EMAIL:-}" \
                    RZ_MODE_PANEL="${RZ_MODE_PANEL:-}" RZ_PANEL_ROUTING_AKHIR="${RZ_PANEL_ROUTING_AKHIR:-}" \
                    RZ_PANEL_MAINT_LOCK_HELD=1 RZ_PANEL_MAINT_LOCK="${RZ_PANEL_MAINT_LOCK:-}" \
                    RZ_X1FT_DOMAIN="${RZ_X1FT_DOMAIN:-}" RZ_NS1FT_DOMAIN="${RZ_NS1FT_DOMAIN:-}" \
                    RZ_SURYA_DOMAIN="${RZ_SURYA_DOMAIN:-}" RZ_MAX_DOMAIN="${MAX_DOMAIN:-}" \
                    setsid nohup bash "$REPO_DIR/setup.sh" --background-run >/dev/null 2>&1 < /dev/null &
                PID_ANAK=$!
                LAUNCHER="nohup"
                sleep 2
                if ! rz_proses_hidup "$PID_ANAK"; then
                    echo -e "${MERAH}Proses background langsung mati. Isi log terakhir:${RESET}" >&2
                    tail -n 20 "$LOG_INSTALL" >&2 2>/dev/null || true
                    gagal "Instalasi background gagal diluncurkan — periksa log di atas, lalu ulangi (pilih manual [2] untuk melihat error langsung)."
                fi
                unset PID_ANAK
            fi
            echo ""
            echo -e "${HIJAU}Instalasi berjalan di balik layar (${LAUNCHER}, terverifikasi hidup).${RESET}"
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
    # DPkg::Lock::Timeout=180 (audit fresh 23 Des 2026): VPS baru
    # sering apt-nya sedang dipegang cloud-init/unattended-upgrades;
    # tunggu lock lepas daripada langsung gagal "Could not get lock".
    # 180, bukan 300: batas total apt update 300 dtk, lock yang
    # menunggu 300 menyisakan 0 dtk untuk kerja apt-nya sendiri.
    DEBIAN_FRONTEND=noninteractive \
        timeout "$_batas" apt-get -o DPkg::Lock::Timeout=180 \
                        -o Dpkg::Options::="--force-confdef" \
                        -o Dpkg::Options::="--force-confold" "$@"
}

# Matikan dulu timer update otomatis Ubuntu — sering memegang kunci
# dpkg sehingga apt installer menunggu lalu mati di tengah jalan.
timeout 120 systemctl stop apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
timeout 60 systemctl disable apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true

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

info "Menginstal paket inti..."
# Paket inti vs opsional TERPISAH (audit terminal): dulu satu paket
# opsional (vnstat/lsof/dll) yang tidak ada di mirror menggagalkan
# seluruh instalasi. Inti gagal = berhenti; opsional gagal =
# catatan, instalasi lanjut. sslh masuk inti (audit terminal):
# SlowDNS wajib sslh, dulu baru di-apt belakangan oleh
# install-slowdns-1ftunnel sehingga mirror macet di tengah =
# SlowDNS gagal padahal paket inti sudah lolos. Dicoba 2x (pola
# apt update): hiccup mirror sesaat tidak langsung membunuh
# instalasi fresh.
RZ_PAKET_INTI=(
    curl wget socat cron screen iptables iptables-persistent netfilter-persistent
    haproxy nginx dropbear openvpn easy-rsa openssh-server sslh
    jq uuid-runtime openssl python3 python3-yaml procps iproute2
    ca-certificates gnupg
)
if ! apt install -y "${RZ_PAKET_INTI[@]}"; then
    peringatan "apt install paket inti gagal (percobaan 1/2), coba lagi..."
    # Percobaan pertama bisa mati di tengah konfigurasi paket:
    # pulihkan dpkg dulu supaya percobaan kedua tidak langsung
    # ditolak "dpkg was interrupted".
    timeout 300 dpkg --configure -a 2>/dev/null || true
    sleep 3
    apt install -y "${RZ_PAKET_INTI[@]}" \
        || gagal "apt install paket inti gagal/timeout 900 dtk (sudah dicoba 2x). Periksa jaringan/mirror, lalu ulangi instalasi."
fi
unset RZ_PAKET_INTI
ok "Paket inti terinstal."
# sslh yang baru terpasang dari paket bisa jalan dengan config
# bawaan distro (--listen 0.0.0.0:443) dan merebut 443 dari
# HAProxy sebelum install-slowdns-1ftunnel mengonfigurasinya ke
# 127.0.0.1:2222. Config ROODYZAIN yang sudah benar (reinstall)
# TIDAK disentuh; selain itu sslh dimatikan dulu, installer
# SlowDNS yang menyalakan lagi dengan config yang benar.
if ! grep -qs -- '--listen[= ]127\.0\.0\.1:2222' "${RZ_SSLH_DEFAULT:-/etc/default/sslh}" \
    && timeout 15 systemctl is-active --quiet sslh 2>/dev/null; then
    peringatan "sslh jalan dengan config bawaan paket — dimatikan dulu (dikonfigurasi + dinyalakan lagi oleh install-slowdns-1ftunnel)."
    timeout 120 systemctl stop sslh 2>/dev/null || true
fi
info "Menginstal paket opsional (vnstat, fail2ban, dnsutils, dll)..."
if apt install -y vnstat fail2ban git unzip zip dnsutils lsof psmisc; then
    ok "Paket opsional terinstal."
else
    peringatan "Paket opsional gagal diinstal — instalasi lanjut tanpa vnstat/fail2ban/dnsutils/lsof/psmisc/zip."
    catat_gagal_opsional "Paket opsional apt" "Jalankan: apt install -y vnstat fail2ban git unzip zip dnsutils lsof psmisc — lalu jalankan ulang setup.sh."
fi
# ss awal tidak ada: cek port template DIULANG sekarang iproute2
# terpasang, sebelum config apa pun ditimpa.
if [ "${RZ_PF_SS_TIDAK_ADA:-0}" = "1" ]; then
    RZ_PF_SS_TIDAK_ADA=0
    BENTROK_PORT="$(rz_cek_port_bentrok)"; _rc_port=$?
    if [ "$_rc_port" = "2" ]; then
        # ss tetap tidak bisa dipakai/kosong sesudah apt (audit
        # 26 Des 2026): dulu terbaca sebagai "port bentrok" dengan
        # daftar kosong. Ini bukan bentrok — ceknya yang gagal.
        gagal "Perintah ss tidak bisa dipakai/kosong sesudah apt — port template tidak bisa diverifikasi. Periksa iproute2 (ss -tulnp), lalu ulangi instalasi. Config lama belum ditimpa."
    elif [ "$_rc_port" != "0" ]; then
        peringatan "Port template ROODYZAIN sudah dipakai proses lain:"
        printf '%s\n' "$BENTROK_PORT" | sed 's/^/  - /' >&2
        gagal "Matikan proses di atas dulu, lalu ulangi instalasi. Config lama belum ditimpa."
    fi
    unset _rc_port
    unset BENTROK_PORT
    ok "Cek port sesudah apt: bersih."
fi
# Template divalidasi kering ulang sesudah apt: binary haproxy/nginx
# sekarang ada, jadi validasi keringnya benar-benar jalan.
if ! TEMPLATE_RUSAK="$(rz_validasi_template "$REPO_DIR")"; then
    echo -e "${MERAH}Template fodder tidak valid (validasi kering sesudah apt):${RESET}" >&2
    printf '%s\n' "$TEMPLATE_RUSAK" | sed 's/^/  - /' >&2
    gagal "Perbaiki template fodder / unduh ulang repo, lalu ulangi instalasi. Config lama belum ditimpa."
fi
unset TEMPLATE_RUSAK

# Debian 12 minimal tidak memasang rsyslog bawaan (Ubuntu iya) — tanpa ini
# /var/log/auth.log tidak ada dan fail2ban jail sshd gagal start.
# Ditemukan saat install pertama di VPS 126, 10 Des 2026.
if [ "${ID:-}" = "debian" ]; then
    info "Debian terdeteksi — memasang rsyslog untuk fail2ban..."
    if apt install -y rsyslog; then
        ok "rsyslog terpasang (fail2ban sshd bisa log ke /var/log/auth.log)."
    else
        peringatan "rsyslog gagal diinstal — fail2ban jail sshd mungkin tidak jalan, instalasi lanjut."
        catat_gagal_opsional "rsyslog (fail2ban)" "Jalankan: apt install -y rsyslog — lalu jalankan ulang setup.sh."
    fi
    timeout 60 systemctl enable --now rsyslog >/dev/null 2>&1 || true
    timeout 120 systemctl restart ssh >/dev/null 2>&1 || true
fi

# ------------------------------------------------------------------
# 5. Direktori state, file domain/city/isp, database kosong, log
# ------------------------------------------------------------------
judul "Menyiapkan direktori state dan database"

for d in /etc/xray /etc/xray/vmess /etc/xray/vless /etc/xray/trojan \
         /etc/xray/shadowsocks /etc/xray/ssh /etc/xray/hysteria2 \
         /var/log/xray /etc/haproxy /etc/nginx/conf.d; do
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
# DB Hysteria2 (touch = buat bila belum ada, isi lama dipertahankan).
touch /etc/xray/hysteria2/.hysteria.db /etc/xray/hysteria2/.trial.db

# File domain TIDAK ditulis di sini (audit terminal): ditulis
# sesudah sertifikat sukses di langkah 7, supaya instalasi yang
# gagal di sertifikat tidak meninggalkan state domain baru yang
# menunjuk cert lama. State lama sudah ditangkap + akan di-backup.
chmod 750 /etc/xray /etc/xray/vmess /etc/xray/vless /etc/xray/trojan \
    /etc/xray/shadowsocks /etc/xray/ssh /etc/xray/hysteria2
chmod 600 /etc/xray/*/*.db 2>/dev/null || true
# IP publik untuk kolom DNS Server output SlowDNS/DNSTT panel.
IP_PUBLIK="$(curl -fsS --max-time 10 https://ipinfo.io/ip 2>/dev/null || true)"
if rz_ipv4_valid "$IP_PUBLIK"; then
    printf '%s\n' "$IP_PUBLIK" > /etc/xray/server-ip
elif [ -s /etc/xray/server-ip ] \
    && ! rz_ipv4_valid "$(head -n 1 /etc/xray/server-ip 2>/dev/null)"; then
    # Isi lama rusak (HTML captive-portal dsb) jangan dipertahankan.
    rm -f /etc/xray/server-ip
fi

# Kota + ISP dari ipinfo.io; bila gagal, isi "Tidak diketahui".
# Satu baris, maks 80 karakter: jawaban HTML multi-baris dari
# captive-portal tidak boleh masuk file state.
KOTA="$(curl -fsS --max-time 10 https://ipinfo.io/city 2>/dev/null | head -n 1 | cut -c1-80 || true)"
ISP="$(curl -fsS --max-time 10 https://ipinfo.io/org 2>/dev/null | head -n 1 | cut -c1-80 || true)"
case "$KOTA" in *'<'*|*'>'*) KOTA="" ;; esac
case "$ISP" in *'<'*|*'>'*) ISP="" ;; esac
printf '%s\n' "${KOTA:-Tidak diketahui}" > /etc/xray/city
printf '%s\n' "${ISP:-Tidak diketahui}" > /etc/xray/isp
printf '%s\n' "$ROODYZAIN_VERSI" > /etc/xray/version

# Config notifikasi Telegram (opsional, nonaktif sampai diisi via settelegram).
# Dibuat hanya bila belum ada, supaya install ulang tidak menghapus token.
if [ ! -f /etc/xray/telegram.conf ]; then
    printf '%s\n' 'TG_BOT_TOKEN=""' 'TG_CHAT_ID=""' 'TG_ENABLED=0' > /etc/xray/telegram.conf
    chmod 600 /etc/xray/telegram.conf
fi

# Izin file rahasia lama disegarkan juga (token Telegram, limitip,
# email acme): dulu hanya file yang baru dibuat yang 600.
chmod 600 /etc/xray/telegram.conf /etc/xray/limitip.db \
    /etc/xray/limitip.conf /etc/xray/acme-email 2>/dev/null || true
touch /var/log/xray/access.log /var/log/xray/error.log
# Log ditulis xray yang jalan sebagai root. access.log berisi IP +
# email pembeli: 640, bukan world-readable (audit terminal).
chown -R root:root /var/log/xray
chmod 750 /var/log/xray
chmod 640 /var/log/xray/access.log /var/log/xray/error.log

ok "Direktori state dan database siap."

# ------------------------------------------------------------------
# 6. Instal Xray core (bundel core sendiri DULU, resmi cadangan)
# ------------------------------------------------------------------
judul "Menginstal Xray core"

# Bundel repo = core sendiri 26.12.22 (SHA d88491a1... di bawah),
# mendukung transport DNSTT + custom payload DeemXray; custom
# VLESS/VMess terbukti connect dari HP pemilik di noob
# (31 Des 2026). BUKAN xray.bin pemilik DeemXray (26.11.9,
# SHA ac2dd379...) — binary itu jangan dibundel lagi.
# Urutan (audit terminal): bundel dipasang DULU. Fresh install
# TIDAK wajib mengunduh Xray resmi yang tak ter-pin versinya
# (script instal XTLS main + rilis terbaru) bila bundel ada dan
# sehat — unduhan itu dulu wajib dan bisa menggagalkan instalasi
# fresh sesudah apt belasan menit, padahal binary yang akhirnya
# dipakai adalah bundelnya. Xray resmi hanya cadangan bila
# bundel tidak ada/gagal; DNSTT tidak connect di jalur resmi
# (inbound vless-dnstt+alias dicabut di langkah 8).
# Idempoten: SHA sama + sehat = dilewati. Binary lama yang sehat
# dibackup ke xray.official sebelum diganti; binary bundel gagal
# jalan = rollback backup itu, atau (fresh, tanpa backup) dicabut
# supaya jalur resmi di bawah yang menentukan.
RZ_XRAY_CUSTOM_SHA="d88491a13c49aa8a9c661c7232bc90de017775684d0f32ef56822a9a5c02c778"
RZ_XRAY_CUSTOM_OK=0
RZ_XRAY_SHA_SKRG="$(sha256sum /usr/local/bin/xray 2>/dev/null | awk '{print $1}')"
if [ "$RZ_XRAY_SHA_SKRG" = "$RZ_XRAY_CUSTOM_SHA" ] \
    && rz_binary_sehat /usr/local/bin/xray xray; then
    RZ_XRAY_CUSTOM_OK=1
    ok "Xray core sendiri sudah terpasang (SHA sama) — unduhan dilewati."
elif ls "${REPO_DIR}"/fodder/xray/xray-dnstt.b64.part* >/dev/null 2>&1; then
    _XRAY_DNSTT_TMP="$(mktemp /tmp/rz-xray-dnstt.XXXXXX)"
    RZ_XRAY_CFG_UJI="/etc/xray/config.json"
    [ -f "$RZ_XRAY_CFG_UJI" ] || RZ_XRAY_CFG_UJI="${REPO_DIR}/fodder/xray/xray.json"
    # Tes config lama ATAU template (audit 26 Des 2026): config lama
    # yang rusak/custom tidak boleh menolak binary bundel padahal
    # config baru dari template (yang akan dipakai) valid.
    # Sebab gagal dibedakan di log (28 Des 2026): pesan generik
    # memaksa tebak-tebakan base64/SHA/run-test/install.
    RZ_XRAY_GAGAL=""
    if ! cat "${REPO_DIR}"/fodder/xray/xray-dnstt.b64.part* | base64 -d | gzip -dc > "$_XRAY_DNSTT_TMP" 2>/dev/null; then
        RZ_XRAY_GAGAL="rakit base64 bundel gagal"
    elif [ "$(sha256sum "$_XRAY_DNSTT_TMP" 2>/dev/null | awk '{print $1}')" != "$RZ_XRAY_CUSTOM_SHA" ]; then
        RZ_XRAY_GAGAL="SHA-256 bundel tidak cocok (bundel rusak/basi)"
    elif ! chmod 755 "$_XRAY_DNSTT_TMP"; then
        RZ_XRAY_GAGAL="chmod binary bundel gagal"
    elif ! timeout 30 "$_XRAY_DNSTT_TMP" run -test -config "$RZ_XRAY_CFG_UJI" >/dev/null 2>&1 \
        && ! timeout 30 "$_XRAY_DNSTT_TMP" run -test -config "${REPO_DIR}/fodder/xray/xray.json" >/dev/null 2>&1; then
        RZ_XRAY_GAGAL="xray run -test menolak config lama + template"
    elif rz_binary_sehat /usr/local/bin/xray xray \
        && ! cp -a /usr/local/bin/xray /usr/local/bin/xray.official; then
        RZ_XRAY_GAGAL="backup xray.official gagal"
    elif ! { mkdir -p /usr/local/bin \
        && install -m 755 "$_XRAY_DNSTT_TMP" /usr/local/bin/xray.new \
        && mv /usr/local/bin/xray.new /usr/local/bin/xray; }; then
        RZ_XRAY_GAGAL="pasang binary bundel ke /usr/local/bin/xray gagal"
    fi
    if [ -z "$RZ_XRAY_GAGAL" ]; then
        if rz_binary_sehat /usr/local/bin/xray xray; then
            RZ_XRAY_CUSTOM_OK=1
            ok "Xray core sendiri 26.12.22 terpasang dari bundel (DNSTT + custom payload DeemXray) — Xray resmi tidak perlu diunduh."
        else
            peringatan "Xray bundel gagal jalan — rollback ke binary lama bila ada."
            if rz_binary_sehat /usr/local/bin/xray.official xray; then
                if install -m 755 /usr/local/bin/xray.official /usr/local/bin/xray.new \
                    && mv /usr/local/bin/xray.new /usr/local/bin/xray; then
                    :
                else
                    gagal "Rollback Xray ke binary lama GAGAL — pulihkan manual: install -m 755 /usr/local/bin/xray.official /usr/local/bin/xray"
                fi
            else
                # Fresh: tidak ada binary lama yang sehat. Cabut
                # bundel yang gagal jalan supaya jalur resmi di
                # bawah mengunduh penggantinya.
                rm -f /usr/local/bin/xray
            fi
            catat_gagal_opsional "Binary Xray core sendiri (bundel)" "Update script lewat Features [17], lalu jalankan ulang setup.sh supaya binary bundel terpasang."
        fi
    else
        peringatan "Xray bundel gagal dipasang (${RZ_XRAY_GAGAL}) — mencoba Xray resmi sebagai cadangan, DNSTT DeemXray tidak connect di jalur resmi."
        catat_gagal_opsional "Binary Xray core sendiri (bundel)" "Update script lewat Features [17], lalu jalankan ulang setup.sh supaya binary bundel terpasang."
    fi
    rm -f "$_XRAY_DNSTT_TMP"
    unset _XRAY_DNSTT_TMP RZ_XRAY_GAGAL
else
    peringatan "File xray-dnstt.b64.part* tidak ada di repo — mencoba Xray resmi sebagai cadangan, DNSTT DeemXray tidak connect di jalur resmi."
    catat_gagal_opsional "Binary Xray core sendiri (bundel)" "Update script lewat Features [17], lalu jalankan ulang setup.sh supaya binary bundel terpasang."
fi
unset RZ_XRAY_SHA_SKRG

# Cadangan resmi: hanya bila bundel tidak terpasang. Binary lama
# yang sehat (reinstall / hasil rollback) dipertahankan tanpa
# unduhan; selain itu unduh script instal resmi XTLS (tak ter-pin
# — alasan jalur ini hanya cadangan) dengan coba ulang 3x.
if [ "$RZ_XRAY_CUSTOM_OK" != "1" ]; then
    if rz_binary_sehat /usr/local/bin/xray xray; then
        info "Xray yang ada dipertahankan sebagai cadangan (bundel belum terpasang) — unduhan resmi dilewati."
    else
        if [ -x /usr/local/bin/xray ]; then
            peringatan "Binary Xray ada tapi korup (tes version gagal) — dipasang ulang dari resmi."
            mv -f /usr/local/bin/xray "/usr/local/bin/xray.korup-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
        fi
        _XRAY_INSTALL_SH="$(mktemp /tmp/rz-xray-install.XXXXXX.sh)"
        for _coba in 1 2 3; do
            if curl -fsSL --retry 2 --retry-delay 2 --max-time 120 \
                    -o "$_XRAY_INSTALL_SH" \
                    https://github.com/XTLS/Xray-install/raw/main/install-release.sh \
                && timeout 300 bash "$_XRAY_INSTALL_SH" install \
                && rz_binary_sehat /usr/local/bin/xray xray; then
                break
            fi
            [ "$_coba" -lt 3 ] && peringatan "Instal Xray resmi gagal (percobaan ${_coba}/3), coba lagi..."
            sleep 3
        done
        rm -f "$_XRAY_INSTALL_SH"
        unset _coba _XRAY_INSTALL_SH
    fi
    rz_binary_sehat /usr/local/bin/xray xray \
        || gagal "Binary Xray tidak ada/korup: bundel core sendiri gagal dipasang dan cadangan resmi juga gagal (/usr/local/bin/xray). Periksa jaringan ke GitHub, lalu ulangi instalasi."
fi
ok "Xray terinstal: $(/usr/local/bin/xray version 2>/dev/null | head -n 1)"

# ------------------------------------------------------------------
# 7. Sertifikat TLS lewat acme.sh (standalone, gabung jadi satu .pem)
# ------------------------------------------------------------------
judul "Menerbitkan sertifikat TLS untuk ${DOMAIN}"

# acme.sh TIDAK dibundel di repo — diambil dari installer resminya.
# Coba ulang + cadangan tarball GitHub (audit fresh 23 Des 2026):
# dulu get.acme.sh hiccup sekali = instalasi mati total di sini.
if ! rz_binary_sehat /root/.acme.sh/acme.sh acme; then
    [ -x /root/.acme.sh/acme.sh ] \
        && peringatan "acme.sh ada tapi korup (tes --version gagal) — dipasang ulang, sertifikat lama di home acme.sh dipertahankan."
    info "Menginstal acme.sh..."
    for _coba in 1 2 3; do
        curl -fsSL --retry 2 --retry-delay 2 --max-time 120 \
            https://get.acme.sh 2>/dev/null | timeout 180 sh >/dev/null 2>&1 || true
        rz_binary_sehat /root/.acme.sh/acme.sh acme && break
        [ "$_coba" -lt 3 ] && peringatan "Instal acme.sh gagal (percobaan ${_coba}/3), coba lagi..."
        sleep 3
    done
    unset _coba
    if ! rz_binary_sehat /root/.acme.sh/acme.sh acme; then
        peringatan "get.acme.sh gagal — mencoba tarball acme.sh dari GitHub..."
        _ACME_SRC="$(mktemp -d /tmp/rz-acme-src.XXXXXX)"
        if curl -fsSL --retry 2 --retry-delay 2 --max-time 120 --max-filesize 52428800 \
                -o "${_ACME_SRC}/acme.tar.gz" \
                https://github.com/acmesh-official/acme.sh/archive/refs/heads/master.tar.gz \
            && timeout 120 tar xzf "${_ACME_SRC}/acme.tar.gz" -C "$_ACME_SRC" \
            && timeout 180 bash "${_ACME_SRC}/acme.sh-master/acme.sh" \
                --install --home /root/.acme.sh >/dev/null 2>&1; then
            ok "acme.sh terpasang dari tarball GitHub."
        fi
        rm -rf "$_ACME_SRC"
        unset _ACME_SRC
    fi
    rz_binary_sehat /root/.acme.sh/acme.sh acme \
        || gagal "acme.sh gagal diinstal (get.acme.sh + GitHub sama-sama gagal). Periksa jaringan ke internet, lalu ulangi instalasi."
fi
# Port 80/443 harus kosong saat mode standalone dan nanti milik
# HAProxy. Image provider sering membawa apache2/lighttpd/caddy
# yang sudah jalan memegang 80 — dulu sertifikat gagal dua CA lalu
# HAProxy gagal bind. VPS ini khusus ROODYZAIN: matikan + disable.
for _web in apache2 lighttpd caddy; do
    if timeout 15 systemctl is-active --quiet "$_web" 2>/dev/null; then
        peringatan "${_web} sedang jalan memegang port web — dimatikan (port 80/443 milik HAProxy ROODYZAIN)."
        timeout 120 systemctl stop "$_web" 2>/dev/null || true
        timeout 60 systemctl disable "$_web" >/dev/null 2>&1 || true
    fi
done
unset _web
timeout 120 systemctl stop haproxy nginx 2>/dev/null || true

LEWATI_TERBIT=false
# Domain2 yang dipertahankan wajib ikut SAN cert yang diterbitkan:
# dulu cert diterbitkan hanya domain utama, lalu cek SAN domain2
# di bawah gagal + backup dipulihkan + setup diulang = loop
# selamanya. Domain2 valid != domain utama -> -d keduanya.
RZ_DOMAIN2_CERT="$(rz_normalisasi_domain "$(head -n 1 /etc/xray/domain2 2>/dev/null || true)")"
rz_domain_valid "$RZ_DOMAIN2_CERT" || RZ_DOMAIN2_CERT=""
[ "$RZ_DOMAIN2_CERT" = "$DOMAIN" ] && RZ_DOMAIN2_CERT=""
RZ_CERT_ARGS=(-d "$DOMAIN")
[ -n "$RZ_DOMAIN2_CERT" ] && RZ_CERT_ARGS+=(-d "$RZ_DOMAIN2_CERT")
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
            -checkhost "$DOMAIN" 2>/dev/null | grep -q "does match certificate" \
        && { [ -z "$RZ_DOMAIN2_CERT" ] || openssl x509 -in /etc/haproxy/roodyzain.pem -noout \
            -checkhost "$RZ_DOMAIN2_CERT" 2>/dev/null | grep -q "does match certificate"; }; then
        LEWATI_TERBIT=true
        info "Sertifikat lama masih berlaku untuk ${DOMAIN} — penerbitan dilewati."
    fi
fi

if [ "$LEWATI_TERBIT" = false ]; then
    info "Menerbitkan sertifikat (mode standalone, ECC)..."
    # timeout membunuh acme.sh bisa melewatkan post-hook — nyalakan lagi
    # HAProxy+Nginx sebelum gagal agar TLS pembeli tidak tertinggal mati.
    if ! timeout 300 /root/.acme.sh/acme.sh --issue "${RZ_CERT_ARGS[@]}" --standalone --keylength ec-256 --server letsencrypt --force --pre-hook "timeout 120 systemctl stop haproxy nginx" --post-hook "timeout 120 systemctl start haproxy nginx"; then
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
        timeout 300 /root/.acme.sh/acme.sh --issue "${RZ_CERT_ARGS[@]}" --standalone --keylength ec-256 --server zerossl --force --pre-hook "timeout 120 systemctl stop haproxy nginx" --post-hook "timeout 120 systemctl start haproxy nginx" \
            || { timeout 120 systemctl start haproxy nginx 2>/dev/null || true; gagal "Gagal menerbitkan sertifikat untuk ${DOMAIN} (Let's Encrypt dan ZeroSSL sama-sama gagal). Periksa: (1) domain sudah mengarah ke IP VPS ini, (2) port 80 tidak dipakai service lain, (3) firewall VPS membuka port 80."; }
        ok "Sertifikat diterbitkan lewat ZeroSSL (cadangan)."
    fi
fi

# Pasang sertifikat + perintah reload yang dipakai acme.sh tiap renew:
# gabungkan cert + key menjadi satu file .pem untuk HAProxy.
mkdir -p /etc/haproxy
RZ_CERT_TERPASANG=0
# reloadcmd (audit terminal): .pem digabung ATOMIK (tmp+mv, HAProxy
# tidak pernah membaca pem setengah tertulis saat renew), cert
# Hysteria2 ikut disegarkan + service-nya direstart, semua systemctl
# ber-timeout.
# reloadcmd renew: gabung ke tmp, validasi checkend/
# checkhost domain (+domain2)/pubkey, BARU mv+reload;
# gagal = pem lama dipertahankan, tidak di-reload.
RZ_RELOADCMD='dom=$(head -n 1 /etc/xray/domain 2>/dev/null); [ -n "$dom" ] || dom=__RZ_DOMAIN__; dom2=$(head -n 1 /etc/xray/domain2 2>/dev/null); tmp=$(mktemp /etc/haproxy/.rz-pem.XXXXXX) && cat /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key > "$tmp" && chmod 600 "$tmp" && openssl x509 -in "$tmp" -noout -checkend 86400 >/dev/null 2>&1 && openssl x509 -in "$tmp" -noout -checkhost "$dom" 2>/dev/null | grep -q "does match certificate" && { [ -z "$dom2" ] || openssl x509 -in "$tmp" -noout -checkhost "$dom2" 2>/dev/null | grep -q "does match certificate"; } && [ -n "$(openssl x509 -in "$tmp" -pubkey -noout 2>/dev/null)" ] && [ "$(openssl x509 -in "$tmp" -pubkey -noout 2>/dev/null)" = "$(openssl pkey -in "$tmp" -pubout 2>/dev/null)" ] && mv -f "$tmp" /etc/haproxy/roodyzain.pem && { if [ -d /etc/hysteria2 ]; then tc=$(mktemp /etc/hysteria2/.rz-cer.XXXXXX); tk=$(mktemp /etc/hysteria2/.rz-key.XXXXXX); awk -v c="$tc" -v k="$tk" '\''/-----BEGIN CERTIFICATE-----/{f=c} /-----BEGIN .*PRIVATE KEY-----/{f=k} f{print > f}'\'' /etc/haproxy/roodyzain.pem; chmod 644 "$tc"; chmod 600 "$tk"; mv -f "$tc" /etc/hysteria2/fullchain.cer; mv -f "$tk" /etc/hysteria2/key.pem; timeout 120 systemctl restart hysteria2 >/dev/null 2>&1 || true; fi; timeout 120 systemctl reload haproxy >/dev/null 2>&1 || timeout 120 systemctl restart haproxy >/dev/null 2>&1 || true; } || { rm -f "$tmp"; echo "renew cert: pem baru tidak lolos validasi checkend/checkhost/pubkey - pem lama dipertahankan, HAProxy tidak di-reload" >&2; }'
RZ_RELOADCMD="${RZ_RELOADCMD/__RZ_DOMAIN__/$DOMAIN}"
# Backup sertifikat lama SEBELUM install-cert menimpanya (audit
# terminal): backup utama langkah 8 baru dibuat sesudah langkah
# ini, jadi tanpa ini pem lama tidak ada salinannya sama sekali
# bila langkah berikutnya gagal.
RZ_CERT_BACKUP=""
if [ -f /etc/haproxy/roodyzain.pem ] || [ -f /etc/haproxy/roodyzain.key ]; then
    RZ_CERT_BACKUP="/root/roodyzain-cert-lama-$(date +%Y%m%d-%H%M%S)"
    if mkdir -p "$RZ_CERT_BACKUP" && chmod 700 "$RZ_CERT_BACKUP"; then
        for _cert in roodyzain.pem roodyzain.crt roodyzain.key; do
            [ -f "/etc/haproxy/${_cert}" ] \
                && cp -aL "/etc/haproxy/${_cert}" "${RZ_CERT_BACKUP}/haproxy-${_cert}" 2>/dev/null || true
        done
        for _cert in fullchain.cer key.pem; do
            [ -f "/etc/hysteria2/${_cert}" ] \
                && cp -aL "/etc/hysteria2/${_cert}" "${RZ_CERT_BACKUP}/hysteria2-${_cert}" 2>/dev/null || true
        done
        unset _cert
        info "Sertifikat lama di-backup ke ${RZ_CERT_BACKUP}."
    else
        RZ_CERT_BACKUP=""
    fi
fi
if timeout 120 /root/.acme.sh/acme.sh --install-cert -d "$DOMAIN" --ecc \
    --fullchain-file /etc/haproxy/roodyzain.crt \
    --key-file /etc/haproxy/roodyzain.key \
    --reloadcmd "$RZ_RELOADCMD"; then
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
            -checkhost "$DOMAIN" 2>/dev/null | grep -q "does match certificate" \
        && { [ -z "$RZ_DOMAIN2_CERT" ] || openssl x509 -in /etc/haproxy/roodyzain.pem -noout \
            -checkhost "$RZ_DOMAIN2_CERT" 2>/dev/null | grep -q "does match certificate"; }; then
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
    rz_gabung_pem_atomik /etc/haproxy/roodyzain.crt \
        /etc/haproxy/roodyzain.key /etc/haproxy/roodyzain.pem \
        || gagal "Gagal menggabung sertifikat ke /etc/haproxy/roodyzain.pem."
fi
unset RZ_CERT_TERPASANG RZ_RELOADCMD
[ -s /etc/haproxy/roodyzain.pem ] \
    || gagal "File sertifikat /etc/haproxy/roodyzain.pem kosong/tidak ada."
# Cek ulang pem SESUDAH digabung: checkend 86400 + checkhost
# DOMAIN (+ SAN domain2 bila file domain2 ada) + pubkey cert/key
# berpasangan. Pem lama yang cert-nya valid tapi key-nya pasangan
# lain / SAN domain2 hilang dulu lolos lalu HAProxy gagal load di
# akhir. Gagal di sini = backup cert lama dipulihkan, instalasi
# berhenti jelas sebelum config apa pun ditimpa.
RZ_DOMAIN2_LAMA="$(rz_normalisasi_domain "$(head -n 1 /etc/xray/domain2 2>/dev/null || true)")"
if ! rz_cek_pem_domain /etc/haproxy/roodyzain.pem "$DOMAIN" \
        "$RZ_DOMAIN2_LAMA"; then
    if [ -n "${RZ_CERT_BACKUP:-}" ] \
        && rz_pulihkan_backup_cert "$RZ_CERT_BACKUP"; then
        gagal "Sertifikat hasil gabungan tidak lolos cek (kedaluwarsa <1 hari / tidak cocok ${DOMAIN}${RZ_DOMAIN2_LAMA:+ / SAN ${RZ_DOMAIN2_LAMA}} / kunci tidak berpasangan) — sertifikat lama DIPULIHKAN dari ${RZ_CERT_BACKUP}, instalasi dihentikan. Terbitkan sertifikat yang memuat ${DOMAIN}${RZ_DOMAIN2_LAMA:+ + ${RZ_DOMAIN2_LAMA}}, lalu ulangi."
    fi
    gagal "Sertifikat hasil gabungan tidak lolos cek (kedaluwarsa <1 hari / tidak cocok ${DOMAIN}${RZ_DOMAIN2_LAMA:+ / SAN ${RZ_DOMAIN2_LAMA}} / kunci tidak berpasangan) dan tidak ada backup cert lama yang bisa dipulihkan — instalasi dihentikan. Hapus pem rusak itu lalu jalankan ulang setup.sh supaya sertifikat diterbitkan bersih."
fi
unset RZ_DOMAIN2_LAMA RZ_CERT_BACKUP
chmod 600 /etc/haproxy/roodyzain.pem /etc/haproxy/roodyzain.key 2>/dev/null || true
ok "Sertifikat tersimpan di /etc/haproxy/roodyzain.pem"
# Cert domain LAMA: nonaktifkan renew-nya SESUDAH cert baru sukses
# (audit terminal) — dulu sebelum penerbitan, jadi penerbitan yang
# gagal ikut mematikan renew domain lama yang masih melayani
# pembeli. Dir cert dipindah, bukan dihapus.
if [ -n "${RZ_DOMAIN_LAMA:-}" ] && [ "$RZ_DOMAIN_LAMA" != "$DOMAIN" ]; then
    for _acme_lama in "/root/.acme.sh/${RZ_DOMAIN_LAMA}_ecc" "/root/.acme.sh/${RZ_DOMAIN_LAMA}"; do
        if [ -d "$_acme_lama" ]; then
            timeout 60 /root/.acme.sh/acme.sh --remove -d "$RZ_DOMAIN_LAMA" --ecc >/dev/null 2>&1 || true
            if [ -d "$_acme_lama" ]; then
                mv "$_acme_lama" "${_acme_lama}.nonaktif-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
            fi
            peringatan "Renew sertifikat domain lama ${RZ_DOMAIN_LAMA} dinonaktifkan (cert lama di-backup di home acme.sh)."
        fi
    done
    unset _acme_lama
fi
# Sertifikat sukses: BARU sekarang state domain ditulis (audit
# terminal), state lama di-backup dulu sebelum ditimpa.
if [ -f /etc/xray/domain ] || [ -f /etc/xray/slowdns-domain ] \
    || [ -f /etc/xray/dnstt-domain ]; then
    RZ_STATE_BACKUP="/root/roodyzain-state-domain-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$RZ_STATE_BACKUP" && chmod 700 "$RZ_STATE_BACKUP"
    for _state in domain slowdns-domain dnstt-domain domain2 \
                  slowdns-x1ft-domain slowdns-ns1ft-domain \
                  slowdns-surya-domain slowdns-max-domain; do
        [ -f "/etc/xray/${_state}" ] \
            && cp -aL "/etc/xray/${_state}" "${RZ_STATE_BACKUP}/${_state}"
    done
    unset _state
    info "State domain lama di-backup ke ${RZ_STATE_BACKUP}."
fi
mkdir -p /etc/xray
printf '%s\n' "$DOMAIN" > /etc/xray/domain
printf '%s\n' "$SLOWDNS_DOMAIN" > /etc/xray/slowdns-domain
printf '%s\n' "$DOMAIN_DNSTT" > /etc/xray/dnstt-domain
printf '%s\n' "$RZ_X1FT_DOMAIN" > /etc/xray/slowdns-x1ft-domain
printf '%s\n' "$RZ_NS1FT_DOMAIN" > /etc/xray/slowdns-ns1ft-domain
chmod 750 /etc/xray

# ------------------------------------------------------------------
# 8. Pasang config Xray (template -> config jadi, UUID fresh)
# ------------------------------------------------------------------
judul "Menyiapkan config Xray"

# Backup config lama SEBELUM ditimpa (22 Des 2026): Xray, HAProxy,
# Nginx, DB akun, OpenVPN — bertimestamp di /root, mode 700.
# Berlaku juga bila tidak ada akun (config custom operator selamat).
RZ_BACKUP_REINSTALL=""
if [ -f /etc/xray/config.json ] || [ -f /etc/haproxy/haproxy.cfg ] \
    || [ -f /etc/nginx/nginx.conf ] || [ -f /etc/hysteria2/config.yaml ] \
    || [ -d /etc/openvpn/server ] || [ -d /etc/openvpn/easy-rsa/pki ]; then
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
rz_salin_atomik "${REPO_DIR}/fodder/xray/xray.json" /etc/xray/config.json 600 \
    || gagal "Gagal memasang template config Xray ke /etc/xray/config.json."
sed -i "s/00000000-0000-0000-0000-000000000000/${UUID_AWAL}/g" /etc/xray/config.json
# Alias standar DNSTT: pasangan dnstt.<domain> + dnstt-<domain>
# (keputusan 30 Des 2026). Main custom dipertahankan, aliasnya
# bentuk standar satunya; inbound alias 5354.
_RZ_FIRST="${DOMAIN%%.*}"; _RZ_REST="${DOMAIN#*.}"
if [ "$DOMAIN_DNSTT" = "dnstt.${DOMAIN}" ]; then
    DOMAIN_DNSTT_ALIAS="dnstt-${_RZ_FIRST}.${_RZ_REST}"
elif [ "$DOMAIN_DNSTT" = "dnstt-${_RZ_FIRST}.${_RZ_REST}" ]; then
    DOMAIN_DNSTT_ALIAS="dnstt.${DOMAIN}"
else
    DOMAIN_DNSTT_ALIAS="dnstt.${DOMAIN}"
fi
unset _RZ_FIRST _RZ_REST
printf '%s\n' "$DOMAIN_DNSTT_ALIAS" > /etc/xray/dnstt-alias-domain
# Domain DNSTT DeemXray di inbound vless-dnstt + alias (placeholder).
sed -i "s/dnstt-alias\.invalid/${DOMAIN_DNSTT_ALIAS}/g" /etc/xray/config.json
sed -i "s/dnstt\.invalid/${DOMAIN_DNSTT}/g" /etc/xray/config.json
chmod 600 /etc/xray/config.json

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

# Verifikasi fan-out per user sesudah gabung (audit terminal).
if [ "${AKUN_LAMA:-0}" = "1" ]; then
    if ! MASALAH_FANOUT="$(rz_verifikasi_fanout /etc/xray/config.json)"; then
        printf '%s\n' "$MASALAH_FANOUT" | sed 's/^/  - /' >&2
        if [ -n "$RZ_BACKUP_REINSTALL" ] && [ -f "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" ]; then
            cp -a "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" /etc/xray/config.json
            chmod 600 /etc/xray/config.json
        fi
        gagal "Verifikasi client lama per user gagal — config lama dipulihkan, instalasi dihentikan."
    fi
    unset MASALAH_FANOUT
    ok "Verifikasi per user: semua client lama ada di semua inbound protokolnya."
    if ! SELISIH_DB="$(rz_cocok_db_config "" /etc/xray/config.json)"; then
        peringatan "Selisih database akun vs config baru:"
        printf '%s\n' "$SELISIH_DB" | sed 's/^/  - /' >&2
        catat_gagal_opsional "Selisih DB akun vs config" "Periksa daftar selisih di log instalasi; buat ulang akun yang di DB tapi tidak di config, atau hapus client tanpa DB."
    fi
    unset SELISIH_DB
fi
# Fallback Xray resmi (binary custom gagal dipasang di langkah 6):
# transport "dnstt" tidak dikenal Xray resmi, jadi inbound
# vless-dnstt dicabut dari config baru SEBELUM dites — DNSTT
# DeemXray belum aktif (sudah dicatat opsional di langkah 6),
# protokol lain tetap jalan. Fan-out di atas sengaja sebelum ini
# supaya client lama tetap terverifikasi lengkap dulu.
if [ "${RZ_XRAY_CUSTOM_OK:-0}" != "1" ]; then
    if rz_hapus_inbound /etc/xray/config.json vless-dnstt \
        && rz_hapus_inbound /etc/xray/config.json vless-dnstt-alias; then
        peringatan "Inbound vless-dnstt + alias dicabut dari config baru (Xray resmi tidak mendukung transport dnstt) — DNSTT DeemXray belum aktif, protokol lain lanjut."
    else
        peringatan "Inbound vless-dnstt/alias tidak bisa dicabut dari config baru — tes config di bawah yang menentukan."
    fi
fi
# Periksa dulu config-nya valid sebelum service dinyalakan.
# Inbound vless-dnstt listen UDP 127.0.0.1:5353 (bukan UDP 53) —
# query DNSTT diteruskan binary SlowDNS gabungan dari UDP 53, jadi
# tidak bentrok bind seperti DNSTT Xray lama yang dihapus 11 Des 2026.
if ! timeout 30 /usr/local/bin/xray run -test -config /etc/xray/config.json >/dev/null 2>&1; then
    if [ -n "$RZ_BACKUP_REINSTALL" ] && [ -f "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" ]; then
        cp -a "${RZ_BACKUP_REINSTALL}/etc/xray/config.json" /etc/xray/config.json
        gagal "Config baru tidak valid menurut 'xray run -test' — config lama dipulihkan dari ${RZ_BACKUP_REINSTALL}, instalasi dihentikan."
    fi
    gagal "Config /etc/xray/config.json tidak valid menurut 'xray run -test'."
fi
chmod 600 /etc/xray/config.json
ok "Config Xray valid (UUID awal fresh)."

# Bebaskan port UDP 53 untuk SlowDNS (dnstt-server): matikan stub
# listener systemd-resolved yang menghalangi bind ke 0.0.0.0:53.
# Audit terminal: drop-in resolved.conf.d/*.conf dicek (nilai
# efektif terakhir menang — drop-in DNSStubListener=yes dulu
# mengalahkan perbaikan di file utama), resolv.conf di-backup
# sebelum diganti symlink, dan hasilnya DIVERIFIKASI (stub lepas +
# DNS tetap jalan). Gagal = peringatan jujur + catatan, bukan "ok".
RZ_RESOLVED_OK=1
if timeout 15 systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    if [ "$(rz_resolved_stub_efektif "")" != "no" ]; then
        mkdir -p /etc/systemd/resolved.conf.d
        # zz-* diproses terakhir: menang dari drop-in operator.
        printf '[Resolve]\nDNSStubListener=no\n' \
            > /etc/systemd/resolved.conf.d/zz-roodyzain.conf
        if ! grep -q "^DNSStubListener=no" /etc/systemd/resolved.conf 2>/dev/null; then
            if grep -q "DNSStubListener" /etc/systemd/resolved.conf 2>/dev/null; then
                sed -i "s/^#\?DNSStubListener=.*/DNSStubListener=no/" /etc/systemd/resolved.conf
            else
                printf "[Resolve]\nDNSStubListener=no\n" >> /etc/systemd/resolved.conf
            fi
        fi
    fi
    if [ ! -e /etc/resolv.conf.roodyzain.bak ] && [ -e /etc/resolv.conf ]; then
        cp -a /etc/resolv.conf /etc/resolv.conf.roodyzain.bak 2>/dev/null || true
    fi
    rm -f /etc/resolv.conf
    ln -s /run/systemd/resolve/resolv.conf /etc/resolv.conf
    if ! timeout 120 systemctl restart systemd-resolved; then
        RZ_RESOLVED_OK=0
        peringatan "Restart systemd-resolved GAGAL — stub DNS mungkin masih memegang UDP 53, SlowDNS bisa gagal bind."
    fi
    # Verifikasi: tidak ada lagi listener 127.0.0.53:53 dan DNS jalan.
    if command -v ss >/dev/null 2>&1 \
        && timeout 15 ss -H -ulnp 2>/dev/null | grep -q '127\.0\.0\.53:53'; then
        RZ_RESOLVED_OK=0
        peringatan "Stub systemd-resolved masih listen 127.0.0.53:53 sesudah restart — UDP 53 belum bebas untuk SlowDNS."
    fi
    if ! timeout 10 getent hosts "$DOMAIN" >/dev/null 2>&1 \
        && ! timeout 10 getent hosts one.one.one.one >/dev/null 2>&1; then
        RZ_RESOLVED_OK=0
        peringatan "Resolusi DNS tidak jalan sesudah stub dimatikan — periksa /etc/resolv.conf (backup: /etc/resolv.conf.roodyzain.bak)."
    fi
    if [ "$RZ_RESOLVED_OK" = "1" ]; then
        ok "Stub DNS systemd-resolved dimatikan terverifikasi (port 53 bebas, DNS tetap jalan)."
    else
        catat_gagal_opsional "Stub DNS systemd-resolved" "Cek: systemctl status systemd-resolved ; ss -ulnp | grep 53 ; cat /etc/resolv.conf — betulkan, lalu jalankan ulang setup.sh."
    fi
fi
unset RZ_RESOLVED_OK

# ------------------------------------------------------------------
# 9. Pasang config HAProxy, Nginx, dan ws-stunnel (SSH lewat WebSocket)
# ------------------------------------------------------------------
judul "Menyiapkan config HAProxy, Nginx, dan SSH-WS"

# Inventarisasi config asing (audit terminal): nginx conf.d lain,
# sites-enabled lain, unit inti asing, drop-in service inti asing —
# dipindah ke backup bertimestamp + dilaporkan, bukan dibiarkan
# membentrok bind/include diam-diam.
RZ_ASING_BACKUP="/root/roodyzain-asing-$(date +%Y%m%d-%H%M%S)"
if ASING_DIPINDAH="$(rz_inventaris_asing "" "$RZ_ASING_BACKUP")" \
    && [ -n "$ASING_DIPINDAH" ]; then
    peringatan "Config asing dipindah ke ${RZ_ASING_BACKUP}:"
    printf '%s\n' "$ASING_DIPINDAH" | sed 's/^/  - /' >&2
    catat_gagal_opsional "Config asing dipindah" "Periksa ${RZ_ASING_BACKUP} — kembalikan manual yang memang masih dipakai (VPS ini khusus ROODYZAIN)."
    timeout 60 systemctl daemon-reload >/dev/null 2>&1 || true
else
    rmdir "$RZ_ASING_BACKUP" 2>/dev/null || true
    unset RZ_ASING_BACKUP
fi
unset ASING_DIPINDAH

# Mode panel: simpan blok routing panel dari config lama SEBELUM
# ditimpa template (panel_backend + acl/use_backend HAProxy,
# location /panel/ nginx). Bila apply-panel-routing.py panel ada
# di server, script itu yang memasang ulang routing sesudah
# service inti jalan (langkah 15) dan blok simpanan ini jadi
# cadangan bila script gagal; bila script tidak ada, blok simpanan
# langsung dipasang kembali di bawah sebelum validasi config.
RZ_PANEL_BLOK_DIR=""
RZ_PANEL_ROUTING_SCRIPT=""
RZ_PANEL_BLOK_ADA=0
if [ "$RZ_MODE_PANEL_AKTIF" = "1" ]; then
    RZ_PANEL_BLOK_DIR="$(mktemp -d /tmp/rz-panel-blok.XXXXXX 2>/dev/null || echo "")"
    RZ_PANEL_ROUTING_SCRIPT="$(rz_cari_apply_panel_routing)"
    if [ -n "$RZ_PANEL_BLOK_DIR" ] \
        && rz_simpan_blok_panel /etc/haproxy/haproxy.cfg \
            /etc/nginx/conf.d/xray.conf /etc/nginx/nginx.conf \
            "$RZ_PANEL_BLOK_DIR"; then
        RZ_PANEL_BLOK_ADA=1
        info "Blok routing panel lama disimpan (panel_backend/location /panel/)."
    fi
    if [ -n "$RZ_PANEL_ROUTING_SCRIPT" ]; then
        info "apply-panel-routing.py ditemukan: $RZ_PANEL_ROUTING_SCRIPT (dijalankan sesudah service inti jalan)."
    fi
fi

rz_salin_atomik "${REPO_DIR}/fodder/Haproxy/haproxy.cfg" /etc/haproxy/haproxy.cfg 644 \
    || gagal "Gagal memasang config HAProxy."
rz_salin_atomik "${REPO_DIR}/fodder/nginx/nginx.conf" /etc/nginx/nginx.conf 644 \
    || gagal "Gagal memasang config Nginx."
rz_salin_atomik "${REPO_DIR}/fodder/nginx/xray.conf" /etc/nginx/conf.d/xray.conf 644 \
    || gagal "Gagal memasang config Nginx Xray."
rz_salin_atomik "${REPO_DIR}/fodder/websocket/ws-stunnel" /usr/bin/ws-stunnel 755 \
    || gagal "Gagal memasang ws-stunnel."

# Hapus config bawaan nginx yang bentrok (default site) bila ada.
rm -f /etc/nginx/sites-enabled/default

# Mode panel tanpa apply-panel-routing.py: pasang kembali blok
# routing panel simpanan ke config template baru sekarang, supaya
# validasi config di bawah ikut memvalidasinya. Bila script panel
# ada, pemasangan ditunda ke langkah 15 (script yang berwenang;
# blok simpanan hanya cadangan bila script gagal).
if [ "$RZ_MODE_PANEL_AKTIF" = "1" ] && [ "$RZ_PANEL_BLOK_ADA" = "1" ] \
    && [ -z "$RZ_PANEL_ROUTING_SCRIPT" ]; then
    if rz_pasang_blok_panel "$RZ_PANEL_BLOK_DIR" \
        /etc/haproxy/haproxy.cfg /etc/nginx/conf.d/xray.conf; then
        ok "Routing panel lama dipertahankan (panel_backend/location /panel/)."
    else
        peringatan "Blok routing panel lama gagal dipasang kembali — routing /panel/ dicatat belum lengkap di akhir."
        catat_gagal_opsional "Routing panel (/panel/)" "Jalankan apply-panel-routing.py dari panel ROODYZAIN, atau pasang ulang routing /panel/ manual (backend panel_backend + location /panel/)."
    fi
fi

# Validasi kering config inti (audit 23 Des 2026): config rusak
# ketahuan sekarang, bukan sebagai restart gagal di langkah
# terakhir. Gagal + ada backup = config lama dipulihkan dulu.
if ! rz_validasi_config_inti /etc/haproxy/haproxy.cfg /etc/nginx/nginx.conf; then
    if [ -n "${RZ_BACKUP_REINSTALL:-}" ]; then
        [ -f "${RZ_BACKUP_REINSTALL}/etc/haproxy/haproxy.cfg" ] \
            && cp -a "${RZ_BACKUP_REINSTALL}/etc/haproxy/haproxy.cfg" /etc/haproxy/haproxy.cfg
        [ -f "${RZ_BACKUP_REINSTALL}/etc/nginx/nginx.conf" ] \
            && cp -a "${RZ_BACKUP_REINSTALL}/etc/nginx/nginx.conf" /etc/nginx/nginx.conf
        [ -f "${RZ_BACKUP_REINSTALL}/etc/nginx/conf.d/xray.conf" ] \
            && cp -a "${RZ_BACKUP_REINSTALL}/etc/nginx/conf.d/xray.conf" /etc/nginx/conf.d/xray.conf
        gagal "Config HAProxy/Nginx baru tidak valid — config lama dipulihkan dari ${RZ_BACKUP_REINSTALL}, instalasi dihentikan."
    fi
    gagal "Config HAProxy/Nginx baru tidak valid (lihat pesan di atas) — instalasi dihentikan sebelum service dinyalakan."
fi

ok "Config HAProxy, Nginx, dan ws-stunnel terpasang dan valid."

# ------------------------------------------------------------------
# 10. Unit systemd: salin dari fodder/systemd, lengkapi bila kosong
# ------------------------------------------------------------------
judul "Menyiapkan service systemd"

UNIT_DISALIN=()
if ls "${REPO_DIR}/fodder/systemd/"*.service >/dev/null 2>&1; then
    for unit in "${REPO_DIR}"/fodder/systemd/*.service; do
        rz_salin_atomik "$unit" "/etc/systemd/system/$(basename "$unit")" 644 \
            || gagal "Gagal memasang unit $(basename "$unit")."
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
if timeout 15 systemctl is-enabled ws.service >/dev/null 2>&1 || [ -f /etc/systemd/system/ws.service ]; then
    timeout 120 systemctl stop ws.service >/dev/null 2>&1 || true
    timeout 60 systemctl disable ws.service >/dev/null 2>&1 || true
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

timeout 60 systemctl daemon-reload
ok "Unit systemd siap: ${UNIT_DISALIN[*]}"

# ------------------------------------------------------------------
# 11. Dropbear (109/143), SSH (22), dan OpenVPN (1194)
# ------------------------------------------------------------------
judul "Menyiapkan Dropbear, SSH, dan OpenVPN"

# --- Dropbear ---
# Port internal lama ditangkap sebelum ditimpa (audit 26 Des 2026):
# install ulang di VPS yang SlowDNS-nya sudah jalan, Dropbear ada
# di 127.0.0.1:2223 dan sslh memegang 2222. Template fodder
# mengembalikan Dropbear ke 2222, lalu restart di langkah 15
# bentrok bind dengan sslh yang masih jalan — Dropbear mati dan
# hanya selamat bila installer SlowDNS langkah 15b berhasil
# memindahkannya lagi. Pertahankan 2223 sejak awal.
RZ_DROPBEAR_2223=0
if [ -f /etc/default/dropbear ] \
    && grep -q '127\.0\.0\.1:2223' /etc/default/dropbear 2>/dev/null; then
    RZ_DROPBEAR_2223=1
fi
# Utamakan file fodder (sumber kebenaran); bila tidak ada, tulis inline.
if [ -f "${REPO_DIR}/fodder/dropbear/dropbear" ]; then
    rz_salin_atomik "${REPO_DIR}/fodder/dropbear/dropbear" /etc/default/dropbear 644 \
        || gagal "Gagal memasang config Dropbear."
elif [ -f /etc/default/dropbear ]; then
    cat > /etc/default/dropbear <<'EOF'
NO_START=0
DROPBEAR_PORT=109
DROPBEAR_EXTRA_ARGS="-b /etc/dropbear/banner -W 32768 -w -g -K 60 -I 300 -p 143 -p 222 -p 444 -p 2082 -p 2086 -p 2095 -p 8443 -p 127.0.0.1:2222"
DROPBEAR_BANNER="/etc/dropbear/banner"
DROPBEAR_RECEIVE_WINDOW=65536
EOF
fi
if [ "$RZ_DROPBEAR_2223" = "1" ] && [ -f /etc/default/dropbear ]; then
    sed -i 's/-p 127\.0\.0\.1:2222/-p 127.0.0.1:2223/g' /etc/default/dropbear
    info "Dropbear internal dipertahankan di 127.0.0.1:2223 (sslh memegang 2222)."
fi
unset RZ_DROPBEAR_2223
# Dropbear menolak user yang shell-nya tidak terdaftar di /etc/shells.
# Akun SSH ROODYZAIN memakai /usr/sbin/nologin (tanpa shell interaktif,
# hanya untuk tunneling) — daftarkan supaya Dropbear menerimanya, sama
# seperti OpenSSH. Tanpa ini login Dropbear selalu "Permission denied".
if ! grep -qx "/usr/sbin/nologin" /etc/shells 2>/dev/null; then
    echo "/usr/sbin/nologin" >> /etc/shells
fi
# Banner SSH: custom yang sudah ada (editbannerssh) dipertahankan
# saat reinstall, fodder hanya untuk fresh/banner kosong.
if [ -s /etc/dropbear/banner ]; then
    ok "Banner SSH custom dipertahankan (tidak ditimpa fodder)."
elif [ -f "${REPO_DIR}/fodder/examples/banner" ]; then
    mkdir -p /etc/dropbear
    rz_salin_atomik "${REPO_DIR}/fodder/examples/banner" /etc/dropbear/banner 644 || true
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
# sshd_config aman (audit 23 Des 2026): Port 22 + Banner disisipkan
# sebelum blok Match pertama, tidak dobel dengan sshd_config.d,
# divalidasi sshd -t dulu — gagal validasi = file asli utuh, SSH
# operator tidak mati gara-gara installer. Dulu append di akhir
# file: di config ber-Match, Port jatuh ke dalam Match dan sshd
# menolak seluruh config saat restart.
if [ -f /etc/ssh/sshd_config ]; then
    if rz_sshd_config_aman /etc/ssh/sshd_config /etc/dropbear/banner; then
        if [ "${RZ_SSHD_BERUBAH:-0}" = "1" ]; then
            ok "sshd_config: Port 22 + Banner ROODYZAIN ditambah (valid, backup /etc/ssh/sshd_config.roodyzain.bak)."
            timeout 60 systemctl reload ssh >/dev/null 2>&1 \
                || timeout 60 systemctl reload sshd >/dev/null 2>&1 || true
        else
            ok "sshd_config sudah berisi Port 22 + Banner — tidak diubah."
        fi
    else
        peringatan "sshd_config tidak lolos validasi sshd -t — file asli dipertahankan utuh, Port 22/Banner tidak ditambah. Periksa manual: sshd -t"
        catat_gagal_opsional "Port 22/Banner sshd_config" "Betulkan /etc/ssh/sshd_config sampai sshd -t lolos, lalu jalankan ulang setup.sh."
    fi
else
    peringatan "/etc/ssh/sshd_config tidak ada — SSH port 22 mungkin tidak jalan. Cek paket openssh-server."
    catat_gagal_opsional "SSH (sshd_config)" "Pasang openssh-server, lalu jalankan ulang setup.sh."
fi
# Verifikasi sshd EFEKTIF (audit terminal): sshd -T, bukan sekadar
# isi file — drop-in/Match bisa mengubah hasil akhirnya.
if [ -f /etc/ssh/sshd_config ]; then
    if MASALAH_SSHD="$(rz_sshd_efektif)"; then
        ok "sshd efektif terverifikasi: port 22 + password authentication aktif."
    else
        peringatan "sshd efektif bermasalah:"
        printf '%s\n' "$MASALAH_SSHD" | sed 's/^/  - /' >&2
        catat_gagal_opsional "sshd efektif (port/password)" "Cek: sshd -T | grep -E '^(port|passwordauthentication)' — betulkan sshd_config/drop-in, lalu jalankan ulang setup.sh."
    fi
    unset MASALAH_SSHD
fi

# --- OpenVPN ---
# Best-effort (audit fresh 23 Des 2026): gen-dh di 1 CPU lambat bisa
# lewat timeout 600, easy-rsa layout beda, atau /dev/net/tun tidak
# ada (VPS container/NAT) — dulu semua itu membunuh instalasi total
# padahal Xray/panel/SSH sudah siap. Gagal OpenVPN = catatan
# opsional, instalasi utama lanjut.
OPENVPN_SIAP=false
RZ_OPENVPN_PKI_LAMA=0
if [ -e /dev/net/tun ] && rz_openvpn_pki_valid ""; then
    # PKI lama valid: PERTAHANKAN (audit terminal) — dulu dibuat
    # ulang tiap reinstall dan semua config client OpenVPN lama
    # mati. Hanya server.conf + salinan cert disegarkan.
    RZ_OPENVPN_PKI_LAMA=1
    mkdir -p /etc/openvpn/server
    cp /etc/openvpn/easy-rsa/pki/ca.crt /etc/openvpn/server/ca.crt 2>/dev/null || true
    cp /etc/openvpn/easy-rsa/pki/issued/server.crt /etc/openvpn/server/server.crt 2>/dev/null || true
    cp /etc/openvpn/easy-rsa/pki/private/server.key /etc/openvpn/server/server.key 2>/dev/null || true
    cp /etc/openvpn/easy-rsa/pki/dh.pem /etc/openvpn/server/dh.pem 2>/dev/null || true
    cp /etc/openvpn/ta.key /etc/openvpn/server/ta.key 2>/dev/null || true
    chmod 600 /etc/openvpn/server/server.key /etc/openvpn/server/ta.key 2>/dev/null || true
    if [ -f "${REPO_DIR}/fodder/openvpn/server.conf" ]; then
        cp "${REPO_DIR}/fodder/openvpn/server.conf" /etc/openvpn/server/server.conf
    fi
    OPENVPN_SIAP=true
    ok "PKI OpenVPN lama masih valid — dipertahankan, config client lama tetap berlaku."
fi
# Backup PKI lama SEBELUM rm -rf easy-rsa (audit 23 Des 2026): dulu
# PKI lama langsung dihapus, lalu bila pembuatan PKI baru gagal di
# tengah (gen-dh timeout dll) tidak ada yang bisa dipulihkan —
# config client lama mati dan server setengah jadi. Backup gagal =
# PKI lama tidak disentuh sama sekali.
RZ_OPENVPN_BACKUP=""
RZ_OPENVPN_BACKUP_GAGAL=0
if [ -e /dev/net/tun ] && [ "$RZ_OPENVPN_PKI_LAMA" != "1" ]; then
    RZ_OPENVPN_BACKUP="$(mktemp -d /root/roodyzain-openvpn-backup.XXXXXX 2>/dev/null || true)"
    if [ -z "$RZ_OPENVPN_BACKUP" ] \
        || ! rz_openvpn_backup "" "$RZ_OPENVPN_BACKUP"; then
        RZ_OPENVPN_BACKUP_GAGAL=1
    fi
fi
if [ "$RZ_OPENVPN_PKI_LAMA" = "1" ]; then
    : # PKI lama dipertahankan di atas, tidak dibuat ulang.
elif [ ! -e /dev/net/tun ]; then
    peringatan "/dev/net/tun tidak ada — OpenVPN dilewati (VPS container/NAT tanpa TUN)."
    catat_gagal_opsional "OpenVPN" "Aktifkan TUN di panel provider VPS, lalu jalankan ulang setup.sh."
elif [ "$RZ_OPENVPN_BACKUP_GAGAL" = "1" ]; then
    peringatan "Backup PKI OpenVPN lama gagal — PKI lama tidak disentuh, pembuatan PKI baru dilewati."
    catat_gagal_opsional "OpenVPN" "Periksa ruang disk /root, lalu jalankan ulang setup.sh."
    [ -f /etc/openvpn/server/server.conf ] && OPENVPN_SIAP=true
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
    timeout 300 ./easyrsa init-pki >/dev/null 2>&1 || exit 1
    timeout 300 ./easyrsa build-ca nopass >/dev/null 2>&1 || exit 1
    # build-server-full TIDAK mendukung EASYRSA_REQ_CN eksternal (error:
    # "does not support setting an external commonName") — lepas dulu
    # supaya CN server diambil dari argumen ("server"). Tanpa ini,
    # instalasi gagal diam-diam di Debian 12 (easy-rsa 3.1.0) karena
    # output dibuang ke /dev/null dan set -e menghentikan script.
    unset EASYRSA_REQ_CN
    timeout 300 ./easyrsa build-server-full server nopass >/dev/null 2>&1 || exit 1
    info "Membuat parameter Diffie-Hellman (bisa 1-2 menit, mohon tunggu)..."
    timeout 600 ./easyrsa gen-dh >/dev/null 2>&1 || exit 1
    timeout 60 openvpn --genkey secret /etc/openvpn/ta.key || exit 1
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
    if [ -n "$RZ_OPENVPN_BACKUP" ] && [ -f "${RZ_OPENVPN_BACKUP}/.rz-openvpn-ada" ]; then
        info "PKI OpenVPN lama di-backup di ${RZ_OPENVPN_BACKUP} (mode 700)."
    elif [ -n "$RZ_OPENVPN_BACKUP" ]; then
        rm -rf "$RZ_OPENVPN_BACKUP"
    fi
else
    cd "$REPO_DIR" || true
    # Gagal di tengah: pulihkan PKI/server/ta.key lama persis, supaya
    # config client lama tetap berlaku dan service lama jalan lagi.
    if [ -n "$RZ_OPENVPN_BACKUP" ] \
        && rz_openvpn_restore "" "$RZ_OPENVPN_BACKUP"; then
        peringatan "Pembuatan PKI OpenVPN baru gagal — PKI lama DIPULIHKAN dari ${RZ_OPENVPN_BACKUP}, config client lama tetap berlaku."
        catat_gagal_opsional "PKI OpenVPN baru" "PKI lama dipulihkan dan tetap dipakai. Cek easy-rsa/OpenVPN, lalu jalankan ulang setup.sh untuk membuat PKI baru."
        [ -f /etc/openvpn/server/server.conf ] && OPENVPN_SIAP=true
    else
        peringatan "OpenVPN gagal disiapkan — dilewati, instalasi utama lanjut."
        catat_gagal_opsional "OpenVPN" "Cek easy-rsa/OpenVPN, lalu jalankan ulang setup.sh."
    fi
fi
unset RZ_OPENVPN_BACKUP RZ_OPENVPN_BACKUP_GAGAL RZ_OPENVPN_PKI_LAMA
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
timeout 60 sysctl --system >/dev/null 2>&1 || { peringatan "sysctl --system gagal/timeout — buffer UDP/IP forwarding mungkin belum diterapkan, cek: sysctl net.core.rmem_max net.ipv4.ip_forward"; catat_gagal_opsional "Sysctl (buffer UDP/IP forwarding)" "Jalankan: sysctl --system — periksa file /etc/sysctl.d/*roodyzain* yang error, lalu jalankan ulang setup.sh."; }

# Buka port yang dipakai ROODYZAIN (tambah bila belum ada), lalu simpan
# supaya aturan bertahan setelah reboot.
RZ_IPTABLES_GAGAL=0
tambah_aturan() { # tambah_aturan <proto> <port>
    local proto="$1" port="$2"
    if ! timeout 15 iptables -w 5 -C INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null; then
        # Best-effort (audit fresh 23 Des 2026): VPS container tanpa
        # CAP_NET_ADMIN iptables-nya menolak — dulu set -e membunuh
        # instalasi di sini padahal port bisa saja sudah terbuka
        # dari firewall provider. Peringatkan sekali, lanjut.
        if ! timeout 15 iptables -w 5 -I INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null; then
            if [ "$RZ_IPTABLES_GAGAL" = "0" ]; then
                RZ_IPTABLES_GAGAL=1
                peringatan "iptables menolak aturan (VPS container?) — buka port 22/80/443/8080/53/1194 manual di firewall provider bila belum terbuka."
                catat_gagal_opsional "Aturan iptables" "Buka port ROODYZAIN di firewall/security group provider."
            fi
        fi
    fi
}
# Semua port publik template (audit terminal): dulu tcp1194
# (OpenVPN TCP) dan port Dropbear 222/444/2082/2086/2095/8443
# tidak dibuka.
for p in 22 80 443 8080 109 143 222 444 2082 2086 2095 8443 1194; do
    tambah_aturan tcp "$p"
done
tambah_aturan tcp 53
tambah_aturan udp 53
tambah_aturan udp 443
tambah_aturan udp 1194
for p in 7100 7200 7300 7400 7500 7600 36712; do tambah_aturan udp "$p"; done
# ufw/firewalld aktif menimpa aturan iptables manual di reboot
# berikutnya — deteksi + peringatkan dengan perintah pastinya.
if command -v ufw >/dev/null 2>&1 \
    && timeout 15 ufw status 2>/dev/null | grep -qi '^Status: active'; then
    peringatan "ufw AKTIF — aturan iptables manual bisa tertimpa ufw. Buka port ROODYZAIN di ufw juga."
    catat_gagal_opsional "ufw aktif" "Jalankan: ufw allow 22,80,443,8080,109,143,222,444,2082,2086,2095,8443,1194/tcp ; ufw allow 53,443,1194,7100,7200,7300,7400,7500,7600,36712/udp"
fi
if timeout 15 systemctl is-active --quiet firewalld 2>/dev/null; then
    peringatan "firewalld AKTIF — aturan iptables manual bisa tertimpa firewalld. Buka port ROODYZAIN di firewalld juga."
    catat_gagal_opsional "firewalld aktif" "Jalankan: firewall-cmd --permanent --add-port={22,80,443,8080,109,143,222,444,2082,2086,2095,8443,1194}/tcp --add-port={53,443,1194,7100,7200,7300,7400,7500,7600,36712}/udp ; firewall-cmd --reload"
fi
# Port 7100-7600 untuk UDP Custom / BadVPN (dipasang di langkah 12b).
if ! timeout 60 netfilter-persistent save >/dev/null 2>&1; then
    peringatan "netfilter-persistent save GAGAL — aturan iptables belum tentu bertahan sesudah reboot."
    catat_gagal_opsional "Simpan aturan iptables" "Jalankan: netfilter-persistent save — periksa errornya, lalu jalankan ulang setup.sh."
fi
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
if ! rz_binary_sehat /usr/bin/udp-custom udp-custom; then
    [ -x /usr/bin/udp-custom ] \
        && peringatan "Binary udp-custom ada tapi SHA tidak cocok (korup/versi lain) — diunduh ulang."
    _UDP_TMP="$(mktemp /tmp/rz-udp-custom.XXXXXX)"
    if curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 120 -o "$_UDP_TMP" "$UDP_CUSTOM_URL" 2>/dev/null \
        && [ "$(sha256sum "$_UDP_TMP" 2>/dev/null | awk '{print $1}')" = "$UDP_CUSTOM_SHA256" ]; then
        install -m 755 "$_UDP_TMP" /usr/bin/udp-custom
        ok "udp-custom terpasang."
    else
        peringatan "udp-custom gagal diunduh/diverifikasi (checksum mungkin berubah) — service udp-custom dilewati."
        catat_gagal_opsional "UDP Custom (UDP HC)" "Jalankan ulang setup.sh untuk unduh ulang; bila checksum upstream berubah, perbarui UDP_CUSTOM_SHA256 di setup.sh dulu."
    fi
    rm -f "$_UDP_TMP"
    unset _UDP_TMP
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
    _BADVPN_SRC="$(mktemp -d /tmp/rz-badvpn-src.XXXXXX)"
    if apt install -y git cmake build-essential >/dev/null 2>&1 \
        && timeout 120 git clone --depth 1 https://github.com/ambrop72/badvpn "${_BADVPN_SRC}/src" >/dev/null 2>&1 \
        && mkdir -p "${_BADVPN_SRC}/src/build" && cd "${_BADVPN_SRC}/src/build" \
        && timeout 300 cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 >/dev/null 2>&1 \
        && timeout 600 make -j"$(nproc)" badvpn-udpgw >/dev/null 2>&1 \
        && install -m 755 "$(find . -name badvpn-udpgw -type f | head -1)" /usr/bin/badvpn-udpgw; then
        ok "badvpn-udpgw terpasang (build dari source)."
    else
        peringatan "Build badvpn-udpgw gagal — service BadVPN dilewati."
        catat_gagal_opsional "BadVPN (badvpn-udpgw)" "Jalankan ulang: RZ_INSTALL_BADVPN=1 bash setup.sh"
    fi
    cd "$REPO_DIR" || true
    rm -rf "$_BADVPN_SRC"
    unset _BADVPN_SRC
fi
# BadVPN tidak diminta = TIDAK dicatat (audit terminal): catatan
# "belum dipasang" di setiap instalasi membuat ringkasan selalu
# belum lengkap padahal pemilik memang tidak memintanya. Catatan
# hanya bila RZ_INSTALL_BADVPN=1 diminta tapi build gagal (sudah
# dicatat di blok build di atas) atau binary terpasang tapi
# service-nya mati (verifikasi akhir).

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
    if ! rz_binary_sehat /usr/local/bin/hysteria hysteria; then
        [ -x /usr/local/bin/hysteria ] \
            && peringatan "Binary hysteria ada tapi korup (tes version gagal) — diunduh ulang."
        _HY_TMP="$(mktemp /tmp/rz-hysteria.XXXXXX)"
        if curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 180 -o "$_HY_TMP" "$HYSTERIA_URL" 2>/dev/null \
            && [ "$(stat -c %s "$_HY_TMP" 2>/dev/null)" = "$HYSTERIA_SIZE" ] \
            && [ "$(sha256sum "$_HY_TMP" 2>/dev/null | awk '{print $1}')" = "$HYSTERIA_SHA256" ]; then
            install -m 755 "$_HY_TMP" /usr/local/bin/hysteria
            ok "hysteria terpasang (v2.14.0)."
        else
            peringatan "hysteria gagal diunduh/diverifikasi — Hysteria2 dilewati."
            catat_gagal_opsional "Hysteria2" "Jalankan ulang setup.sh untuk unduh ulang; bila checksum upstream berubah, perbarui HYSTERIA_SHA256 di setup.sh dulu."
        fi
        rm -f "$_HY_TMP"
        unset _HY_TMP
    fi
    if rz_binary_sehat /usr/local/bin/hysteria hysteria; then
        mkdir -p /etc/hysteria2
        rz_segarkan_cert_hysteria /etc/haproxy/roodyzain.pem /etc/hysteria2 || true
        if [ -s /etc/hysteria2/fullchain.cer ] && [ -s /etc/hysteria2/key.pem ]; then
            # Install ulang: config lama DIPERTAHANKAN (audit
            # 23 Des 2026) — dulu template menimpa config.yaml dan
            # semua password akun Hysteria2 pembeli + password
            # default yang sudah diganti hilang, balik hysteria123.
            # Template hanya untuk instalasi fresh. Config lama yang
            # tidak bisa dibaca YAML-nya dibiarkan utuh, tidak ditimpa.
            if [ -s /etc/hysteria2/config.yaml ]; then
                if _HY_USER="$(rz_hysteria_preserve_config /etc/hysteria2/config.yaml "$DOMAIN")"; then
                    ok "Config Hysteria2 lama dipertahankan (${_HY_USER} user/password selamat, cert + domain disegarkan)."
                else
                    peringatan "Config Hysteria2 lama tidak bisa dibaca YAML-nya — dibiarkan utuh (password tidak ditimpa), periksa manual /etc/hysteria2/config.yaml."
                    catat_gagal_opsional "Config Hysteria2" "Perbaiki YAML /etc/hysteria2/config.yaml, lalu jalankan ulang setup.sh."
                fi
                unset _HY_USER
                chmod 600 /etc/hysteria2/config.yaml 2>/dev/null || true
            elif [ -f "${REPO_DIR}/fodder/hysteria2/config.yaml" ]; then
                rz_salin_atomik "${REPO_DIR}/fodder/hysteria2/config.yaml" /etc/hysteria2/config.yaml 600 || true
                sed -i "s/__RZ_DOMAIN__/${DOMAIN}/g" /etc/hysteria2/config.yaml 2>/dev/null || true
                # Password bawaan publik template dirotasi acak SEBELUM
                # service start (audit 26 Des 2026) — dulu baru
                # dirotasi fix --auto cron 5 menit, jadi UDP 443 sempat
                # terbuka dengan hysteria/hysteria123 yang diketahui
                # publik dari repo. User awal bukan akun jualan.
                _HY_PASS_ACAK="$(head -c 18 /dev/urandom 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \n')"
                if [ -n "$_HY_PASS_ACAK" ]; then
                    sed -i -E "s/^([[:space:]]*hysteria:[[:space:]]*)hysteria123[[:space:]]*$/\1${_HY_PASS_ACAK}/" \
                        /etc/hysteria2/config.yaml 2>/dev/null || true
                fi
                unset _HY_PASS_ACAK
                chmod 600 /etc/hysteria2/config.yaml 2>/dev/null || true
            fi
            if [ -f "${REPO_DIR}/fodder/hysteria2/hysteria2.service" ]; then
                rz_salin_atomik "${REPO_DIR}/fodder/hysteria2/hysteria2.service" /etc/systemd/system/hysteria2.service 644 || true
            fi
            # Listen EFEKTIF dari config (install ulang bisa custom).
            RZ_HY_LISTEN="$(grep -E '^[[:space:]]*listen:' /etc/hysteria2/config.yaml 2>/dev/null | head -n 1 | grep -oE '[0-9]+' | tail -n 1 || true)"
            case "${RZ_HY_LISTEN:-}" in ''|*[!0-9]*) RZ_HY_LISTEN=443 ;; esac
            tambah_aturan udp "$RZ_HY_LISTEN"
            timeout 60 netfilter-persistent save >/dev/null 2>&1 \
                || catat_gagal_opsional "Simpan aturan iptables" "Jalankan: netfilter-persistent save — periksa errornya, lalu jalankan ulang setup.sh."
            timeout 60 systemctl daemon-reload >/dev/null 2>&1 || true
            if timeout 60 systemctl enable hysteria2 >/dev/null 2>&1 && timeout 120 systemctl restart hysteria2 >/dev/null 2>&1; then
                HYSTERIA_SIAP=true
                ok "Hysteria2 jalan (UDP ${RZ_HY_LISTEN})."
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
# 13. Pasang script project/ ke /usr/bin (menu, addssh, dsb.)
# ------------------------------------------------------------------
judul "Memasang script project ke /usr/bin"

# Sama seperti yang dilakukan menu.sh — disalin ATOMIK (tmp+mv,
# audit terminal) dari folder repo lokal, bukan diunduh internet.
JUMLAH=0
JUMLAH_LEWAT_PANEL=0
GAGAL_SALIN=()
for berkas in "${REPO_DIR}"/project/*; do
    [ -f "$berkas" ] || continue
    # Mode panel: 8 file menu terminal tidak dikembalikan.
    if [ "$RZ_MODE_PANEL_AKTIF" = "1" ] && rz_file_menu "$(basename "$berkas")"; then
        JUMLAH_LEWAT_PANEL=$((JUMLAH_LEWAT_PANEL + 1))
        continue
    fi
    if rz_salin_atomik "$berkas" "/usr/bin/$(basename "$berkas")"; then
        JUMLAH=$((JUMLAH + 1))
    else
        GAGAL_SALIN+=("$(basename "$berkas")")
    fi
done
if [ "$RZ_MODE_PANEL_AKTIF" = "1" ]; then
    # Menu terminal sisa era terminal juga dibuang: keadaan akhir
    # mode panel memang tanpa menu (sama seperti sesudah panel
    # memasang), bukan sekadar tidak disalin ulang.
    for _menu_file in $RZ_MENU_FILES; do
        rm -f "/usr/bin/${_menu_file}"
    done
    unset _menu_file
    info "Mode panel: ${JUMLAH_LEWAT_PANEL} file menu terminal dilewati + sisa menu di /usr/bin dibuang."
fi
unset JUMLAH_LEWAT_PANEL
if [ "${#GAGAL_SALIN[@]}" -gt 0 ]; then
    gagal "Gagal memasang script project: ${GAGAL_SALIN[*]} — periksa ruang disk /usr/bin, lalu jalankan ulang setup.sh."
fi
unset GAGAL_SALIN
# Verifikasi /usr/bin/menu benar-benar terpasang + bisa jalan.
# Mode panel: menu memang tidak ada; yang diverifikasi rzlib.
if [ "$RZ_MODE_PANEL_AKTIF" = "1" ]; then
    if [ ! -s /usr/bin/rzlib ] || ! bash -n /usr/bin/rzlib 2>/dev/null; then
        gagal "Verifikasi gagal: /usr/bin/rzlib tidak terpasang dengan benar (mode panel)."
    fi
    ok "${JUMLAH} script project terpasang di /usr/bin (mode panel, tanpa menu; rzlib terverifikasi)."
else
    if [ ! -x /usr/bin/menu ] || [ ! -s /usr/bin/rzlib ] \
        || ! bash -n /usr/bin/menu 2>/dev/null; then
        gagal "Verifikasi gagal: /usr/bin/menu atau /usr/bin/rzlib tidak terpasang dengan benar."
    fi
    ok "${JUMLAH} script project terpasang di /usr/bin (menu terverifikasi)."
fi

# ------------------------------------------------------------------
# 14. Cron: exp, autokill, logclear, backup, renew sertifikat
# ------------------------------------------------------------------
judul "Menyiapkan cron"

# Cron dipasang SESUDAH project disalin (audit terminal) dan semua
# job mengecek install-lock: exp/autokill/limitip/acme (juga
# fix/logclear/backup) tidak jalan di tengah instalasi.

cat > /etc/cron.d/.rz-roodyzain.tmp <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# Hapus akun yang sudah expired — tiap 5 menit.
*/5 * * * * root flock -n /var/lock/roodyzain-install.lock flock -n /var/lock/rz-exp.lock /usr/bin/exp >/dev/null 2>&1
# Tegakkan batas sesi SSH per user (limitipssh.db) + putuskan sesi akun
# terkunci — tiap 5 menit. Ringan: hanya hitung sesi lalu kill berlebih.
*/5 * * * * root flock -n /var/lock/roodyzain-install.lock flock -n /var/lock/rz-autokill.lock /usr/bin/autokill >/dev/null 2>&1
# Periksa service, perbaiki yang OFF, notifikasi Telegram bila ada perubahan — tiap 5 menit.
*/5 * * * * root flock -n /var/lock/roodyzain-install.lock flock -n /var/lock/rz-fix.lock /usr/bin/fix --auto >/dev/null 2>&1
# Pantau jumlah IP per user Xray (jendela 10 menit, tahan mode pesawat),
# notifikasi Telegram + kunci otomatis bila lebih batas — tiap 5 menit.
*/5 * * * * root flock -n /var/lock/roodyzain-install.lock flock -n /var/lock/rz-limitip.lock /usr/bin/limitip scan >/dev/null 2>&1
# Buang baris log Xray yang lebih tua dari 24 jam (log selalu berisi
# 24 jam terakhir saja) — tiap jam.
7 * * * * root flock -n /var/lock/roodyzain-install.lock flock -n /var/lock/rz-logclear.lock /usr/bin/logclear --auto >/dev/null 2>&1
# Backup database akun — tiap Minggu jam 03:00.
0 3 * * 0 root flock -n /var/lock/roodyzain-install.lock flock -n /var/lock/rz-backup.lock /usr/bin/backup backup >/dev/null 2>&1
# Kirim backup terbaru ke Telegram — tiap Minggu jam 03:30
# (setelah backup lokal 03:00). Dilewati bila Telegram belum
# dikonfigurasi; backup lokal tetap ada.
30 3 * * 0 root flock -n /var/lock/roodyzain-install.lock flock -n /var/lock/rz-backup.lock /usr/bin/backup send-telegram >/dev/null 2>&1
# Perbarui sertifikat acme.sh, gabung ulang .pem, reload HAProxy — tiap hari jam 01:00.
0 1 * * * root flock -n /var/lock/roodyzain-install.lock bash -c 'timeout 600 /root/.acme.sh/acme.sh --cron --home /root/.acme.sh >/dev/null 2>&1; timeout 120 systemctl start haproxy nginx >/dev/null 2>&1; dom=$(head -n 1 /etc/xray/domain 2>/dev/null); [ -n "$dom" ] || dom=""; dom2=$(head -n 1 /etc/xray/domain2 2>/dev/null); tmp=$(mktemp /etc/haproxy/.rz-pem.XXXXXX) && cat /etc/haproxy/roodyzain.crt /etc/haproxy/roodyzain.key > "$tmp" && chmod 600 "$tmp" && openssl x509 -in "$tmp" -noout -checkend 86400 >/dev/null 2>&1 && openssl x509 -in "$tmp" -noout -checkhost "$dom" 2>/dev/null | grep -q "does match certificate" && { [ -z "$dom2" ] || openssl x509 -in "$tmp" -noout -checkhost "$dom2" 2>/dev/null | grep -q "does match certificate"; } && [ -n "$(openssl x509 -in "$tmp" -pubkey -noout 2>/dev/null)" ] && [ "$(openssl x509 -in "$tmp" -pubkey -noout 2>/dev/null)" = "$(openssl pkey -in "$tmp" -pubout 2>/dev/null)" ] && mv -f "$tmp" /etc/haproxy/roodyzain.pem && { if [ -d /etc/hysteria2 ]; then tc=$(mktemp /etc/hysteria2/.rz-cer.XXXXXX); tk=$(mktemp /etc/hysteria2/.rz-key.XXXXXX); awk -v c="$tc" -v k="$tk" '\''/-----BEGIN CERTIFICATE-----/{f=c} /-----BEGIN .*PRIVATE KEY-----/{f=k} f{print > f}'\'' /etc/haproxy/roodyzain.pem; chmod 644 "$tc"; chmod 600 "$tk"; mv -f "$tc" /etc/hysteria2/fullchain.cer; mv -f "$tk" /etc/hysteria2/key.pem; timeout 120 systemctl restart hysteria2 >/dev/null 2>&1 || true; fi; timeout 120 systemctl reload haproxy >/dev/null 2>&1 || timeout 120 systemctl restart haproxy >/dev/null 2>&1 || true; } || { rm -f "$tmp"; echo "renew cert: pem baru tidak lolos validasi checkend/checkhost/pubkey - pem lama dipertahankan, HAProxy tidak di-reload" >&2; }'
EOF
chmod 644 /etc/cron.d/.rz-roodyzain.tmp
mv -f /etc/cron.d/.rz-roodyzain.tmp /etc/cron.d/roodyzain
timeout 60 systemctl enable cron >/dev/null 2>&1 || true
timeout 120 systemctl restart cron >/dev/null 2>&1 || true
ok "Cron /etc/cron.d/roodyzain terpasang."

# ------------------------------------------------------------------
# 14b. Menu otomatis saat login SSH (auto-menu)
# ------------------------------------------------------------------
judul "Mengaktifkan menu otomatis saat login SSH"

if [ "$RZ_MODE_PANEL_AKTIF" = "1" ]; then
    # Mode panel: auto-menu tidak dikembalikan; hook lama dibuang
    # supaya login SSH tidak membuka menu yang memang tidak ada.
    if rz_hapus_auto_menu "$HOME/.bashrc"; then
        ok "Mode panel: auto-menu tidak dipasang (hook lama di $HOME/.bashrc dibuang bila ada)."
    else
        peringatan "Mode panel: hook auto-menu lama di $HOME/.bashrc gagal dibuang — hapus blok 'ROODYZAIN auto-menu' manual."
        catat_gagal_opsional "Auto-menu lama (mode panel)" "Hapus blok '# ROODYZAIN auto-menu' dari $HOME/.bashrc manual."
    fi
else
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
fi

# ------------------------------------------------------------------
# 15. Nyalakan semua service — semua dicoba, verifikasi akhir menentukan
# ------------------------------------------------------------------
judul "Menyalakan service"

# nginx WAJIB restart sebelum HAProxy: nginx yang jalan dari config
# bawaan paket (post-hook acme menyalakannya lagi) masih memegang
# port 80, HAProxy gagal bind "Address already in use" (tes fresh
# panel noob 22 Des 2026). Config nginx baru hanya listen loopback.
timeout 120 systemctl stop haproxy nginx >/dev/null 2>&1 || true

LAYANAN_INTI=(
    "xray.service"
    "nginx.service"
    "haproxy.service"
    "dropbear.service"
    "ssh.service"
    "ws-stunnel.service"
)
LAYANAN=("${LAYANAN_INTI[@]}")
if [ "${OPENVPN_SIAP:-false}" = true ]; then
    LAYANAN+=("openvpn-server@server.service")
fi

# Semua service DICOBA dinyalakan (audit 23 Des 2026): dulu gagal di
# satu service inti langsung menghentikan instalasi dan service
# sisanya (termasuk SSH/Dropbear) tidak pernah dinyalakan. Sekarang
# kegagalan dikumpulkan, service lain + opsional tetap dinyalakan,
# dan verifikasi akhir is-active yang menentukan hasil instalasi.
RZ_LAYANAN_GAGAL=()
for svc in "${LAYANAN[@]}"; do
    echo -ne "Menyalakan ${svc}...\r"
    if ! timeout 60 systemctl enable "$svc" >/dev/null 2>&1; then
        if [ "$svc" = "openvpn-server@server.service" ]; then
            peringatan "OpenVPN gagal enable — dilewati."
            catat_gagal_opsional "OpenVPN" "Aktifkan TUN di panel provider, lalu jalankan ulang setup.sh."
        else
            peringatan "systemctl enable ${svc} gagal — lanjut menyalakan service lain."
            RZ_LAYANAN_GAGAL+=("$svc")
        fi
        continue
    fi
    if ! timeout 120 systemctl restart "$svc" >/dev/null 2>&1; then
        if [ "$svc" = "openvpn-server@server.service" ]; then
            peringatan "OpenVPN gagal start — dilewati."
            catat_gagal_opsional "OpenVPN" "Cek: journalctl -u openvpn-server@server -n 50 ; pastikan /dev/net/tun ada, lalu jalankan ulang setup.sh."
        else
            peringatan "systemctl restart ${svc} gagal — lanjut menyalakan service lain."
            RZ_LAYANAN_GAGAL+=("$svc")
        fi
    fi
done
echo ""

# fail2ban: pasang aturan ROODYZAIN (sshd + dropbear) bila ada di repo,
# lalu nyalakan. Best-effort, bukan penentu sukses instalasi.
# Tanpa jail.local ini, fail2ban hanya melindungi sshd (bawaan Ubuntu)
# dan Dropbear (port 109, 143, 222, 444, 2082, 2086, 2095, 8443)
# tidak diblokir saat brute-force password.
if [ -f "${REPO_DIR}/fodder/fail2ban/jail.local" ]; then
    mkdir -p /etc/fail2ban
    if rz_salin_atomik "${REPO_DIR}/fodder/fail2ban/jail.local" /etc/fail2ban/jail.local 644; then
        ok "Aturan fail2ban (sshd + dropbear) terpasang."
    else
        peringatan "Aturan fail2ban gagal dipasang — jail lama/bawaan yang berlaku."
        catat_gagal_opsional "Aturan fail2ban" "Periksa /etc/fail2ban/jail.local, lalu jalankan ulang setup.sh."
    fi
fi
timeout 60 systemctl enable fail2ban >/dev/null 2>&1 || true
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
    timeout 60 systemctl daemon-reload >/dev/null 2>&1 || true
    timeout 60 systemctl enable udp-custom.service >/dev/null 2>&1 || true
    timeout 120 systemctl restart udp-custom.service >/dev/null 2>&1 || { peringatan "udp-custom.service gagal start."; catat_gagal_opsional "UDP Custom (UDP HC)" "Cek: systemctl status udp-custom --no-pager ; journalctl -u udp-custom -n 50"; }
    # Guard DNAT diverifikasi dari setup (audit terminal): guard
    # selalu exit 0, jadi buktinya aturan RETURN 53/443 di nat.
    # Belum ada = jalankan guard langsung; tetap gagal = matikan
    # udp-custom supaya DNAT-nya tidak membunuh SlowDNS/Hysteria2.
    if timeout 15 systemctl is-active --quiet udp-custom 2>/dev/null; then
        sleep 3
        if ! timeout 15 iptables -w 5 -t nat -C PREROUTING -p udp --dport 53 -j RETURN 2>/dev/null \
            || ! timeout 15 iptables -w 5 -t nat -C PREROUTING -p udp --dport 443 -j RETURN 2>/dev/null; then
            timeout 60 /usr/bin/udp-custom-guard >/dev/null 2>&1 || true
        fi
        if ! timeout 15 iptables -w 5 -t nat -C PREROUTING -p udp --dport 53 -j RETURN 2>/dev/null \
            || ! timeout 15 iptables -w 5 -t nat -C PREROUTING -p udp --dport 443 -j RETURN 2>/dev/null; then
            peringatan "Guard DNAT udp-custom GAGAL (RETURN 53/443 tidak ada) — udp-custom dimatikan supaya SlowDNS/Hysteria2 tidak ikut ter-DNAT."
            timeout 120 systemctl stop udp-custom.service >/dev/null 2>&1 || true
            catat_gagal_opsional "UDP Custom (guard DNAT)" "Cek: iptables -t nat -S PREROUTING ; /usr/bin/udp-custom-guard — betulkan, lalu jalankan ulang setup.sh."
        else
            ok "Guard DNAT udp-custom terverifikasi (RETURN 53/443 ada)."
        fi
    fi
fi
if [ -x /usr/bin/badvpn-udpgw ]; then
    # Skema unit lama badvpn-udpgw@<port> dimatikan+disable dulu:
    # dua skema memegang port TCP yang sama = restart skema baru
    # gagal bind / yang lama hidup lagi sesudah reboot.
    for p in 7100 7200 7300 7400 7500 7600; do
        timeout 60 systemctl disable --now "badvpn-udpgw@${p}.service" >/dev/null 2>&1 || true
    done
    timeout 60 systemctl daemon-reload >/dev/null 2>&1 || true
    for p in 7100 7200 7300 7400 7500 7600; do
        timeout 60 systemctl enable "badvpn-${p}.service" >/dev/null 2>&1 || true
        timeout 120 systemctl restart "badvpn-${p}.service" >/dev/null 2>&1 || { peringatan "badvpn-${p}.service gagal start."; catat_gagal_opsional "BadVPN (badvpn-udpgw)" "Cek: systemctl status badvpn-${p} --no-pager ; journalctl -u badvpn-${p} -n 50"; }
    done
fi

# Hysteria2: nyalakan hanya bila binernya ada (best-effort).
if [ -x /usr/local/bin/hysteria ] && [ -f /etc/systemd/system/hysteria2.service ]; then
    timeout 60 systemctl enable hysteria2.service >/dev/null 2>&1 || true
    timeout 120 systemctl restart hysteria2.service >/dev/null 2>&1 || { peringatan "hysteria2.service gagal start."; catat_gagal_opsional "Hysteria2" "Cek: systemctl status hysteria2 --no-pager ; journalctl -u hysteria2 -n 50 — lalu jalankan ulang setup.sh."; }
fi

if [ "${#RZ_LAYANAN_GAGAL[@]}" -gt 0 ]; then
    peringatan "Service inti bermasalah: ${RZ_LAYANAN_GAGAL[*]} — service lain tetap dinyalakan, verifikasi akhir sesudah SlowDNS."
else
    ok "Service inti dinyalakan (verifikasi akhir sesudah SlowDNS)."
fi

# Mode panel: pasang ulang routing /panel/ sesudah HAProxy/Nginx
# jalan dengan config template baru. KRITIS (audit panel 27 Des
# 2026): apply-panel-routing.py WAJIB --keep-bootstrap dari sini.
# Mode default script itu menutup bind bootstrap + menjadwalkan
# restart panel (watchdog) — di tengah Start Installation panel
# restart itu membunuh thread instalasi panel sebelum SlowDNS,
# verifikasi akhir, pulihkan DB/sinkron/cek NS, dan marker
# selesai; marker tertinggal "berjalan". Routing akhir (tutup
# bootstrap + restart panel paling akhir) tanggung jawab panel
# sesudah setup.sh selesai. Install terminal di server panel
# juga tidak menutup bootstrap dari sini: tutup manual lewat
# Start Installation panel / apply-panel-routing.py tanpa
# argumen sesudah setup selesai. Jalur terminal tanpa panel
# tidak masuk blok ini sama sekali.
# Gagal = blok simpanan langkah 9 dipasang sebagai cadangan.
# Tidak ada script dan tidak ada blok simpanan = routing panel
# dicatat belum lengkap, bukan diam-diam hilang.
if [ "$RZ_MODE_PANEL_AKTIF" = "1" ]; then
    if [ -n "${RZ_PANEL_ROUTING_SCRIPT:-}" ] \
        && ! grep -q -- '--keep-bootstrap' \
            "$RZ_PANEL_ROUTING_SCRIPT" 2>/dev/null; then
        # Script panel lama tanpa --keep-bootstrap TIDAK
        # dijalankan dari sini: mode defaultnya menutup bootstrap
        # + merestart panel di tengah instalasi. Pakai blok
        # routing simpanan + catat script-nya perlu diperbarui.
        peringatan "apply-panel-routing.py lama tanpa --keep-bootstrap TIDAK dijalankan dari setup (bisa menutup bootstrap/merestart panel di tengah instalasi): $RZ_PANEL_ROUTING_SCRIPT — memakai blok routing panel simpanan."
        catat_gagal_opsional "apply-panel-routing.py lama" "Perbarui panel ROODYZAIN (apply-panel-routing.py wajib mendukung --keep-bootstrap), lalu jalankan Start Installation / apply-panel-routing.py dari panel."
        if ! rz_routing_panel_dari_blok; then
            catat_gagal_opsional "Routing panel (/panel/)" "Blok simpanan tidak lengkap/gagal dipasang. Perbarui panel lalu jalankan apply-panel-routing.py dari panel ROODYZAIN manual, cek https://<domain>/panel/ dari HP."
        fi
    elif [ -n "${RZ_PANEL_ROUTING_SCRIPT:-}" ]; then
        info "Memasang ulang routing panel (--keep-bootstrap, panel tidak direstart): $RZ_PANEL_ROUTING_SCRIPT"
        if timeout 300 python3 "$RZ_PANEL_ROUTING_SCRIPT" --keep-bootstrap; then
            if rz_validasi_config_inti /etc/haproxy/haproxy.cfg /etc/nginx/nginx.conf; then
                # Reload supaya routing aktif di proses berjalan,
                # bukan hanya di file config (script panel sudah
                # reload + cek rc sendiri; reload kedua dicek juga,
                # gagalnya tidak diklaim sukses).
                if timeout 120 systemctl reload nginx >/dev/null 2>&1 \
                    && timeout 120 systemctl reload haproxy >/dev/null 2>&1; then
                    ok "Routing panel terpasang ulang (apply-panel-routing.py --keep-bootstrap) + config valid + HAProxy/Nginx di-reload. Bootstrap panel tetap terbuka; panel menutupnya + restart sesudah instalasi selesai."
                else
                    peringatan "Routing panel terpasang tapi reload HAProxy/Nginx gagal."
                    catat_gagal_opsional "Routing panel (/panel/)" "Cek: systemctl status haproxy nginx --no-pager ; haproxy -c -f /etc/haproxy/haproxy.cfg ; nginx -t — lalu jalankan ulang apply-panel-routing.py dari panel."
                fi
            else
                peringatan "apply-panel-routing.py jalan tapi config HAProxy/Nginx tidak valid sesudahnya."
                catat_gagal_opsional "Routing panel (/panel/)" "Cek: haproxy -c -f /etc/haproxy/haproxy.cfg ; nginx -t — lalu jalankan ulang apply-panel-routing.py dari panel."
            fi
        else
            peringatan "apply-panel-routing.py GAGAL — mencoba blok routing panel simpanan."
            if ! rz_routing_panel_dari_blok; then
                catat_gagal_opsional "Routing panel (/panel/)" "Jalankan apply-panel-routing.py dari panel ROODYZAIN manual, lalu cek https://<domain>/panel/ dari HP."
            fi
        fi
    elif [ "${RZ_PANEL_BLOK_ADA:-0}" != "1" ]; then
        peringatan "Mode panel tapi apply-panel-routing.py tidak ditemukan dan tidak ada blok routing lama — routing /panel/ belum terpasang."
        catat_gagal_opsional "Routing panel (/panel/)" "Jalankan Start Installation / apply-panel-routing.py dari panel ROODYZAIN, lalu cek https://<domain>/panel/ dari HP."
    fi
    [ -n "${RZ_PANEL_BLOK_DIR:-}" ] && rm -rf "$RZ_PANEL_BLOK_DIR"
    unset RZ_PANEL_BLOK_DIR RZ_PANEL_ROUTING_SCRIPT RZ_PANEL_BLOK_ADA
fi

# ------------------------------------------------------------------
# 15b. SlowDNS 1FTunnel (opsional, best-effort — binary dibundel repo)
# ------------------------------------------------------------------
judul "SlowDNS 1FTunnel (opsional)"

# Template service + bagian bundel binary (base64) disalin ke
# /usr/share/roodyzain supaya installer bisa dipanggil ulang dari
# menu (Features [16]) / fix setelah instalasi, tanpa repo lokal.
mkdir -p /usr/share/roodyzain/slowdns-1ftunnel
# Part bundel lama dibersihkan dulu (audit terminal): sisa part
# versi lama yang jumlahnya lebih banyak membuat rakitan binary
# tercampur dan SHA gagal tanpa sebab jelas.
rm -f /usr/share/roodyzain/slowdns-1ftunnel/*.b64.part* \
      /usr/share/roodyzain/slowdns-1ftunnel/*.service
cp "${REPO_DIR}/fodder/slowdns-1ftunnel/"*.service /usr/share/roodyzain/slowdns-1ftunnel/ 2>/dev/null || true
cp "${REPO_DIR}/fodder/slowdns-1ftunnel/"*.b64.part* /usr/share/roodyzain/slowdns-1ftunnel/ 2>/dev/null || true
# Bundel lama sudah dihapus di atas: salinan baru WAJIB lengkap,
# kalau tidak fix/Features [16] belakangan tidak bisa merakit
# binary walau service lama masih active (sukses palsu).
RZ_BUNDEL_SRC="$(find "${REPO_DIR}/fodder/slowdns-1ftunnel" -maxdepth 1 \( -name '*.service' -o -name '*.b64.part*' \) 2>/dev/null | wc -l)"
RZ_BUNDEL_DST="$(find /usr/share/roodyzain/slowdns-1ftunnel -maxdepth 1 \( -name '*.service' -o -name '*.b64.part*' \) 2>/dev/null | wc -l)"
if [ "${RZ_BUNDEL_SRC:-0}" -ne "${RZ_BUNDEL_DST:-0}" ]; then
    peringatan "Bundel SlowDNS tersalin ${RZ_BUNDEL_DST}/${RZ_BUNDEL_SRC} file ke /usr/share/roodyzain — salinan tidak lengkap."
    catat_gagal_opsional "Bundel SlowDNS di /usr/share/roodyzain" "Periksa ruang disk, lalu jalankan ulang setup.sh supaya bundel SlowDNS lengkap lagi."
fi
unset RZ_BUNDEL_SRC RZ_BUNDEL_DST

# Binary dirangkai installer dari bundel repo (SHA-256 diverifikasi).
# Bila bagian bundel tidak ada, installer LEWATI SlowDNS dengan
# peringatan (exit 1, dicatat belum lengkap di bawah) — instalasi
# utama tetap jalan.
if [ -x /usr/bin/install-slowdns-1ftunnel ]; then
    # Output installer ditangkap (tetap tampil via tee) supaya
    # baris BELUM AKTIF buffer/conntrack menandai instalasi belum
    # lengkap di ringkasan akhir — installer exit 0 untuk dua hal
    # itu, jadi kode keluar saja tidak cukup.
    RZ_SLOWDNS_LOG="$(mktemp /tmp/rz-slowdns-setup.XXXXXX 2>/dev/null || echo /tmp/rz-slowdns-setup.log)"
    RZ_SLOWDNS_RC=0
    # RZ_X1FT_DOMAIN/RZ_NS1FT_DOMAIN/RZ_SURYA_DOMAIN: nameserver
    # efektif untuk installer SlowDNS (kontrak env; installer yang
    # belum membacanya tetap ditimpa hasil efektif di bawah).
    RZ_LOCK_HELD=1 RZ_SLOWDNS_DOMAIN="$SLOWDNS_DOMAIN" RZ_DNSTT_DOMAIN="$DOMAIN_DNSTT" RZ_DNSTT_ALIAS_DOMAIN="${DOMAIN_DNSTT_ALIAS:-}" RZ_DOMAIN="$DOMAIN" \
        RZ_X1FT_DOMAIN="$RZ_X1FT_DOMAIN" RZ_NS1FT_DOMAIN="$RZ_NS1FT_DOMAIN" \
        RZ_SURYA_DOMAIN="$SURYA_DOMAIN" RZ_MAX_DOMAIN="$MAX_DOMAIN" \
        timeout 900 /usr/bin/install-slowdns-1ftunnel --auto 2>&1 \
        | tee "$RZ_SLOWDNS_LOG" || RZ_SLOWDNS_RC=$?
    if [ "$RZ_SLOWDNS_RC" != "0" ]; then
        peringatan "SlowDNS 1FTunnel belum aktif (installer keluar kode ${RZ_SLOWDNS_RC}) — pasang belakangan lewat menu Features [16] (install-slowdns-1ftunnel)."
        catat_gagal_opsional "SlowDNS 1FTunnel (installer kode ${RZ_SLOWDNS_RC})" "Pasang belakangan lewat menu Features [16] (install-slowdns-1ftunnel), pastikan record NS ${SLOWDNS_DOMAIN} + ${DOMAIN_DNSTT} menunjuk ke VPS ini, lalu tes connect SlowDNS dari HP."
    fi
    if grep -qs "BELUM AKTIF buffer" "$RZ_SLOWDNS_LOG"; then
        catat_gagal_opsional "Buffer UDP SlowDNS" "Cap buffer 416KB belum aktif. Jalankan: tuneslowdns — atau install-slowdns-1ftunnel ulang, lalu cek sysctl net.core.rmem_max (wajib 212992)."
    fi
    if grep -qs "BELUM AKTIF conntrack" "$RZ_SLOWDNS_LOG"; then
        catat_gagal_opsional "Conntrack SlowDNS" "Conntrack 262144 + NOTRACK UDP 53 belum persisten. Jalankan: fix — atau install-slowdns-1ftunnel ulang, cek /etc/sysctl.d/zz-roodyzain-conntrack.conf."
    fi
    # HC/Surya/DNSTT dibundel penuh: installer menyatakan BELUM
    # AKTIF hanya bila binary/unit/inbound-nya benar-benar gagal —
    # ringkasan akhir wajib ikut jujur, bukan SELESAI penuh.
    if grep -qsE "HC.*BELUM AKTIF|BELUM AKTIF.*HC" "$RZ_SLOWDNS_LOG"; then
        catat_gagal_opsional "SlowDNS HC (loopback 127.0.0.1:5301)" "Binary/unit HC loopback belum aktif di server ini. Pasang binary HC loopback, lalu jalankan install-slowdns-1ftunnel ulang; output HC jangan dipakai sebelum itu."
    fi
    if grep -qsE "Surya.*BELUM AKTIF|BELUM AKTIF.*Surya" "$RZ_SLOWDNS_LOG"; then
        catat_gagal_opsional "SlowDNS Surya (loopback 127.0.0.1:5302)" "Jalankan install-slowdns-1ftunnel ulang dari repo terbaru (binary Surya dibundel); output Surya jangan dipakai sebelum loopback active + listen 5302."
    fi
    if grep -qsE "DNSTT.*BELUM AKTIF|BELUM AKTIF.*DNSTT" "$RZ_SLOWDNS_LOG"; then
        catat_gagal_opsional "DNSTT DeemXray (forward 127.0.0.1:5353)" "Inbound vless-dnstt/forward DNSTT belum aktif. Cek binary Xray mendukung transport dnstt, lalu jalankan install-slowdns-1ftunnel ulang."
    fi
    rm -f "$RZ_SLOWDNS_LOG"
    unset RZ_SLOWDNS_LOG
    # Nameserver 1FTunnel efektif dipasang kembali ke unit:
    # installer SlowDNS menurunkan x1ft/ns1ft dari domain utama,
    # custom lama tidak boleh hilang diam-diam. Hanya bila unit
    # hasil installer ada; restart hanya bila unit berubah, lalu
    # diverifikasi active + UDP 53 listen (cek umum di bawah
    # mengulanginya). Gagal = unit installer dipulihkan +
    # dicatat belum lengkap, bukan sukses palsu.
    # Nameserver efektif dipasang ke unit TANPA syarat rc
    # installer 0: installer bisa gagal di langkah akhir sesudah
    # unit tertulis dengan nameserver turunan — custom lama
    # tetap wajib kembali ke unit itu.
    if [ -f "$RZ_SLOWDNS_UNIT_LAMA" ]; then
        RZ_NS_BAK="${RZ_SLOWDNS_UNIT_LAMA}.bak-setup-nameserver-$(date +%Y%m%d-%H%M%S)"
        if cp -a "$RZ_SLOWDNS_UNIT_LAMA" "$RZ_NS_BAK" 2>/dev/null \
            && RZ_NS_HASIL="$(rz_pasang_nameserver_efektif \
                "$RZ_SLOWDNS_UNIT_LAMA" "$RZ_X1FT_DOMAIN" \
                "$RZ_NS1FT_DOMAIN")"; then
            if [ "$RZ_NS_HASIL" = "berubah" ]; then
                if timeout 60 systemctl daemon-reload >/dev/null 2>&1 \
                    && timeout 120 systemctl restart slowdns-1ftunnel >/dev/null 2>&1 \
                    && timeout 15 systemctl is-active --quiet slowdns-1ftunnel 2>/dev/null \
                    && rz_udp_listen 53; then
                    ok "Nameserver 1FTunnel efektif terpasang: Xray ${RZ_X1FT_DOMAIN}, SSH ${RZ_NS1FT_DOMAIN} (slowdns-1ftunnel direstart + UDP 53 listen; backup unit ${RZ_NS_BAK})."
                else
                    peringatan "Nameserver 1FTunnel efektif gagal diverifikasi sesudah restart — unit hasil installer dipulihkan."
                    cp -a "$RZ_NS_BAK" "$RZ_SLOWDNS_UNIT_LAMA" 2>/dev/null || true
                    timeout 60 systemctl daemon-reload >/dev/null 2>&1 || true
                    timeout 120 systemctl restart slowdns-1ftunnel >/dev/null 2>&1 || true
                    catat_gagal_opsional "Nameserver 1FTunnel custom" "Xray ${RZ_X1FT_DOMAIN} / SSH ${RZ_NS1FT_DOMAIN} belum terpasang di unit slowdns-1ftunnel. Cek: systemctl status slowdns-1ftunnel --no-pager ; journalctl -u slowdns-1ftunnel -n 50 — betulkan lewat Edit Nameserver, lalu tes connect dari HP."
                fi
            else
                rm -f "$RZ_NS_BAK"
                ok "Nameserver 1FTunnel efektif sudah terpasang: Xray ${RZ_X1FT_DOMAIN}, SSH ${RZ_NS1FT_DOMAIN}."
            fi
        else
            peringatan "Nameserver 1FTunnel efektif gagal dipasang ke unit slowdns-1ftunnel."
            catat_gagal_opsional "Nameserver 1FTunnel custom" "Xray ${RZ_X1FT_DOMAIN} / SSH ${RZ_NS1FT_DOMAIN} belum terpasang di unit slowdns-1ftunnel. Cek unit itu manual / betulkan lewat Edit Nameserver, lalu tes connect dari HP."
        fi
        unset RZ_NS_BAK RZ_NS_HASIL
    else
        catat_gagal_opsional "Nameserver 1FTunnel custom" "Unit slowdns-1ftunnel tidak ditemukan sesudah installer SlowDNS; Xray ${RZ_X1FT_DOMAIN} / SSH ${RZ_NS1FT_DOMAIN} belum terverifikasi. Pasang SlowDNS lewat Features [16], lalu cek nameserver-nya."
    fi
    unset RZ_SLOWDNS_RC
else
    peringatan "install-slowdns-1ftunnel tidak ditemukan di /usr/bin — SlowDNS dilewati."
fi
# apt sslh bisa ikut menarik apache2 (tercatat 12 Des 2026) yang
# sesudah reboot bisa merebut port 80 dari HAProxy — matikan lagi.
if timeout 15 systemctl is-active --quiet apache2 2>/dev/null; then
    peringatan "apache2 ikut terpasang/berjalan — dimatikan (port 80 milik HAProxy)."
    timeout 120 systemctl stop apache2 2>/dev/null || true
    timeout 60 systemctl disable apache2 >/dev/null 2>&1 || true
fi
# Status akhir SlowDNS diverifikasi dari service-nya langsung,
# bukan hanya kode keluar installer. Begitu juga Hysteria2 + UDP Custom:
# ringkasan akhir tidak boleh bilang lengkap bila belum aktif.
if ! timeout 15 systemctl is-active --quiet slowdns-1ftunnel 2>/dev/null; then
    catat_gagal_opsional "SlowDNS 1FTunnel (UDP 53)" "Pasang belakangan lewat menu Features [16] (install-slowdns-1ftunnel), pastikan record NS ${SLOWDNS_DOMAIN} + ${DOMAIN_DNSTT} menunjuk ke VPS ini."
elif ! rz_udp_listen 53; then
    catat_gagal_opsional "SlowDNS 1FTunnel (UDP 53)" "Service active tapi UDP 53 tidak listen/tidak terverifikasi. Cek: ss -ulnp | grep ':53' ; journalctl -u slowdns-1ftunnel -n 50"
fi
# Verifikasi akhir sslh + loopback yang diklaim: sslh active
# saja tidak cukup — config wajib --http 127.0.0.1:80 (WS
# VMess/Trojan HC/Surya) + --ssh 127.0.0.1:2223, dan 2222/2223
# wajib listen TCP. HC diklaim dari forward :5301 di unit front;
# Surya diklaim hanya bila pasangan :5302 + unit loopback active
# + listen 5302, dan hanya saat itu state Surya ditulis/diklaim
# di ringkasan + cek NS. Selain itu catatan belum aktif.
RZ_HC_FORWARD="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -hc-forward || true)"
[ -n "$RZ_HC_FORWARD" ] || RZ_HC_FORWARD="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -hc-upstream || true)"
RZ_SURYA_PAIR="$(rz_svc_pair_domain_file "$RZ_SLOWDNS_UNIT_LAMA" 5302 || true)"
RZ_SURYA_PAIR="$(rz_normalisasi_domain "$RZ_SURYA_PAIR")"
if timeout 15 systemctl is-active --quiet slowdns-1ftunnel 2>/dev/null \
    || [ -f "${RZ_SSLH_DEFAULT:-/etc/default/sslh}" ] \
    || [ -f /etc/systemd/system/sslh.service ]; then
    RZ_SSLH_MASALAH=""
    timeout 15 systemctl is-active --quiet sslh 2>/dev/null \
        || RZ_SSLH_MASALAH="${RZ_SSLH_MASALAH} sslh tidak active;"
    RZ_SSLH_CFG="$(cat "${RZ_SSLH_DEFAULT:-/etc/default/sslh}" /etc/systemd/system/sslh.service /lib/systemd/system/sslh.service /usr/lib/systemd/system/sslh.service 2>/dev/null || true)"
    printf '%s' "$RZ_SSLH_CFG" | grep -qE -- '--http[= ]127\.0\.0\.1:80([^0-9]|$)' \
        || RZ_SSLH_MASALAH="${RZ_SSLH_MASALAH} config sslh tanpa --http 127.0.0.1:80;"
    printf '%s' "$RZ_SSLH_CFG" | grep -qE -- '--ssh[= ]127\.0\.0\.1:2223([^0-9]|$)' \
        || RZ_SSLH_MASALAH="${RZ_SSLH_MASALAH} config sslh tanpa --ssh 127.0.0.1:2223;"
    rz_tcp_listen 2222 \
        || RZ_SSLH_MASALAH="${RZ_SSLH_MASALAH} tcp/2222 tidak listen;"
    rz_tcp_listen 2223 \
        || RZ_SSLH_MASALAH="${RZ_SSLH_MASALAH} tcp/2223 tidak listen;"
    if [ -n "$RZ_SSLH_MASALAH" ]; then
        peringatan "Verifikasi sslh belum lengkap:${RZ_SSLH_MASALAH}"
        catat_gagal_opsional "SlowDNS sslh (2222/2223)" "Cek: systemctl status sslh dropbear --no-pager ; grep DAEMON_OPTS /etc/default/sslh (wajib --listen 127.0.0.1:2222 --ssh 127.0.0.1:2223 --http 127.0.0.1:80) ; ss -tlnp | grep -E '2222|2223' — betulkan, lalu jalankan install-slowdns-1ftunnel ulang."
    else
        ok "sslh terverifikasi: active, --http 127.0.0.1:80 + --ssh 127.0.0.1:2223, tcp/2222+2223 listen."
    fi
    unset RZ_SSLH_MASALAH RZ_SSLH_CFG
fi
case "${RZ_HC_FORWARD:-}" in
    *:5301)
        if ! timeout 15 systemctl is-active --quiet slowdns-hc-loopback 2>/dev/null \
            || ! rz_listen_port 5301; then
            catat_gagal_opsional "SlowDNS HC (loopback 127.0.0.1:5301)" "Forward HC :5301 ada di unit front tapi loopback tidak active/tidak listen 5301. Cek: systemctl status slowdns-hc-loopback --no-pager ; ss -ulnp | grep 5301 — output HC jangan dipakai sebelum itu."
        fi
        ;;
    *)
        # Forward HC absen/salah port dulu lolos tanpa catatan.
        catat_gagal_opsional "SlowDNS HC (loopback 127.0.0.1:5301)" "Forward HC di unit front tidak menunjuk 127.0.0.1:5301 (terbaca: ${RZ_HC_FORWARD:-tidak ada}). Jalankan install-slowdns-1ftunnel ulang; output HC jangan dipakai sebelum itu."
        ;;
esac
unset RZ_HC_FORWARD
# Surya sekarang bagian wajib fresh install (dibundel): pasangan
# :5302 + loopback active + listen 5302 wajib terbukti, selain itu
# catatan belum lengkap — bukan lagi opsional diam-diam.
if [ -n "$RZ_SURYA_PAIR" ] && rz_domain_valid "$RZ_SURYA_PAIR" \
    && timeout 15 systemctl is-active --quiet slowdns-surya-loopback 2>/dev/null \
    && rz_listen_port 5302; then
    RZ_SURYA_LAMA="$RZ_SURYA_PAIR"
    SURYA_DOMAIN="$RZ_SURYA_PAIR"
    mkdir -p /etc/xray
    printf '%s\n' "$RZ_SURYA_LAMA" > /etc/xray/slowdns-surya-domain
    ok "Surya terverifikasi: pasangan ${RZ_SURYA_LAMA} -> 127.0.0.1:5302, loopback active + listen 5302, state ditulis."
else
    peringatan "Surya belum aktif (pasangan :5302=${RZ_SURYA_PAIR:-tidak ada}, loopback/listen 5302 belum terbukti) — tidak diklaim di ringkasan/cek NS."
    catat_gagal_opsional "SlowDNS Surya (loopback 127.0.0.1:5302)" "Jalankan install-slowdns-1ftunnel ulang dari repo terbaru (binary Surya dibundel, domain ${SURYA_DOMAIN}); output Surya jangan dipakai sebelum loopback active + listen 5302."
    RZ_SURYA_LAMA=""
fi
unset RZ_SURYA_PAIR
# MaxDNS (Shadowsocks SlowDNS mode max): flag -max-domain/
# -max-privkey-file/-max-upstream di unit front + max.pub
# pasangan privkey wajib terbukti, selain itu catatan belum
# lengkap — bukan diklaim di ringkasan/cek NS sebagai aktif.
RZ_MAX_UNIT="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -max-domain || true)"
RZ_MAX_UNIT="$(rz_normalisasi_domain "$RZ_MAX_UNIT")"
RZ_MAX_PRIVKEY="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -max-privkey-file || true)"
RZ_MAX_UPSTREAM="$(rz_svc_flag_file "$RZ_SLOWDNS_UNIT_LAMA" -max-upstream || true)"
case "$RZ_MAX_PRIVKEY" in
    *.key) RZ_MAX_PUBKEY="${RZ_MAX_PRIVKEY%.key}.pub" ;;
    "") RZ_MAX_PUBKEY="" ;;
    *) RZ_MAX_PUBKEY="${RZ_MAX_PRIVKEY}.pub" ;;
esac
if [ -n "$RZ_MAX_UNIT" ] && rz_domain_valid "$RZ_MAX_UNIT" \
    && [ -n "$RZ_MAX_PRIVKEY" ] && [ -n "$RZ_MAX_UPSTREAM" ] \
    && [ -n "$RZ_MAX_PUBKEY" ] && [ -s "$RZ_MAX_PUBKEY" ] \
    && timeout 15 systemctl is-active --quiet slowdns-1ftunnel 2>/dev/null; then
    RZ_MAX_LAMA="$RZ_MAX_UNIT"
    MAX_DOMAIN="$RZ_MAX_UNIT"
    mkdir -p /etc/xray
    printf '%s\n' "$RZ_MAX_LAMA" > /etc/xray/slowdns-max-domain
    ok "MaxDNS terverifikasi: ${RZ_MAX_LAMA} -> ${RZ_MAX_UPSTREAM}, max.pub ada, state ditulis."
else
    peringatan "MaxDNS belum aktif (flag -max-* di unit=${RZ_MAX_UNIT:-tidak ada}, max.pub belum terbukti) — tidak diklaim di ringkasan."
    catat_gagal_opsional "SlowDNS MaxDNS (Shadowsocks mode max)" "Jalankan install-slowdns-1ftunnel ulang dari repo terbaru (domain ${MAX_DOMAIN}); output MaxDNS jangan dipakai sebelum flag -max-domain/-max-privkey-file/-max-upstream + max.pub terbukti di unit."
    RZ_MAX_LAMA=""
fi
unset RZ_MAX_UNIT RZ_MAX_PRIVKEY RZ_MAX_UPSTREAM RZ_MAX_PUBKEY
if ! timeout 15 systemctl is-active --quiet hysteria2 2>/dev/null; then
    catat_gagal_opsional "Hysteria2" "Jalankan ulang setup.sh; cek: systemctl status hysteria2 --no-pager"
elif ! rz_udp_listen "${RZ_HY_LISTEN:-443}"; then
    catat_gagal_opsional "Hysteria2" "Service active tapi UDP ${RZ_HY_LISTEN:-443} tidak listen/tidak terverifikasi. Cek: ss -ulnp ; journalctl -u hysteria2 -n 50"
fi
if [ ! -x /usr/bin/udp-custom ] || ! timeout 15 systemctl is-active --quiet udp-custom 2>/dev/null; then
    catat_gagal_opsional "UDP Custom (UDP HC)" "Jalankan ulang setup.sh untuk unduh ulang; cek: systemctl status udp-custom --no-pager"
elif ! rz_udp_listen 36712; then
    catat_gagal_opsional "UDP Custom (UDP HC)" "Service active tapi UDP 36712 tidak listen/tidak terverifikasi. Cek: ss -ulnp | grep 36712 ; journalctl -u udp-custom -n 50"
fi
# OpenVPN siap tapi crash sesudah restart: dulu tidak dicek lagi di
# akhir, ringkasan bisa SELESAI penuh padahal OpenVPN mati.
if [ "${OPENVPN_SIAP:-false}" = true ] \
    && ! timeout 15 systemctl is-active --quiet openvpn-server@server 2>/dev/null; then
    catat_gagal_opsional "OpenVPN" "Cek: systemctl status openvpn-server@server --no-pager ; journalctl -u openvpn-server@server -n 50 — lalu jalankan ulang setup.sh."
fi

# cron/fail2ban mati = catatan opsional (audit terminal), bukan
# diam-diam dan bukan menggagalkan inti.
for svc_ops in cron fail2ban; do
    if ! timeout 15 systemctl is-active --quiet "$svc_ops" 2>/dev/null; then
        peringatan "${svc_ops} tidak active — dicatat sebagai belum lengkap."
        catat_gagal_opsional "${svc_ops}" "Cek: systemctl status ${svc_ops} --no-pager ; journalctl -u ${svc_ops} -n 50 — lalu jalankan ulang setup.sh."
    fi
done
unset svc_ops
# BadVPN terpasang tapi service mati / TCP tidak listen = catatan.
if [ -x /usr/bin/badvpn-udpgw ]; then
    for p in 7100 7200 7300 7400 7500 7600; do
        if ! timeout 15 systemctl is-active --quiet "badvpn-${p}" 2>/dev/null; then
            catat_gagal_opsional "BadVPN (badvpn-${p})" "Cek: systemctl status badvpn-${p} --no-pager ; journalctl -u badvpn-${p} -n 50"
        elif ! rz_tcp_listen "$p"; then
            catat_gagal_opsional "BadVPN (badvpn-${p})" "Service active tapi tcp/${p} tidak listen/tidak terverifikasi. Cek: ss -tlnp | grep ${p} ; journalctl -u badvpn-${p} -n 50"
        fi
    done
fi
# DNSTT wajib listen UDP 5353 + alias 5354 eksplisit (bukan hanya
# grep log installer): inbound hilang = catatan, bukan sukses
# palsu. 5354 juga masuk RZ_PORT_UDP_INTI, jadi rz_verifikasi_akhir
# di bawah ikut menggagalkan instalasi bila alias tidak listen.
if [ "${RZ_XRAY_CUSTOM_OK:-1}" = "1" ] && ! rz_udp_listen 5353; then
    catat_gagal_opsional "DNSTT DeemXray (forward 127.0.0.1:5353)" "UDP 5353 tidak listen/tidak terverifikasi. Cek inbound vless-dnstt + binary Xray mendukung transport dnstt, lalu jalankan install-slowdns-1ftunnel ulang."
fi
if [ "${RZ_XRAY_CUSTOM_OK:-1}" = "1" ] && ! rz_udp_listen 5354; then
    catat_gagal_opsional "Alias DNSTT (forward 127.0.0.1:5354)" "UDP 5354 tidak listen/tidak terverifikasi. Cek inbound vless-dnstt-alias + binary Xray mendukung transport dnstt, lalu jalankan install-slowdns-1ftunnel ulang."
fi
# Service opsional/loopback active tapi tidak enabled = mati
# sesudah reboot, ringkasan tidak boleh lengkap.
for _svc_en in slowdns-1ftunnel slowdns-hc-loopback slowdns-surya-loopback sslh hysteria2 udp-custom cron fail2ban; do
    if [ -f "/etc/systemd/system/${_svc_en}.service" ] \
        || [ -f "/lib/systemd/system/${_svc_en}.service" ] \
        || [ -f "/usr/lib/systemd/system/${_svc_en}.service" ]; then
        _en="$(timeout 15 systemctl is-enabled "$_svc_en" 2>/dev/null || true)"
        case "$_en" in
            enabled|enabled-runtime|static|indirect|generated|alias) ;;
            *) catat_gagal_opsional "${_svc_en} tidak enabled" "Service ${_svc_en} active sekarang tapi is-enabled=${_en:-tidak dikenal} (mati sesudah reboot). Jalankan: systemctl enable ${_svc_en} — lalu cek lagi." ;;
        esac
    fi
done
unset _svc_en _en
# Record NS nameserver efektif (HC/DNSTT/x1ft/ns1ft custom +
# Surya) dicek di akhir jadi catatan (audit
# terminal): SlowDNS tidak akan connect tanpa NS yang benar,
# tapi instalasi inti tetap selesai.
if ! NS_BELUM="$(rz_cek_ns_akhir "$DOMAIN" "$DOMAIN_DNSTT" \
        "$SLOWDNS_DOMAIN" "$RZ_X1FT_DOMAIN" "$RZ_NS1FT_DOMAIN" \
        "${SURYA_DOMAIN:-}" "${MAX_DOMAIN:-}" "${DOMAIN_DNSTT_ALIAS:-}")"; then
    peringatan "Record NS belum menunjuk ke ${DOMAIN}:"
    printf '%s\n' "$NS_BELUM" | sed 's/^/  - /' >&2
    catat_gagal_opsional "Record NS SlowDNS/DNSTT" "Buat record NS untuk nama di atas menunjuk ${DOMAIN} di panel DNS, tunggu propagasi, lalu tes connect SlowDNS dari HP."
fi
unset NS_BELUM

# Verifikasi akhir service inti (audit terminal): is-enabled +
# is-active + listen semua port inti. Restart exit 0 tidak cukup —
# service bisa crash sesaat sesudahnya atau tidak enabled untuk
# reboot berikutnya. Dicoba 3x untuk service yang start lambat.
RZ_INTI_GAGAL=""
for _coba in 1 2 3; do
    if RZ_INTI_GAGAL="$(rz_verifikasi_akhir "${LAYANAN_INTI[@]}")"; then
        RZ_INTI_GAGAL=""
        break
    fi
    [ "$_coba" -lt 3 ] && sleep 2
done
unset _coba
if [ -n "$RZ_INTI_GAGAL" ]; then
    echo -e "${MERAH}Verifikasi akhir GAGAL:${RESET}" >&2
    printf '%s\n' "$RZ_INTI_GAGAL" | sed 's/^/  - /' >&2
    gagal "Instalasi belum berhasil: verifikasi di atas gagal (service lain sudah dicoba dinyalakan). Periksa: systemctl status <service> --no-pager ; journalctl -u <service> -n 50 ; ss -tlnp — betulkan, lalu jalankan ulang setup.sh."
fi
ok "Verifikasi akhir: service inti enabled+active, semua port inti listen (${LAYANAN_INTI[*]})."

# Domain kedua dicek dari cert HASIL instalasi: SAN domain2 ada =
# aktif (HAProxy tanpa SNI), tidak dicatat basi dari cert lama.
if [ -s /etc/xray/domain2 ]; then
    _RZ_D2="$(rz_normalisasi_domain "$(head -n 1 /etc/xray/domain2 2>/dev/null || true)")"
    if [ -z "$_RZ_D2" ] || ! openssl x509 -in /etc/haproxy/roodyzain.pem -noout -checkhost "$_RZ_D2" 2>/dev/null | grep -q "does match certificate"; then
        catat_gagal_opsional "Domain kedua belum aktif lagi" "Pasang ulang domain kedua lewat Features [19] sesudah instalasi (file /etc/xray/domain2 dipertahankan)."
    fi
    unset _RZ_D2
fi

# ------------------------------------------------------------------
# 16. Ringkasan selesai
# ------------------------------------------------------------------
# clear GAGAL (exit 1) bila TERM=dumb/tidak ada TTY — jalur panel
# mengoper TERM=dumb, dan set -e membuat installer mati di sini
# sesudah semua service aktif (tes fresh noob 22 Des 2026).
# Listen Hysteria2 efektif untuk ringkasan walau langkah 12c dilewati.
if [ -z "${RZ_HY_LISTEN:-}" ] && [ -f /etc/hysteria2/config.yaml ]; then
    RZ_HY_LISTEN="$(grep -E '^[[:space:]]*listen:' /etc/hysteria2/config.yaml 2>/dev/null | head -n 1 | grep -oE '[0-9]+' | tail -n 1 || true)"
fi
clear 2>/dev/null || true
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo -e "${HIJAU}        $(rz_judul_selesai)        ${RESET}"
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
echo ""
echo -e "  Domain        : ${BIRU}${DOMAIN}${RESET}"
echo -e "  Domain DNSTT  : ${BIRU}${DOMAIN_DNSTT}${RESET}  (buat record NS ke VPS ini)"
echo -e "  Alias DNSTT   : ${BIRU}${DOMAIN_DNSTT_ALIAS:-}${RESET}  (buat record NS ke VPS ini)"
echo -e "  Domain SlowDNS: ${BIRU}${SLOWDNS_DOMAIN}${RESET}  (buat record NS ke VPS ini)"
echo -e "  1FTunnel Xray : ${BIRU}${RZ_X1FT_DOMAIN}${RESET}  (buat record NS ke VPS ini)"
echo -e "  1FTunnel SSH  : ${BIRU}${RZ_NS1FT_DOMAIN}${RESET}  (buat record NS ke VPS ini)"
if [ -n "${RZ_SURYA_LAMA:-}" ]; then
    echo -e "  Domain Surya  : ${BIRU}${RZ_SURYA_LAMA}${RESET}  (nameserver lama dipertahankan)"
fi
if [ -n "${RZ_MAX_LAMA:-}" ]; then
    echo -e "  Domain MaxDNS : ${BIRU}${RZ_MAX_LAMA}${RESET}  (buat record NS ke VPS ini; Shadowsocks SlowDNS)"
fi
echo -e "  Kota / ISP    : $(cat /etc/xray/city 2>/dev/null || echo Tidak diketahui) / $(cat /etc/xray/isp 2>/dev/null || echo Tidak diketahui)"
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
echo -e "    Hysteria2   : ${RZ_HY_LISTEN:-443} (UDP, listen efektif config)  (password akun lama dipertahankan; user awal hysteria passwordnya acak, bukan bawaan)"
echo -e "    UDP cadang  : 7100, 7200, 7300, 7400, 7500, 7600"
echo ""
echo -e "  Sertifikat    : /etc/haproxy/roodyzain.pem (auto-renew via cron jam 01:00)"
echo -e "  Database akun : /etc/xray/{vmess,vless,trojan,shadowsocks,ssh}/"
echo ""
if [ "$RZ_MODE_PANEL_AKTIF" = "1" ]; then
    echo -e "  Mode panel: buka panel ROODYZAIN di browser (https://${DOMAIN}/panel/), menu terminal tidak dipasang."
else
    echo -e "  Buka menu admin dengan perintah:  ${HIJAU}menu${RESET}"
fi
echo ""
echo -e "  Kontak: ${UNGU}t.me/Uudhh_bot${RESET}"
echo -e "${HIJAU}══════════════════════════════════════════════════════════════${RESET}"
