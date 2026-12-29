# ROODYZAIN — VPN Panel v1.0.0

Installer VPS (Ubuntu 20.04 / 22.04) untuk server VPN multi-protokol, ditulis
dari nol dalam Bash + file config teks. Alur dan menunya setara script
sc-vpn (instal sekali, kelola lewat perintah `menu`), tapi seluruh kode di
repo ini adalah tulisan original — bukan salinan sc-vpn, DeemXray, atau
ARISCTUNNEL.

> **Tidak ada** phone-home, cek lisensi/izin, atau kredensial hardcode
> di repo ini. Notifikasi Telegram bersifat opsional: hasil pembuatan
> akun bisa dikirim ke bot Telegram MILIK pemilik (dikonfigurasi pemilik
> sendiri lewat `settelegram`, bisa dimatikan, token tidak pernah ditulis
> ke repo). Satu-satunya unduhan dari internet saat instalasi adalah: Xray core (script resmi XTLS), acme.sh, udp-custom (biner
> resmi proyek http-custom, diverifikasi SHA-256), dan hysteria
> (biner resmi Hysteria2 v2.14.0, diverifikasi ukuran + SHA-256).
> BadVPN dibangun dari source bila diminta (lihat bawah).

## Fitur

- **Xray** — VMess, VLESS, Trojan, Shadowsocks; WebSocket + gRPC; satu
  config gabungan `/etc/xray/config.json`
- **HAProxy** — port 80/443/8080, TLS via acme.sh, routing: ALPN h2 → gRPC,
  path `/rzssh` → SSH-WS, Upgrade/path WS → Nginx, payload `SSH-2.0` →
  SSH mentah port 22
- **Nginx** — frontend WS (1010) + gRPC (1013), ACME challenge (8080)
- **SSH** — OpenSSH 22, Dropbear 109/143, SSH lewat WebSocket (ws-stunnel,
  path `/rzssh`)
- **OpenVPN** — server TCP 1194 (PKI easy-rsa), klien terhubung langsung ke
  1194 (tidak lewat HAProxy)
- **Hysteria2** — proxy QUIC (UDP 443), user awal `hysteria` (ganti
  password di `/etc/hysteria2/config.yaml`); menggantikan ZiVPN yang
  sudah dihapus
- **UDP Custom** — port 7100/7200/7300/7400/7500/7600 via badvpn-udpgw
- **SlowDNS** — binary gabungan ROODYZAIN pegang UDP 53: 1FTunnel
  (VLESS/VMess/Trojan/SSH) + MaxDNS mode max (Shadowsocks WS
  `/ss-ws`, upstream 127.0.0.1:443, keypair `max.key`/`max.pub`
  terpisah) + DNSTT DeemXray ke 127.0.0.1:5353 +
  forward HC ke binary HC resmi loopback 127.0.0.1:5301 + Surya
  ke binary Surya loopback 127.0.0.1:5302 — **keduanya dibundel**
  di repo (base64 berpotongan, SHA-256 diverifikasi installer),
  fresh install langsung lengkap HC + Surya + DNSTT DeemXray +
  MaxDNS. Domain HC `slow.<domain>`, Surya `surya.<domain>`,
  DNSTT `dnstt.<domain>`, MaxDNS `ns-max.<domain>`, 1FTunnel
  `x1ft-<domain>` / `ns1ft-<domain>` (buat record NS semuanya,
  termasuk NS `ns-max.<domain>` -> `<domain>`, manual di panel
  DNS); nameserver/pubkey tetap saat reinstall, buffer UDP cap
  416KB (sysctl 212992).
  Nameserver custom hasil Edit Nameserver panel (HC/x1ft/ns1ft/
  DNSTT/Surya/MaxDNS) dipertahankan + dinormalkan saat reinstall,
  bukan diturunkan ulang dari domain; HC/Surya/DNSTT/MaxDNS yang
  rantainya belum lengkap dinyatakan BELUM AKTIF di catatan
  belum lengkap.
  Dipanggil panel ROODYZAIN (`RZ_MODE_PANEL=1` +
  `RZ_PANEL_ROUTING_AKHIR=panel`): routing `/panel/` hanya
  `--keep-bootstrap`, panel tidak direstart dan bootstrap tidak
  ditutup dari setup — routing akhir tanggung jawab panel.
  Setup manual di server panel memegang lock pemeliharaan panel
  (`/var/lock/roodyzain-panel-maint.lock`, non-blocking) dan
  berhenti jelas bila panel sedang bekerja. Install ulang
  menyaring client expired/terkunci limitip/trial kedaluwarsa
  dari config lama (jumlah saringan dilaporkan), Surya hanya
  diklaim bila pasangan forward :5302 + loopback active +
  listen 5302 terverifikasi, dan renew sertifikat memvalidasi
  pem gabungan (checkend/checkhost/pubkey) sebelum mv+reload —
  pem lama dipertahankan bila validasi gagal.
  Output akun Shadowsocks (terminal + Telegram) menampilkan
  seksi MaxDNS + link `maxdns://...mode=max...proto=shadowsocks...`
  hanya bila rantai lengkap: flag `-max-domain`/
  `-max-privkey-file`/`-max-upstream` ada di unit, `max.pub`
  pasangan privkey itu ada (64 hex), dan akun terdaftar di
  inbound `ss-ws` method `aes-128-gcm`.
  Output akun VLESS (terminal + Telegram) menampilkan seksi
  DNSTT DeemXray (Nameserver, Type DNS CAA, MTU 1200, link
  `dnstt://...qtype=CAA...`) hanya bila rantai lengkap: forward
  5353 ada di unit, inbound `vless-dnstt` ada, dan client
  terdaftar di inbound itu. Instalasi lama yang inbound-nya
  hilang disisipkan permanen oleh `fix` /
  `install-slowdns-1ftunnel` (client VLESS tersinkron, backup
  config, rollback bila restart gagal) hanya bila binary Xray
  lolos `xray run -test` — Xray resmi menolak transport `dnstt`,
  DNSTT lalu dinyatakan BELUM AKTIF dan config tidak diubah
