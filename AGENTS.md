# AGENTS.md — ROODYZAIN VPN Panel

Aturan kerja repo ini. Baca sebelum mengedit.

## Prinsip

- Kode original dari nol. JANGAN salin kode sc-vpn / DeemXray / ARISCTUNNEL
  verbatim. Boleh meniru alur, nama menu, dan struktur direktori.
- TIDAK ADA bot Telegram, phone-home, atau kredensial hardcode — di repo
  maupun di script hasil instalasi.
- Pengecualian (keputusan pemilik, 8 Des 2026): installer `setup.sh`
  diproteksi password instalasi. Yang disimpan hanya HASH SHA-256
  password (bukan password-nya); password asli hanya diketahui pemilik.
  Dicek di awal instalasi, 3x salah -> berhenti. Lupa password =
  buat password + hash baru, ganti `RZ_INSTALL_PASS_HASH` di setup.sh.
- Pengecualian (keputusan pemilik, 8 Des 2026): notifikasi Telegram
  opsional — hasil pembuatan akun dikirim ke bot Telegram MILIK pemilik
  (rz_tg_send di rzlib, config /etc/xray/telegram.conf mode 600).
  Token & chat ID dikonfigurasi pemilik sendiri lewat `settelegram`,
  bisa dimatikan (TG_ENABLED=0). Tidak ada data yang dikirim ke pihak
  lain selain api.telegram.org. Token TIDAK PERNAH ditulis ke repo.
- Repo hanya berisi Bash + file config teks. Biner helper (Xray core,
  udp-custom) diunduh dari proyek upstream-nya saat instalasi, dengan
  checksum bila tersedia. Jangan bundel biner hasil compile di repo.
- Pengecualian (keputusan pemilik, 9 Des 2026): binary Xray 26.11.9
  custom yang mendukung DNSTT (SlowDNS) dibundel di repo sebagai base64
  dipecah 5 bagian (`fodder/xray/xray-dnstt.b64.part00`–`part04`,
  SHA-256 dicatat di setup.sh) — supaya instalasi mandiri tanpa
  bergantung ke VPS lain / ke Muse. Xray resmi TIDAK mendukung DNSTT.
  setup.sh merangkai bagian-bagian itu, memverifikasi checksum sebelum
  memakai binary ini; bila gagal, instalasi lanjut pakai Xray resmi
  (SlowDNS tidak aktif). Binary resmi disimpan sebagai xray.official.
  (Satu file base64 utuh 12,9 MB terlalu besar untuk push-files —
  batas request — makanya dipecah.)
- SlowDNS cara sg1 (keputusan pemilik, 11 Des 2026): DNSTT bawaan Xray
  (`vless-dnstt`) DIHAPUS — 3 inbound DNSTT tidak bisa berbagi UDP 53
  (Xray gagal start, `bind: address already in use`). Penggantinya:
  dnstt-server 1FTunnel pegang UDP 53, HC didelegasikan ke loopback
  Go 127.0.0.1:5301, sslh 127.0.0.1:2222 (SSH -> Dropbear 2223,
  lain -> mux 10089), Xray inbound `vless/vmess/trojan-slowdns`
  (10086/10087/10088) + `slowdns-mux` dokodemo-door (10089, sniffing).
  Binary dnstt-server + slowdns Go TIDAK dibundel ke repo (lisensi
  NEXUS); operator menyalin sendiri dari VPS NEXUS-nya, installer
  memverifikasi SHA-256. Template service ada di
  `fodder/slowdns-1ftunnel/`; installer otomatisnya BELUM dibangun
  (fresh install dari repo belum memasang dnstt-server/sslh).
  `setslowdns` mengganti domain HC di kedua service systemd (bukan
  lagi di config Xray). Output akun menampilkan seksi SlowDNS HC
  (Type NULL) + 1FTunnel (Type 1F) di VLESS/VMess/Trojan/SSH.

## Struktur & konvensi

- `setup.sh` = installer; `menu.sh` = pasang ulang `project/*` dari repo
  lokal (tanpa download); `uninstall.sh` = uninstall.
- `project/` = script yang dipasang ke `/usr/bin` (tanpa ekstensi).
  `project/rzlib` = pustaka bersama — semua script akun me-source-nya.
- `fodder/` = config yang disalin setup.sh ke sistem (HAProxy, Nginx,
  Xray, systemd, Dropbear, OpenVPN, banner, sysctl).
- State di server: `/etc/xray/` (domain, config.json, DB per protokol),
  `/var/log/xray/`, `/etc/haproxy/roodyzain.pem`.
- DB: `### <user> <YYYY-MM-DD> <id>`; trial: `### <trial-xxxxxx> <epoch> <id>`.
- Config Xray: SATU file `/etc/xray/config.json`, inbounds bertag
  (`vmess-ws`, `vless-ws`, `trojan-ws`, `ss-ws`, `*-grpc`,
  `vless/vmess/trojan-slowdns`, `slowdns-mux`),
  marker `// __RZ_CLIENTS__` di tiap array clients.
- Port: Xray 10001–10008, nginx 1010/1013, ws-stunnel 10015 (path `/rzssh`),
  HAProxy 80/443/8080, SlowDNS 53 (dnstt-server), SSH 22, Dropbear 109/143, OpenVPN 1194,
  BadVPN/UDP 7100–7300.
- Variabel path di rzlib memakai `${VAR:-default}` supaya bisa di-override
  saat pengujian (mis. `RZ_XRAY_DIR=/tmp/...`).

## Verifikasi sebelum selesai

- `bash -n` semua file Bash; `python3 -m py_compile fodder/websocket/ws.py`.
- Validasi `fodder/xray/xray.json` dengan python3 setelah menghapus baris
  `//` (marker bukan JSON valid).
- Uji fungsional tambah/hapus client di /tmp (RZ_XRAY_DIR menunjuk /tmp),
  JANGAN menulis ke /etc/xray mesin pengembangan.
- Validasi config 2026-12-06 (Muse, binary asli): `haproxy -c` lolos dan
  `nginx -t` sukses untuk config di fodder/ — jadi config bukan penyebab
  gagal saat instalasi dites. Routing SSH-WS sudah benar: aturan path
  /rzssh dicek SEBELUM aturan WebSocket umum (pelajaran dari perbaikan
  SSH-WS sc-vpn 2026-12-06).
- JANGAN instal di VPS mana pun dan JANGAN push ke GitHub tanpa perintah
  eksplisit dari pemilik repo.
- Bila menambah unduhan upstream baru, catat URL + checksum di setup.sh
  dan di README.md.