- **Manajemen akun** — buat/perpanjang/hapus/cek akun per protokol, akun
  trial 60 menit, hapus expired otomatis (cron tiap 5 menit), limit IP
  (batas sesi SSH, ditegakkan autokill), kuota tercatat, backup/restore
- **Hasil akun format CEK AKUN** — Remarks, Domain, ISP/City, Expired,
  link TLS (443), non-TLS (80), dan gRPC

## Instalasi

Satu perintah (tempel sekali, lalu jawab pertanyaan instalasi):

```bash
apt update && apt install -y git && git clone https://github.com/roodyzain7/roodyzain-vpn.git && cd roodyzain-vpn && bash setup.sh
```

Masukkan domain saat diminta (DNS domain harus sudah mengarah ke IP VPS).
Opsional: `RZ_INSTALL_BADVPN=1 bash setup.sh` untuk membangun BadVPN dari
source (butuh beberapa menit). Setelah selesai, buka menu:

```bash
menu
```

Instal ulang script `project/` dari folder repo (mis. setelah update):

```bash
bash menu.sh
```

Uninstall:

```bash
bash uninstall.sh
```

## Menu

```
[1] Kelola SSH          [5] Kelola Shadowsocks
[2] Kelola VMess        [6] Features
[3] Kelola VLess        [7] Status & Restart Service
[4] Kelola Trojan       [x] Keluar
```

Tiap submenu protokol: 1 Buat Akun, 2 Trial, 3 Perpanjang, 4 Hapus,
5 Cek Akun. Features: limit IP, limit IP SSH, kuota, autokill, cek expired,
backup/restore, ganti domain, bersihkan log, restart semua service.

## Struktur repo

```
setup.sh            installer utama
menu.sh             pasang ulang project/* ke /usr/bin dari repo lokal
uninstall.sh        uninstall
project/            script akun + menu (dipasang ke /usr/bin)
  rzlib             pustaka bersama (DB, edit config Xray, pembuat link)
  menu, menussh, menuvmess, menuvless, menutrojan, menushadowsocks
  addssh, addvmess, addvless, addtrojan, addss (+ trial/dell/renew/check)
  features, limitip, limitipssh, quota, autokill, sshquota, exp, exp-warning,
  logclear, backup, manage-hostnames
fodder/             config yang dipasang setup.sh
  Haproxy/haproxy.cfg
  nginx/nginx.conf, nginx/xray.conf
  xray/xray.json    template config gabungan (placeholder diganti setup.sh)
  websocket/ws-stunnel   SSH-WS (WibuTunnel, atas izin pemilik; PROXY v2 + catat IP klien)
  systemd/*.service ws, xray, badvpn-7100/7200/7300, udp-custom
  dropbear/dropbear, examples/banner, sysctl/bbr.conf,
  openvpn/server.conf
```

## Port

| Layanan | Port |
|---|---|
| HAProxy | 80, 443, 8080 |
| Xray WS | 10001 vmess, 10002 vless, 10003 trojan, 10004 ss |
| Xray gRPC | 10005 vmess, 10006 vless, 10007 trojan, 10008 ss |
| Nginx | 1010 (WS), 1013 (gRPC), 8080 (ACME) |
| SSH-WS (ws-stunnel) | 10015, path `/rzssh` |
| SlowDNS (dnstt-server) | 53 UDP |
| SSH / Dropbear | 22 / 109, 143 |
| OpenVPN | 1194 TCP |
| Hysteria2 | 443 UDP |
| BadVPN / UDP | 7100, 7200, 7300, 7400, 7500, 7600 |

## State di server

- Domain: `/etc/xray/domain` — database akun:
  `/etc/xray/{vmess,vless,trojan,shadowsocks,ssh}/.{proto}.db`
  (baris `### <user> <YYYY-MM-DD> <id>`)
- Trial: `/etc/xray/<proto>/.trial.db` (`### <trial-xxxxxx> <epoch> <id>`)
- Config: `/etc/xray/config.json` — sertifikat: `/etc/haproxy/roodyzain.pem`
- Limit IP SSH: `/etc/xray/limitipssh.db` (`<user> <batas>`; 0/absen =
  bebas) = batas SESI BERSAMAAN, ditegakkan `autokill` tiap 5 menit
  (hitung sesi aktif lalu putuskan yang berlebih; sesi dihitung dari
  `ps` untuk OpenSSH dan auth.log + `ss` untuk Dropbear — `who` tidak
  dipakai karena sesi VPN tidak tercatat di utmp). Trial SSH dibatasi
  1 sesi. Kuota SSH (`/etc/xray/ssh/.quota.db`, `<user> <GB>`) hanya
  tercatat sebagai batas dan ditampilkan (`checkssh`, `sshquota
  status`); TIDAK ditegakkan byte-per-byte — itu butuh pencatatan
  trafik per-user dan sengaja tidak dipasang agar VPS 1 CPU / 1 GB
  tetap ringan (keputusan 9 Des 2026). Kunci akun karena kuota
  dilakukan manual lewat `lockssh`.
- Cron: `/etc/cron.d/roodyzain` (exp + autokill + `fix --auto` tiap 5 menit,
  logclear harian, backup mingguan, renew acme.sh jam 01:00).
  `fix --auto` memeriksa service, me-restart yang OFF, dan mengirim SATU
  notifikasi Telegram ke pemilik bila ada perubahan (service baru OFF atau
  ada yang berhasil diperbaiki); daftar gagal yang sudah dinotifikasi
  disimpan di `/etc/xray/autofix-state` supaya tidak spam.

## Catatan / keterbatasan

- **Belum diuji live di VPS.** Yang sudah diverifikasi: `bash -n` semua
  script, `py_compile` ws-stunnel, validasi JSON config, uji fungsional
  tambah/hapus client Xray di /tmp, dan smoke test `menu`. Uji instalasi
  nyata di VPS tes dulu sebelum dipakai di server produksi.
- **BadVPN** tidak ada di repo Ubuntu 20.04/22.04 dan tidak ada rilis biner
  resmi yang terverifikasi — jalannya build dari source
  (ambrop72/badvpn), opt-in via `RZ_INSTALL_BADVPN=1`. Tanpa itu, unit
  BadVPN terpasang tapi tidak dinyalakan.
- **udp-custom** diunduh dari proyek http-custom dengan SHA-256 yang
  dicatat di `setup.sh`. Bila upstream merilis build baru, checksum bisa
  berubah dan instalasi udp-custom dilewati dengan peringatan — perbarui
  checksum di `setup.sh`.
- **OHP / ohpserver** (tunnel OpenVPN/SSH lewat HTTP) tidak dibundel
  karena tidak ada biner yang terverifikasi. OpenVPN jalan langsung di
  1194/TCP; SSH mentah bisa lewat 80/443 (payload `SSH-2.0` di HAProxy)
  dan SSH-WS lewat path `/rzssh`.
- **Kuota** dihitung dari jumlah koneksi/IP di access log sebagai
  pendekatan — Xray access log tidak mencatat byte per user.
- **Limit IP** hanya mencatat peringatan ke log, tidak menghapus akun
  otomatis. Penghapusan hanya lewat `exp` (kedaluwarsa).
- Satu UUID awal yang sama dipakai di semua inbound saat instalasi;
  tiap akun baru mendapat UUID/password sendiri.
