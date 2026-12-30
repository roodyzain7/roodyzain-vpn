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
- Pengecualian (keputusan pemilik, 9 Des 2026): binary Xray custom
  yang mendukung DNSTT (SlowDNS) dibundel di repo sebagai base64
  dipecah 15 bagian (`fodder/xray/xray-dnstt.b64.part00`–`part14`,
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
  Binary dnstt-server + slowdns Go DIBUNDEL ke repo sebagai base64
  dipecah bagian (`fodder/slowdns-1ftunnel/*.b64.part*`, pola Xray
  custom; keputusan pemilik 14 Des 2026 — menggantikan keputusan lama
  "tidak dibundel (lisensi NEXUS), operator menyalin sendiri").
  Installer merangkainya bila binary belum ada dan memverifikasi
  SHA-256 binary-nya (dnstt f23b4453..., slowdns/HC 4a455c89...).
  Binary Surya loopback (upload pemilik, SHA f8512d73...) ikut
  DIBUNDEL 28 Des 2026 atas perintah pemilik ("kan tinggal push")
  supaya fresh install lengkap HC+Surya+DNSTT: bagian
  `slowdns-surya.b64.part00-14` + template
  `slowdns-surya-loopback.service`, domain fresh `surya.<domain>`,
  binary/keypair/domain lama di-preserve (existing beda SHA tidak
  ditimpa, pola HC).
  setup.sh Section 15b menyalin template + bagian bundel ke
  /usr/share/roodyzain/slowdns-1ftunnel/ supaya `fix` / Features [16]
  bisa pasang ulang tanpa repo lokal. Template service ada di
  `fodder/slowdns-1ftunnel/`; installer otomatisnya
  `project/install-slowdns-1ftunnel` (12 Des 2026).
  `setslowdns` mengganti domain HC di kedua service systemd (bukan
  lagi di config Xray). `setnameserver` (Features [13], 12 Des 2026)
  mengganti ketiga nameserver sekaligus (HC + x1ft + ns1ft) — untuk
  kasus lupa isi nameserver pas install. Output akun menampilkan seksi SlowDNS HC
  (Type NULL) + 1FTunnel (Type 1F) di VLESS/VMess/Trojan/SSH.
- `sitestat` Timeline (menu [4] di sitestat, permintaan pemilik 12 Des
  2026): tebakan lebih konkret — per domain tampil jumlah koneksi,
  jam pertama-terakhir WIB + durasi + label (aktif terus / tersebar /
  sentuhan singkat / sebentar), dalam jendela N menit terakhir
  (default 60). CLI: `sitestat timeline [user] [menit]`. Jam log
  server (CST) dikurangi 1 jam jadi WIB. PELAJARAN: timestamp log
  ada mikrodetik (HH:MM:SS.xxxxxx) — hitung detik harus buang
  mikrodetik dulu (`split(t[3], s, ".")`), kalau tidak angka desimal
  masuk aritmatika bash dan error (ditemukan + diperbaiki 12 Des).
  Di-push commit 6c1b26ac.
- `tuneslowdns` (menu Features [15], permintaan pemilik 12 Des 2026):
  tuning + perbaikan SlowDNS mandiri — lihat buffer UDP + status
  service, perbaiki buffer ke rekomendasi cap 416KB (212992)
  + restart SlowDNS, atau atur buffer custom (max MB + default KB).
  Menulis ke /etc/sysctl.d/dnstt.conf (diproses terakhir, menang) +
  /etc/sysctl.d/99-roodyzain.conf bila ada, lalu sysctl --system +
  restart slowdns-1ftunnel + slowdns-hc-loopback. Dibuat setelah
  SlowDNS 182 sering RTO karena buffer 25MB (bufferbloat).
- SlowDNS RTO = buffer UDP 25MB (bufferbloat), BUKAN server berat
  (ditemukan 12 Des 2026, VPS 182): server idle (load 0.06, dnstt
  0.3% CPU, RcvbufErrors 0) tapi SlowDNS sering RTO. Penyebab: buffer
  UDP 25MB (rmem_max/default 26214400) bikin paket DNS antre lama di
  kernel sebelum diproses — klien keburu timeout lalu kirim ulang,
  antrean makin numpuk. Perbaikan awal samakan sg1 4MB/256KB, lalu
  22 Des 2026 tes HP Saitama: buffer 4MB pun terasa lebih berat,
  yang enak 416KB — semua VPS (109/noob/233/182/sg1) disamakan cap
  rmem/wmem max+default 212992 (kernel menggandakan, ss rb/tb
  425984), restart slowdns agar socket baru pakai buffer baru.
  JANGAN naikkan lagi tanpa tes HP baru. setup.sh fallback +
  fodder/sysctl/dnstt.conf + tuneslowdns sudah cap 212992, dan
  setup/tuneslowdns menulis zz-roodyzain-udp-buffer.conf yang
  diproses TERAKHIR (urut abjad) supaya menang dari bbr.conf 16MB.
- Audit install ulang anti-gantung (12 Des 2026, di-push 33fcbc45):
  semua curl unduhan pakai --max-time; apt non-interaktif + -y;
  tidak ada prompt `read` setelah pilihan mode; `getent hosts`
  (cek domain) dibungkus `timeout 10` supaya DNS lambat/mati tidak
  menggantung instalasi. `systemctl enable/restart` service inti
  sengaja tetap gagal-berhenti (fail fast) bila service tidak bisa
  jalan — instalasi rusak lebih baik berhenti jelas daripada lanjut
  diam-diam.
- Install 2 pilihan (setup.sh, permintaan pemilik 12 Des 2026):
  setelah password + domain terkumpul, setup.sh menanyakan cara
  instalasi: [1] di balik layar (background, default) atau [2] manual
  (foreground). Background: setup.sh dijalankan ulang dengan
  --background-run di screen (bila ada) atau nohup+setsid, jadi SSH /
  internet putus pun instalasi terus berjalan sampai selesai. Domain
  dibawa lewat env RZ_DOMAIN / RZ_DOMAIN_DNSTT / RZ_REPO_DIR; prompt
  password + domain dilewati di mode background. Output dicatat ke
  /var/log/roodyzain-install.log (tee) + tampil di screen. Pantau:
  `tail -f /var/log/roodyzain-install.log`, selesai dicek lewat
  `grep -E 'INSTALASI SELESAI|GAGAL'`. `screen` ditambahkan ke daftar
  apt (belum ada sebelumnya). Anti-gantung: semua curl unduhan kini
  pakai --max-time (bootstrap/Xray/acme 120 dtk, udp-custom/hysteria
  60 dtk); curl IP/kota/ISP sudah --max-time 10. Setelah pilihan mode
  tidak ada lagi prompt `read` — instalasi non-interaktif penuh.
  Teruji: bash -n OK; detach nohup+setsid terbukti jalan sampai
  SELESAI walau shell induk mati; parsing --background-run teruji
  (env lengkap OK, tanpa RZ_DOMAIN gagal jelas).
- `logclear --auto` (cron tiap jam, permintaan pemilik 12 Des 2026):
  buang baris log Xray yang lebih tua dari 24 jam, sisanya
  dipertahankan — log selalu berisi 24 jam terakhir saja. Banding
  string timestamp `YYYY/MM/DD HH:MM:SS` (format zero-padded, jadi
  aman dibanding leksikografis). Baris tanpa timestamp dipertahankan.
  Truncate-in-place (cat tmp > log) supaya inode tetap dan Xray terus
  menulis ke file yang sama. Mode interaktif tanpa argumen (menu
  Features [8]) tetap kosongkan semua log. Cron lama (kosongkan semua
  tiap tengah malam) diganti `0 * * * * root /usr/bin/logclear --auto`.
- `sitestat` (menu Features [14], permintaan pemilik 12 Des 2026):
  lihat situs yang dikunjungi buyer dari access log Xray — domain/IP
  tujuan + akun (email). Untuk HTTPS hanya domain yang kelihatan,
  bukan isi halaman / URL lengkap (terenkripsi). Menu: [1] 15 situs
  teratas (semua user), [2] situs per user, [3] koneksi per user,
  [4] Timeline — jam pertama-terakhir (WIB) + durasi + jumlah
  koneksi per domain dalam jendela terakhir (default 60 menit),
  dengan label aktif terus / tersebar / sentuhan singkat / sebentar,
  supaya tebakan "tadi buka apa" lebih konkret dari sekadar hitungan.
  Jam log server (CST, +1 jam) dikurangi 1 jam jadi WIB di timeline.
  CLI: `sitestat top`, `sitestat top <user>`, `sitestat user`,
  `sitestat timeline [user] [menit]`.
  Hanya baris 'accepted' yang dihitung; 'rejected' diabaikan.
  Log bisa dioverride pakai LIMITIP_ACCESS_LOG / RZ_XRAY_ACCESS_LOG.
  Data sensitif — pakai seperlunya saja.
- Inbound *-ws-proxy + limitip v2 (keputusan pemilik, 12 Des 2026):
  access log Xray hanya berisi 127.0.0.1 karena koneksi WS masuk lewat
  HAProxy -> nginx -> Xray, sehingga IP asli pembeli tidak terlacak.  Perbaikannya: 4 inbound `*-ws-proxy` (vmess 10101, vless 10102,
  trojan 10103, ss 10104) dengan `acceptProxyProtocol: true` di
  streamSettings, dan HAProxy merute path PERSIS /vmess /vless /trojan
  /ss-ws LANGSUNG ke backend *-ws-proxy (send-proxy), bypass nginx.
  Path harus PERSIS supaya /vmess-httpupgrade dan /vmess-xhttp TIDAK
  ikut ke sini (tetap ke nginx 1010). nginx standar TIDAK BISA kirim
  PROXY protocol ke upstream (tidak ada directive proxy_protocol di
  http proxy module) — jangan coba lagi. Inbound WS lama (10001-10004)
  TETAP ADA untuk dnstt-server SlowDNS 1FTunnel yang konek langsung
  tanpa PROXY — SlowDNS tidak boleh mati. Klien disinkronkan otomatis
  ke mirror-nya oleh rz_xray_add/rz_xray_del (rzlib, `_rz_ws_mirror`);
  bila mirror belum ada (install lama), tambah utama tetap berhasil.
  Migrasi install lama: `rz-migrate-ws-proxy` (tambah inbound +
  ubah HAProxy + kembalikan nginx WS bila sempat diubah + salin klien,
  lalu reload haproxy + restart xray).
  `limitip` v2 memantau IP per user dari access log dalam jendela
  WINDOW_MIN menit (default 10), IP localhost/privat tidak dihitung,
  dan menindak hanya bila lebih batas di PERSIST_CHECKS pindai
  berturut-turut (default 2, tahan ganti IP mode pesawat). Bila
  AUTO_LOCK=1, akun dikunci otomatis (UUID dihapus dari semua inbound,
  DB tetap ada; buka kunci: `limitip unlock <user>`). Notifikasi
  Telegram via rz_tg_send (opsional, bisa dimatikan). Batas per user di
  /etc/xray/limitip.db, batas default IP_LIMIT di /etc/xray/limitip.conf
  (default 2). Cron `limitip scan` tiap 5 menit. HTTPUpgrade/XHTTP/gRPC
  belum lewat PROXY (log-nya masih 127.0.0.1, belum dimonitor IP-nya).

- `rz_ssh_slowdns_block` (rzlib, 12 Des 2026, di-push 4961021f): seksi
  "SSH DNSTT (DNS TUNNEL)" untuk detail SSH — config HTTP Custom
  `domain:53@user:pass` + Nameserver/DNS Server/Public Key/Type NULL,
  lalu seksi 1FTunnel SSH (ns1ft, Type 1F). Diam bila SlowDNS belum
  terpasang; baris config dilewati bila password kosong. PELAJARAN:
  `detailssh` lokal sejak 10 Des memanggil fungsi ini padahal fungsinya
  belum pernah ditulis — panggilan yatim, tidak ketahuan karena Bash
  hanya error "command not found" lalu lanjut. Jangan push panggilan
  tanpa definisi; cek `grep -rn` definisi dulu sebelum push.
- Status integrasi 3 fitur baru 12 Des 2026: ketiga script sudah ada di
  repo + dites mock; wiring setup.sh (Section 15b + cron 03:30) dan
  entri menu Features [16]/[17] SUDAH diterapkan ke file (bash -n
  lolos semua). Belum di-push ke GitHub, belum dipasang ke VPS mana
  pun — menunggu persetujuan pemilik.
- `install-slowdns-1ftunnel` (project/, menu Features [16], permintaan
  pemilik 12 Des 2026): auto-install SlowDNS cara sg1 di fresh install
  maupun VPS yang sudah terinstall — dnstt-server 1FTunnel (UDP 53) +
  slowdns Go loopback 127.0.0.1:5301 + sslh 127.0.0.1:2222. Langkah:
  (1) cek binary dnstt-server + verifikasi SHA-256
  f23b4453a07c128f130e3a01ad01bf63b172897ffa72f9df9a951f930c331b24
  (v1.20260501.0+sc-fast28) dan binary slowdns Go ada + bisa dieksekusi
  — bila tidak lolos, SlowDNS DILEWATI dengan peringatan jelas, exit 0,
  instalasi utama tetap jalan; (2) apt install sslh (non-interaktif,
  timeout 300); (3) pindah Dropbear internal 127.0.0.1:2222 ->
  127.0.0.1:2223 di /etc/default/dropbear (backup sekali, idempotent)
  + restart dropbear; (4) keypair FRESH per VPS (dnstt-server -gen-key
  + slowdns -gen-key, masing-masing -privkey-file server.key
  -pubkey-file server.pub; yang sudah ada TIDAK dibuat ulang);
  (5) salin 2 template service dari fodder/slowdns-1ftunnel/ (atau
  /usr/share/roodyzain/slowdns-1ftunnel/ — disalin setup.sh Section
  15b supaya bisa dipanggil ulang dari menu), ganti placeholder;
  (6) sslh: RUN=yes, --listen 127.0.0.1:2222 --ssh 127.0.0.1:2223
  --anyprot 127.0.0.1:10089; (7) verifikasi kedua service aktif +
  UDP 53 mendengarkan + inbound vless/vmess/trojan-slowdns +
  slowdns-mux ada di config Xray — gagal = penyebab ditampilkan
  jelas, exit 1. TIDAK menambah inbound Xray (sudah ada di template
  fodder/xray/xray.json). CLI: tanpa argumen = interaktif (tanya
  domain + konfirmasi), `--auto` = non-interaktif untuk setup.sh
  (domain dari env RZ_SLOWDNS_DOMAIN/RZ_DOMAIN atau file
  /etc/xray/slowdns-domain dan /etc/xray/domain).
- Nama x1ft/ns1ft diturunkan dari domain utama dengan logika STRIP
  yang sama seperti live 182 dan contoh setnameserver:
  do.roodyzain.web.id -> x1ft-do.roodyzain.web.id /
  ns1ft-do.roodyzain.web.id (template memakai bentuk titik
  x1ft.__RZ_DOMAIN__ hanya sebagai placeholder, diganti penuh).
- Bind UDP 53: installer memakai -udp 0.0.0.0:53 (template). Live 182
  memakai 10.3.0.6:53 (IP internal NAT Tencent VPS itu) — alamat itu
  spesifik per VPS dan tidak bisa diketahui saat fresh install;
  0.0.0.0:53 mengikat semua interface termasuk alamat internal NAT,
  jadi jalan di VPS NAT maupun non-NAT. setup.sh sudah membebaskan
  0.0.0.0:53 dari systemd-resolved.
- SHA-256 binary slowdns Go (HC loopback) SUDAH tercatat + diverifikasi
  sejak 14 Des 2026 (4a455c89..., dicatat saat binary dibundel ke repo;
  sebelumnya kekurangan terbuka: tidak tercatat). BUG FLAG DITEMUKAN + DIPERBAIKI 12 Des 2026 (uji
  nyata di host Ubuntu 24.04, bukan mock): binary asli pakai `-gen-key`
  (bukan `-genkey`), dan tanpa `-privkey-file server.key -pubkey-file
  server.pub` dia hanya print ke stdout tanpa membuat file — installer
  lama selalu gagal di langkah keypair di fresh install nyata. Mock test
  tidak menangkap ini karena binary dummy ditulis mengikuti flag yang
  salah. PELAJARAN: binary dummy di tes harus meniru perilaku binary
  asli (termasuk flag + cara tulis file), dan mode tes installer
  (RZ_TEST_MODE=1) hanya melewati apt/systemctl/ss — tulis file tetap
  ke path ASLI kecuali di-override env RZ_*_DIR (uji mock saya sempat
  menulis key dummy + unit file + /etc/default/sslh ke host).
  Format config sslh (--anyprot di Debian 12) dan konek HP masih butuh
  uji VPS segar, tapi langkah keypair + service + UDP 53 sudah teruji
  nyata di host (lihat "Uji nyata" di bawah).
- Tes mock SlowDNS auto-install 12 Des 2026 (harness
  /tmp/rz-test1-run-tests.sh, semua path di-override ke /tmp,
  RZ_TEST_MODE=1 lewati apt/systemctl/ss): 32/32 lolos — (a) binary
  tidak ada -> lewati exit 0; (b) SHA salah -> ditolak exit 0;
  (c) SHA benar -> service tergenerate (placeholder terganti
  strip-form, tanpa sisa __RZ_), Dropbear 2222->2223, keypair
  terbentuk, sslh config benar; (c2) jalankan ulang idempotent
  (dropbear + keypair tidak berubah); (d) config Xray tanpa inbound
  slowdns -> verifikasi gagal exit 1 dengan penyebab jelas.
  BELUM teruji: instalasi di VPS segar (konek HP; format config sslh
  --anyprot di Debian 12). Langkah apt sslh + systemctl nyata +
  -gen-key binary asli + UDP 53 nyata SUDAH teruji di host 12 Des 2026
  (lihat "Uji nyata" di bawah).
- Uji nyata SlowDNS auto-install 12 Des 2026 (host Ubuntu 24.04,
  systemd jalan, binary asli, apt + systemctl + gen-key nyata):
  wadah nspawn/debootstrap TIDAK BISA di VM ini (kernel blokir mount
  sysfs/proc/bind, bahkan di user namespace) — uji langsung di host.
  Temuan: (1) apt-get update dingin kena timeout 300 dtk (egress host
  ~100KB/s + mirror cogentco macet) — installer gagal BERSIH (exit 1,
  pesan jelas, bisa diulang; setup.sh 15b menangkap dengan peringatan,
  instalasi utama tetap jalan); hapus cogentco dari ubuntu.sources ->
  apt 12 dtk. Di VPS Tencent apt biasanya 10-30 dtk, timeout 300 dtk
  cukup. (2) BUG -genkey (lihat di atas) — setelah diperbaiki installer
  exit 0 dalam 8,6 dtk. (3) Verifikasi independen: 3 service aktif,
  UDP 53 dipegang dnstt-server, keypair asli 65 byte (server.key mode
  400), domain strip-form, 0 placeholder, sslh config benar, jalankan
  ulang idempotent (exit 0, keypair tidak berubah). (4) Di Ubuntu 24.04
  apt install sslh ikut menarik apache2 (tidak jalan karena policy-rc.d
  menolak start); di Debian 12 perlu dicek apakah sslh juga menarik
  apache2 — kalau apache2 sampai jalan dan pegang port 80 bisa bentrok
  dengan HAProxy.
- `selfupdate` (menu Features [17], permintaan pemilik 12 Des 2026):
  update script ROODYZAIN dari tarball main GitHub — aman + backup +
  rollback. Tidak ada penanda versi/commit di VPS, jadi update dideteksi
  dengan membandingkan ISI file: tarball diunduh ke /tmp, project/*
  tarball dibandingkan dengan yang terpasang di /usr/bin (cmp).
  Alur: (1) curl -fsSL --max-time 120 unduh tarball ke /tmp, gagal ->
  batal, tidak ada yang berubah; (2) ekstrak ke /tmp, tampilkan file
  BERBEDA (akan diganti) + BARU; bila tidak ada yang beda -> "sudah
  terbaru"; (3) verifikasi `bash -n` SEMUA file baru yang akan disalin
  — SATU saja gagal -> BATAL total, tidak ada file yang disalin;
  verifikasi dilakukan SEBELUM backup, supaya update gagal tidak
  meninggalkan direktori backup yang membingungkan; (4) backup file
  lama yang akan diganti ke /root/roodyzain-backup-YYYYMMDD-HHMMSS/
  (satu direktori per update, berisi file lama + MANIFEST.txt: WAKTU,
  SUMBER, seksi DIGANTI:/BARU:, SETUP=tidak/diganti/baru); (5) baru
  salin file project/* yang berbeda ke /usr/bin (cp -p + chmod +x);
  (6) ringkasan + tawarkan rollback (interaktif). fodder/* TIDAK
  PERNAH disentuh. setup.sh HANYA bila operator memilih ya saat
  ditanya (default TIDAK; di VPS biasanya di /root/setup.sh).
  Bila hanya setup.sh yang berbeda (project/* sudah sama), update
  tetap masuk alur dan menanyakan setup.sh — tidak langsung
  "sudah terbaru".
- Mode CLI `selfupdate`: tanpa argumen = menu interaktif ([1] cek,
  [2] update, [3] rollback, [0/x] kembali); `check` = unduh +
  bandingkan saja, TIDAK mengubah apa pun, kode keluar 0 = sudah
  terbaru, 2 = ada update, 1 = error (cocok untuk cron);
  `update` = update penuh non-interaktif, WAJIB env
  RZ_SELFUPDATE_AUTO=1 (tanpa itu ditolak) — tetap backup + bash -n
  dulu; `rollback [nama-backup]` = kembalikan file dari backup
  (tanpa nama: pilih dari daftar bila interaktif, atau tampilkan
  daftar bila bukan TTY). Rollback: kembalikan file DIGANTI dari
  backup, HAPUS file yang dulu BARU, kembalikan/hapus setup.sh
  sesuai manifest, lalu verifikasi bash -n hasil restore.
- Cron: `selfupdate update` otomatis TIDAK disarankan tanpa
  pengawasan — update mengganti script yang sedang berjalan dan bila
  ada bug di repo, semua perintah ikut berubah. Yang disarankan:
  cron hanya `selfupdate check`, update tetap manual lewat menu.
  Bila tetap mau update otomatis: RZ_SELFUPDATE_AUTO=1 dan pantau
  hasilnya. setup.sh di mode auto hanya ikut bila
  RZ_SELFUPDATE_INCLUDE_SETUP=1.
- Override pengujian selfupdate (konvensi ${VAR:-default}):
  RZ_TARBALL_URL, RZ_BIN_DIR, RZ_BACKUP_ROOT, RZ_SETUP_DEST,
  RZ_SELFUPDATE_AUTO, RZ_SELFUPDATE_INCLUDE_SETUP. Harness mock di
  /tmp (bukan bagian repo): tarball file:// lokal + direktori bin
  tiruan.
- PELAJARAN (ditemukan saat tes mock selfupdate, 12 Des 2026): pola
  awk `/^[A-Z][A-Z0-9_]*[=:]` GAGAL "unterminated regexp" di awk
  sistem — `[=:` dibaca sebagai awal equivalence class POSIX
  `[=...=]`. Jangan pakai `[=` di dalam bracket expression awk;
  parser manifest (_manifest_section) kini pakai dua pola terpisah
  `/^[A-Z][A-Z0-9_]*=/` dan `/^[A-Z][A-Z0-9_]*:$/`. Bug ini sempat
  lolos karena error awk dibuang ke /dev/null dan ringkasan tampil
  kosong — harness kini mengasersi isi ringkasan ("- <file>",
  "File lama dikembalikan: N").
- Menimpa script yang sedang jalan (selfupdate): setelah salin,
  proses lama diganti (exec) dengan script BARU untuk menampilkan
  ringkasan (mode internal --pasca-update / --pasca-rollback) —
  supaya proses lama tidak terus membaca file script yang sudah
  ditimpa di tengah jalan. /tmp kerja dibersihkan manual sebelum
  exec (trap EXIT tidak jalan saat exec).
- Teruji selfupdate (mock /tmp, 12 Des 2026, 46 asersi LULOS):
  check (keluar 2, tanpa ubah apa pun), update auto (salin + backup +
  manifest benar, setup.sh tidak ikut), syntax rusak -> BATAL total
  tanpa salin dan tanpa backup baru, rollback (file lama kembali +
  file baru dihapus + setup.sh kembali), tidak ada beda -> "sudah
  terbaru" (keluar 0), update interaktif + setup.sh opt-in, update
  tanpa env ditolak, menu 0 keluar, rollback tanpa backup -> pesan
  jelas.
- BELUM teruji selfupdate: tarball GitHub asli (hanya file:// mock),
  instalasi di VPS sungguhan, cron sungguhan, dan entri menu Features
  [17] (features belum diedit — snippet ada di laporan fitur).
- `backup send-telegram` (menu backup [3], CLI non-interaktif untuk
  cron, permintaan pemilik 12 Des 2026): kirim backup terbaru
  (/root/roodyzain-backup-*.tar.gz) sebagai dokumen ke Telegram
  pemilik, tiap Minggu jam 03:30 (cron terpisah dari backup lokal
  03:00). Helper baru `rz_tg_send_document <file> [caption]` di rzlib
  (sendDocument, `--max-time 60`, token/chat dari
  /etc/xray/telegram.conf, hormati `TG_ENABLED`).
- KEAMANAN backup Telegram: salinan kirim dibuat ulang TANPA
  `telegram.conf` (berisi TOKEN BOT) — diekstrak ke /tmp, semua file
  `telegram.conf` dihapus, di-tar ulang, lalu DIVERIFIKASI
  (`tar tzf | grep telegram.conf` — bila masih ada, batalkan, jangan
  kirim). Backup lokal di /root tetap berisi telegram.conf (restore
  butuh config lengkap) dan TIDAK PERNAH dihapus, apa pun hasil
  pengiriman.
- Batas Bot API 50 MB: file backup >= 49 MB (51380224 byte) tidak
  dicoba kirim, hanya peringatan + backup lokal tetap ada.
- Bila Telegram belum dikonfigurasi (config tidak ada / TG_ENABLED
  != 1 / token/chat kosong) -> pengiriman DILEWATI dengan pesan jelas,
  exit 0 (kondisi normal di VPS yang belum set Telegram), backup lokal
  tetap jalan/ada. Bila pengiriman gagal (curl gagal / API tolak) ->
  pesan jelas + exit 1, backup lokal tetap ada.
- Caption backup Telegram: "ROODYZAIN Backup Mingguan", tanggal,
  jumlah akun (baris `###` di DB `*.db` di /etc/xray), ukuran file.
- Keputusan alur backup Telegram: SATU alur utama `backup
  send-telegram` (terpisah dari `backup backup`). `backup backup
  --telegram` TIDAK dibuat — supaya backup lokal tidak pernah gagal
  hanya karena Telegram bermasalah, dan cron kirim bisa dijadwalkan
  terpisah (03:30, setelah backup 03:00).
- `rz_tg_send_document` sengaja return 1 (diam-diam) bila tidak
  dikonfigurasi — BERBEDA dari `rz_tg_send` (return 0) — karena
  pemanggil (`backup`) perlu membedakan "dilewati" dari "gagal kirim",
  dan sudah memeriksa konfigurasi sendiri (`tg_configured`) sebelum
  memanggil. Fallback fungsi yang sama ada di `backup` bila rzlib
  lama/belum ada (pola seperti di `settelegram`).
- Variabel override untuk tes backup Telegram (konvensi
  ${VAR:-default}): `RZ_BACKUP_DIR` (default /root), `RZ_TG_CONF`
  (default /etc/xray/telegram.conf), `RZ_XRAY_DIR` (default
  /etc/xray), `RZ_BACKUP_PATHS` (dipisah spasi; hanya untuk tes,
  default tiga sumber backup). `do_restore` juga memakai
  `RZ_BACKUP_DIR`.
- Cron backup Telegram (tambahkan ke setup.sh section 13, di samping
  backup lokal 03:00):
  `30 3 * * 0 root /usr/bin/backup send-telegram >/dev/null 2>&1`
- Tes backup Telegram (12 Des 2026, mock di /tmp, stub curl — TANPA
  jaringan / Telegram asli): LOLOS semua — TG_ENABLED=0 / config
  tidak ada / token kosong -> dilewati, pesan jelas, backup lokal
  tetap dibuat, exit 0; salinan kirim benar-benar tidak berisi
  telegram.conf (bukti `tar tzf`: tarball asli ada telegram.conf,
  salinan kirim tidak; DB akun tetap ikut); file backup 50 MB (mock
  sparse) -> dilewati + peringatan, curl tidak dipanggil; argumen
  curl sendDocument benar (--max-time 60, -F document=@, chat_id,
  caption); tidak ada backup -> pesan jelas, exit 1; stub curl
  exit 22 -> gagal jelas, exit 1, backup lokal utuh. Perbaikan kecil
  saat tes: `du -h` pada file sparse tampil "0" — diganti `du -h
  --apparent-size`.
- Belum teruji backup Telegram: pengiriman ASLI ke Telegram (butuh
  config Telegram asli + VPS); cron Minggu 03:30 di VPS; restore dari
  salinan kirim (jalur `etc/...` dipertahankan, tapi belum dicoba
  ekstrak ke /).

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
  (`vmess-ws`, `vless-ws`, `trojan-ws`, `ss-ws`, `*-ws-proxy`,
  `*-grpc`, `vless/vmess/trojan-slowdns`, `slowdns-mux`),
  marker `// __RZ_CLIENTS__` di tiap array clients.
- Port: Xray 10001–10014 (WS/gRPC/HTTPUpgrade/XHTTP), 10085-10089
  (api/slowdns/mux), 10101–10104 (WS-proxy, PROXY protocol),
  nginx 1010/1013, ws-stunnel 10015 (path `/rzssh`),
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

- Password akun Trojan (baru) berupa UUID, sama seperti VLESS/VMess
  (2026-12-12, permintaan pemilik): `addtrojan`/`trialtrojan` memakai
  `rz_uuid()`, bukan `rz_random_pass()`. Akun Trojan lama tetap pakai
  password lamanya. Shadowsocks tetap pakai `rz_random_pass()` (16 karakter
  alfanumerik) — jangan samakan ke UUID. Trojan pakai password karena
  protokolnya memang begitu (bukan UUID); UUID di sini hanya dipakai
  sebagai nilai password (string).

- `exp` membersihkan trial Xray (12 Des 2026, di-push —): sebelumnya
  exp HANYA hapus trial SSH + Hysteria2; trial VLESS/VMess/Trojan/SS
  (epoch di /etc/xray/<proto>/.trial.db) tidak pernah dibersihkan,
  jadi menumpuk selamanya di config (contoh: trial-t5h7ef VLESS di 182
  masih ada padahal epoch-nya sudah lewat 8 jam). Fungsi baru
  `expire_xray_trial_proto` di `exp`: baca .trial.db per protokol,
  epoch <= sekarang -> rz_xray_del dari ws/grpc + inbound tambahan
  (slowdns/httpupgrade/xhttp) + hapus dari .trial.db. Teruji mock:
  trial kedaluwarsa terhapus dari config + DB, trial aktif tetap.

- SlowDNS HC hanya untuk VLESS/SSH (13 Des 2026, 01:00 WIB): mux
  dokodemo-door 10089 tidak bisa membedakan VLESS/VMess/Trojan —
  sniffing Xray cuma kenal HTTP/TLS/QUIC/BitTorrent, jadi semua trafik
  HC jatuh ke inbound VLESS (default) dan VMess/Trojan lewat HC pasti
  gagal ("invalid request version"). Bukti log sg1: vmess-slowdns 0,
  trojan-slowdns 0, vless-slowdns 9.188 koneksi. Perbaikan: `rz_show_slowdns`
  + `rz_tg_slowdns` (rzlib) dan `slowdns_client_block` (vps-manager sg1)
  + `slowdns_proto_block` (sc-tunneling) tidak lagi menampilkan seksi HC
  (Type NULL) untuk VMess/Trojan — hanya 1FTunnel (Type 1F). VLESS dan
  SSH tetap tampil HC + 1FTunnel. Teruji mock + live (VMess aku sg1/182
  cuma tampil 1FTunnel). Di-push ROODYZAIN 248999f9 + sc-tunneling
  27b2d76d.

- Timeout anti-gantung instalasi ulang (13 Des 2026, 01:23 WIB,
  permintaan pemilik "biar tidak macet-macet"): `apt update` dan
  `apt install` di setup.sh sebelumnya TANPA timeout — bila mirror
  macet, instalasi gantung selamanya tanpa kabar. Perbaikan: `apt
  update` dibungkus `timeout 300`, `apt install` utama `timeout 900`,
  `apt install rsyslog` (Debian) `timeout 300`, masing-masing gagal
  jelas + bisa diulang bila timeout. BadVPN opsional: `apt install`
  `timeout 300` + `git clone` `timeout 120` (setup.sh) dan `git clone`
  `timeout 120` (project/udpgw, fallback tarball sudah --max-time 180).
  Sudah dicek: semua curl di setup.sh pakai --max-time, gen-dh sudah
  ada pesan progres 1-2 menit, domain background gagal jelas bila
  RZ_DOMAIN kosong, service restart fail-fast (gagal -> berhenti jelas).

- BUG `timeout ... apt` (13 Des 2026, 01:39 WIB, ditemukan saat tes
  instalasi nyata oleh pemilik): perbaikan anti-gantung sebelumnya
  menulis `timeout 300 apt update -y` / `timeout 900 apt install -y`.
  `timeout` adalah perintah eksternal — dia menjalankan /usr/bin/apt,
  BUKAN fungsi shell `apt()` di setup.sh, sehingga
  DEBIAN_FRONTEND=noninteractive + opsi Dpkg force-confdef/confold
  hilang dan dialog iptables-persistent ("Save current IPv4 rules?")
  muncul lalu menggantung instalasi background. Perbaikan: timeout
  dipindah KE DALAM fungsi `apt()` (update 300 dtk, install 900 dtk,
  panggil `apt-get` biner langsung), semua `timeout N apt` di call
  site dihapus, `export DEBIAN_FRONTEND=noninteractive` di awal
  setup.sh sebagai sabuk pengaman, dan jawaban iptables-persistent
  di-pre-seed lewat debconf-set-selections (best-effort) sebelum apt
  install. PELAJARAN: jangan pernah membungkus fungsi shell dengan
  perintah eksternal (`timeout`, `nice`, `env`, dsb) — perintah itu
  hanya melihat PATH, bukan fungsi shell.

- BUG prompt EOF — loop `while true` + `read` tanpa cek EOF muter 100%
  CPU selamanya (13 Des 2026, 18:35–19:37 WIB): `read` pada stdin yang
  habis/tertutup langsung gagal tiap kali tanpa blokir, jadi loop yang
  hanya memvalidasi isi (tanpa cek status `read`) berputar tanpa henti
  sambil mencetak pesan error. Korban pertama: `addtrojan trojantest 30`
  di 182 nyangkut 22 jam makan 1 core penuh (12–13 Des). Perbaikan:
  setiap `read` interaktif di dalam `while true` WAJIB cek status —
  `read ... || return` (di dalam fungsi) atau `read ... || exit 0`
  (script top-level). Diterapkan ke 30 file (setup.sh loop domain,
  rzlib rz_prompt_user/rz_prompt_days, menu + menussh + features +
  semua submenu + add/renew/del per protokol + edit/lock/manage).
  Teruji: stdin kosong kini berhenti <50ms di semua script, input
  normal tetap jalan. Pengecualian yang AMAN dan tidak diubah:
  `trialssh`/`trialhysteria2` (input kosong = default 60m, parse
  sukses lalu break), `read -n 1` pause (bukan driver loop — loop
  berhenti di `read` utama berikutnya), dan `read` di dalam `case`
  yang kembali ke `read` utama yang sudah diperbaiki. PELAJARAN:
  audit instalasi ulang harus mencakup SEMUA prompt `read`, bukan
  cuma apt/curl — `read` tanpa cek EOF adalah titik gantung yang
  sama bahayanya. Di-push 4e6906f5 (30 file) + rzlib 7293f5e9.

- `fix` harus bedakan "SlowDNS BELUM TERPASANG" dari "SlowDNS RUSAK"
  (13 Des 2026, VPS fresh 233): di fresh install, SlowDNS tidak
  terpasang sama sekali (binary dnstt-server + slowdns Go belum
  disalin operator, unit slowdns-1ftunnel tidak ada) — tapi `fix`
  menampilkan OFF lalu restart xray dan menyarankan `xray run -test`,
  padahal config Xray tidak salah dan restart xray tidak bisa
  menciptakan pendengar UDP 53. Perbaikan di `project/fix`: helper
  `_slowdns_never_installed()` (unit tidak ada + kedua binary tidak
  ada + config Xray tanpa inbound port 53 — cek port 53 ini yang
  mengecualikan instalasi lama DNSTT Xray); bila benar, tampil
  "BELUM TERPASANG" (bukan OFF) + cara pasang
  (`install-slowdns-1ftunnel` / Features [16]) di badan laporan
  maupun ringkasan akhir, tanpa restart xray. Jalur lama (restart
  xray bila config ADA port 53; restart slowdns bila unit ada)
  tidak berubah. Teruji mock 10/10: fresh VPS, legacy DNSTT rusak,
  unit ada tapi service mati.

- `fix` bisa install binary SlowDNS bila belum terpasang (14 Des 2026,
  permintaan pemilik "kasih fix yang bisa install binary itu"): tidak
  ada rilis publik dnstt-server 1FTunnel (hanya aplikasi Android) —
  binary harus dari salinan pemilik sendiri. Jalur utama sekarang:
  binary DIBUNDEL di repo (base64 dipecah bagian, pola Xray;
  keputusan pemilik 14 Des 2026 "Bundel ke repo seperti Xray"),
  installer merangkainya + verifikasi SHA-256 kedua binary, `fix`
  cukup menjalankan `install-slowdns-1ftunnel --auto` (output
  ditangkap ke /tmp/rz-slowdns-install.log supaya `clear` di akhir
  installer tidak menghapus laporan fix), tampilkan public key bila
  FIXED. Cadangan install lama tanpa bagian bundel: unduh binary
  dari sg1 (hosting nginx pola `/vps-manager.sh`, path acak
  `dl-<24 hex>`, URL default di dalam fix, bisa di-override env
  `RZ_SLOWDNS_DL_URL` / file `/etc/xray/slowdns-dl-url` mode 600);
  unduhan ke /tmp pakai `curl --max-time 120`, SHA-256 dnstt-server
  HARUS cocok (f23b4453...) — tidak cocok = ditolak. Bila unduhan
  cadangan gagal, `fix` tanya sekali URL lain (EOF = batal, pola
  `read ... || var=""`); terakhir cara manual. Mode `--auto` (cron)
  JANGAN PERNAH install/unduh diam-diam — hanya laporkan BELUM
  TERPASANG. Teruji mock 33/33 (10 lama + 23 baru: bundel jalan ->
  FIXED tanpa unduh; bundel tidak ada -> unduh cadangan -> FIXED;
  cadangan gagal + URL lain -> FIXED; cadangan gagal + EOF -> batal;
  SHA salah -> ditolak; --auto -> tidak install/unduh) + rakitan
  bundel asli teruji di installer (RZ_TEST_MODE, SHA cocok, keypair
  fresh terbentuk).
  PELAJARAN mock: harness harus tutup stdin (`</dev/null`) untuk
  skenario tanpa input — stdin runtime yang terbuka bikin `read`
  menggantung selamanya; hanya skenario D3 yang kirim URL lewat pipe.
- PELAJARAN blok akun (14 Des 2026): di dalam blok `ssh_block="$(...)"`,
  fungsi penampil dipanggil LANGSUNG (`rz_show_ssh_slowdns ...`), JANGAN
  dibungkus `$(...)` — `$(fungsi)` di dalam `$(...)` mengeksekusi OUTPUT
  fungsi sebagai perintah (bug addssh/trialssh: seksi SlowDNS SSH hilang
  + error "SSH: command not found"). detailssh sudah benar sejak awal.
- PELAJARAN format log Xray (14 Des 2026, VPS 233 fresh install):
  sumber koneksi di access.log punya DUA varian — `from tcp:<IP>:<port>`
  dan `from <IP>:<port>` tanpa awalan protokol (jalur PROXY protocol
  *-ws-proxy). Parser lama limitip mengasumsikan varian pertama
  (`split($4, a, ":"); ip = a[2]`), sehingga di varian kedua yang
  terambil nomor PORT: satu HP terbaca 30 "IP" dan akun terkunci
  palsu. Parser wajib: buang awalan `tcp:`/`udp:` bila ada, buang
  `:port` di akhir, sisanya IP. Di 182 bug ini tidak muncul karena
  tesnya lewat jalur yang log-nya berawalan tcp:. Tes parser harus
  mencakup kedua varian.

- Cloudflare WARP outbound (15 Des 2026, permintaan pemilik untuk VPS
  yang IP-nya kurang bagus mis. Biznet): `project/warp`, Features [18].
  wgcf (ViRb3/wgcf) diunduh dari rilis upstream saat pertama dipakai,
  akun WARP gratis didaftarkan per VPS, config akun di
  /etc/xray/warp (700/600, TIDAK masuk repo). Outbound wireguard +
  rule routing disisipkan di antara marker // __RZ_WARP_*__ di config
  Xray, rule SETELAH rule block IP privat (slowdns-mux + block tetap
  didahulukan); `warp off` melepas bersih termasuk koma sebelum blok
  bila blok elemen terakhir. Tes config `xray run -test` + rollback
  dari config.json.bak-warp bila gagal. SSH/SlowDNS tidak lewat WARP.
  Mock teruji: on/on idempoten/off/off + menu EOF.

- Domain kedua (15 Des 2026, permintaan pemilik "script ip vps pake 2
  domain"): `project/domain2`, Features [19]. Routing HAProxy tidak
  berdasarkan SNI, jadi domain kedua cukup record A ke IP VPS yang
  sama + sertifikat SAN memuat kedua domain (acme.sh standalone
  --issue -d utama -d kedua --force, install-cert domain utama,
  haproxy/nginx stop sebentar). Nama disimpan /etc/xray/domain2;
  rz_domain2() di rzlib; rz_show_account menampilkan seksi Domain
  kedua (link TLS + gRPC) bila terpasang. Hapus = terbitkan ulang
  sertifikat domain utama saja. SlowDNS tidak berubah. CLI:
  domain2 [status|set <domain>|hapus]. Mock teruji: bash -n, status,
  menu EOF keluar, output akun domain kedua. Belum dites live/push.
  Fallback ZeroSSL (15 Des 2026, live 233): Let's Encrypt menolak
  roodyzain.qd.je (batas 50 sertifikat/minggu per registered domain
  qd.je), sertifikat SAN diterbitkan ZeroSSL dan kedua domain teruji
  WS 101. domain2 kini otomatis mencoba ZeroSSL bila LE gagal
  (email akun dari RZ_ACME_EMAIL / /etc/xray/acme-email / prompt).

- BUG limitip x Cloudflare (16 Des 2026, 182): pembeli yang connect
  lewat proxy oranye CF datang dari IP edge CF yang berganti tiap
  koneksi (172.64.x, 162.158.x, 104.23.x) — limitip menghitungnya
  196 IP dalam 10 menit dan mengunci akun ikhsan palsu (UUID dihapus
  dari semua inbound, DB tetap ada). Perbaikan: `scan_log` melewati
  range IP resmi Cloudflare (IPv4 + awalan IPv6, fungsi awk `is_cf`).
  Konsekuensi: akun yang connect via CF tidak dimonitor IP-nya
  (IP asli pembeli tidak terlihat server) — lebih baik daripada
  terkunci palsu. Teruji mock: 3 IP edge CF + 2 IP asli = tidak
  melebihi batas.

- BUG udp-custom restart loop (16 Des 2026): service udp-custom di
  182/233 restart 100 ribu kali karena binary membaca ./config.json
  dari WorkingDirectory dan file itu tidak pernah dibuat setup.sh.
  Perbaikan: unit fodder/systemd/udp-custom.service memakai
  WorkingDirectory=/etc/udp-custom; setup.sh membuat
  /etc/udp-custom/config.json bawaan (listen :36712, auth passwords)
  bila belum ada, tidak menimpa config operator. Output akun SSH
  (addssh/trialssh/detailssh + format Telegram rzlib) kini menampilkan
  baris UDP HC format host:1-65535@user:pass untuk mode UDP Custom
  di HTTP Custom. Live 182+233 terverifikasi active, listen UDP 36712;
  tes connect HP belum dilaporkan.
  LANJUTAN hari yang sama: begitu udp-custom hidup, SlowDNS 182+233
  mati — binary udp-custom memasang DNAT PREROUTING semua UDP
  1:65535 -> :36712 saat start (tidak pernah dicabut, restart menambah
  duplikat), membelokkan port 53 SlowDNS + 443 Hysteria2. Perbaikan
  project/udp-custom-guard (ExecStartPost): sisipkan RETURN teratas
  untuk 53/443/1194/7100:7600 + buang duplikat DNAT, idempoten.
  Live 182+233 terverifikasi urutan aturan benar, kedua service
  active; tes HP SlowDNS + UDP HC sesudah guard belum dilaporkan.
- `fix` ikut memeriksa + memperbaiki UDP HC (16 Des 2026, disiapkan
  proaktif, BELUM push/live — menunggu persetujuan pemilik + hasil tes
  HP trial UDP HC): celahnya, server lama yang update lewat selfupdate
  hanya menerima project/* (fodder/* + setup.sh tidak ikut), jadi
  config /etc/udp-custom/config.json + WorkingDirectory unit tidak
  pernah sampai dan udp-custom tetap restart loop di server selain
  182/233, dan `fix --check` tidak menampilkannya sama sekali.
  Perbaikan di `project/fix`: UDP HC dicek hanya bila binary/unit ada
  (tidak terpasang = tidak dilaporkan OFF); bila OFF, buat config
  bawaan bila hilang (config operator tidak ditimpa), tambal
  WorkingDirectory unit bila belum ada (backup .bak-udphc +
  daemon-reload), lalu restart — termasuk mode --auto karena ini
  perbaikan deterministik tanpa unduhan. Path override tes:
  RZ_UDP_CUSTOM_BIN/DIR/UNIT. Teruji mock: config hilang+unit lama
  -> FIXED, config JSON valid, unit tertambal sekali; idempotent
  semua ON; config operator utuh; tidak terpasang -> --check bersih.

- AUDIT ANTI-MACET install (16 Des 2026, perintah Saitama "Cek sc
  install ulang nya biar tidak macet macet, dan perbaiki"): 11 temuan
  diperbaiki — timeout acme.sh --issue 300 dtk (setup/domain2/
  manage-hostnames) + register/set-default-ca, lock flock anti install
  dobel di setup.sh, script Xray upstream diunduh ke file + timeout 300,
  get.acme.sh timeout 180, build BadVPN cmake 300/make 600 (setup +
  udpgw), apt udpgw timeout + opsi Dpkg, wgcf timeout 60, restart
  service inti timeout 120, dpkg --configure timeout 300, gen-dh
  timeout 600, netfilter-persistent timeout 60, TimeoutStopSec=15 di
  semua unit fodder. Yang sudah bersih: read/EOF, apt() setup,
  semua curl --max-time, menu.sh.
  Koreksi audit ulang hari yang sama: flock vs screen (anak background
  lewat screen tidak mewarisi fd lock, bisa mati diam-diam) diperbaiki
  penanda RZ_LOCK_HELD + lock hanya root; timeout acme di setup.sh
  menyalakan lagi HAProxy+Nginx sebelum gagal (post-hook bisa terlewat);
  TimeoutStopSec unit SlowDNS; getent domain2 timeout 10; semua
  systemctl restart setup.sh timeout 120.
  Koreksi audit ketiga: anak background mengambil lock sendiri
  (flock -w 30) menggantikan lewati-total RZ_LOCK_HELD, agar lock
  terpegang selama install background jalur screen; mock lulus
  (anak menunggu induk, dobel ditolak).
  Koreksi audit keempat: cron renew acme.sh timeout 600 + start
  haproxy/nginx sebelum reload (timeout bisa melewatkan post-hook,
  TLS tertinggal mati) — ditambal juga live cron 182+233; gagal lock
  anak background ditulis ke log install; getent manage-hostnames +
  rzlib timeout 10; systemctl stop/start setup.sh timeout 120;
  komentar lock nohup diluruskan.
  Koreksi audit kelima (cron): semua job cron flock -n (exp/autokill/
  fix/limitip/logclear menit 7/backup/guard), fix --auto lewati run
  saat lock installer terpegang atau acme.sh jalan (jangan nyalakan
  haproxy di tengah validasi standalone), rz_xray_add/del flock
  penulis config + tulis atomik tmp+mv (mock add/del lulus), backup
  tulis .tmp+mv + rotasi 4 terakhir.
  Koreksi audit keenam: autokill cron_on/off sadar baris flock
  (regresi putaran kelima), lock config rzlib refcount+unlock (tidak
  seumur proses), mode config dipertahankan tulis atomik, tmp DB akun
  unik mktemp, warp lock+atomik, migrasi lock, pgrep acme dipersempit
  ke path, uninstall hapus cron guard.
  Koreksi audit ketujuh: lock warp dilepas + hormati gagal lock,
  migrate_xray lock+atomik, rz_db mkdir sebelum mktemp + mode DB
  dipertahankan, tmp DB penulis lain unik per proses ($$.tmp/mktemp).
  Koreksi audit kedelapan: tmp.$$ diganti mktemp unik + chmod
  --reference mode DB lama di semua penulis DB.
- BUG guard x Cloudflare (16 Des 2026 malam, disiapkan proaktif,
  BELUM push/live — menunggu persetujuan pemilik): scanner lewat
  proxy oranye CF terlihat dari IP edge CF (172.69.9.10 di 233,
  273 percobaan semua 404) dan guard memblokir IP edge itu 3 jam di
  iptables — padahal satu IP edge dipakai bergantian banyak
  pengunjung termasuk pembeli, jadi pembeli lewat edge yang sama
  ikut terputus. Kelas bug yang sama dengan limitip x Cloudflare
  pagi harinya. Perbaikan di `project/guard`: `is_cloudflare()`
  (range resmi CF, sama seperti limitip), `block_ip` menolak IP
  edge CF, scanner CF tetap dilaporkan dengan bunyi notif yang
  jujur (tidak diblokir), koneksi agregat edge CF tidak memicu
  blokir per-IP, dan blokir lama IP edge CF dibuka langsung saat
  pindai berikutnya (tidak menunggu kedaluwarsa). Teruji mock:
  scanner edge CF tidak diblokir + blokir lama dibuka, scanner IP
  biasa dan IP mirip-CF di luar range tetap diblokir.
- Limit IP di buat akun Xray (17 Des 2026, permintaan pemilik,
  BELUM push/live — menunggu persetujuan): addvmess/addvless/
  addtrojan/addss kini prompt urutan 1 User -> 2 Masa aktif ->
  3 Limit IP (0 = Bebas, kosong = default IP_LIMIT limitip.conf,
  bawaan 2), menyamakan addssh. Helper di rzlib:
  rz_prompt_limit_ip (EOF berhenti, anti-gantung), rz_limit_ip_set
  (tulis atomik ke /etc/xray/limitip.db "<user> <batas>", selalu
  ditulis termasuk 0/default), rz_limit_ip_get/default/text.
  Baris "Limit IP" tampil di output akun terminal
  (rz_show_account) + Telegram (rz_tg_format_xray). Hysteria2
  TIDAK ikut: bukan Xray, tidak dipantau limitip (access log
  Xray), prompt di sana hanya jadi catatan tak ditegakkan.
  Kunci limitip.db hanya nama user, jadi nama sama lintas
  protokol berbagi satu batas (desain limitip lama). Teruji mock
  lokal 4 protokol (kosong=2, 0=Bebas, angka, 007=7, retry
  invalid, EOF berhenti tanpa menulis, default conf=4, baris
  Telegram) + bash -n lolos.

- Celah sisa installer ditutup (22 Des 2026, perintah Saitama "Gas
  betulkan celah sisanya", BELUM push/live — menunggu perintah push):
  (1) cek arsitektur x86_64 paling awal setup.sh (uname -m, sebelum
  lock/password/apt) — ARM/lain ditolak jelas karena semua binary
  bundel/unduhan x86-64; (2) install ulang VPS berisi akun tidak lagi
  menimpa config diam-diam: akun lama terdeteksi di langkah 2b
  (DB berisi / client ber-email di config), penggabungan client lama
  divalidasi kering ke template — gagal = instalasi berhenti sebelum
  apa pun ditimpa, minta backup/restore; config lama di-backup
  bertimestamp /root/roodyzain-backup-reinstall-* (mode 700, Xray/
  HAProxy/Nginx/DB/OpenVPN) tepat sebelum ditimpa di langkah 8,
  client ber-email digabung per tag sebelum marker // __RZ_CLIENTS__
  (client awal tanpa email dibuang, duplikat dibuang), gabung/test
  config gagal = config lama dipulihkan lalu berhenti. WARP/domain
  kedua tidak ikut tergabung (pasang ulang Features [18]/[19]),
  sertifikat OpenVPN dibuat ulang. (3) Kegagalan opsional (binary
  Xray DNSTT, SlowDNS, UDP Custom, BadVPN opt-in, Hysteria2) dicatat
  catat_gagal_opsional + diverifikasi dari systemctl is-active di
  akhir (installer SlowDNS bisa exit 0 walau dilewati), ringkasan
  akhir berjudul INSTALASI SELESAI DENGAN CATATAN (BELUM LENGKAP) +
  daftar BELUM AKTIF beserta cara pasang belakangan — tidak lagi
  bilang sukses penuh. Teruji mock: aarch64 ditolak tanpa prompt
  password, gabung multi-tag vmess/vless/trojan/ss + duplikat +
  config rusak tidak menyentuh config baru, backup mode 700,
  ringkasan gagal + dedup; bash -n setup.sh + project/* lolos.
  Belum teruji VPS fresh/berisi akun beneran.

- BUG HOME=/ dari panel (22 Des 2026, tes fresh noob): Start
  Installation panel ROODYZAIN menjalankan setup.sh dari service
  systemd yang HOME-nya "/", acme.sh terinstall ke /.acme.sh dan
  langkah sertifikat gagal mencari /root/.acme.sh/acme.sh.
  Perbaikan: panel mengoper HOME=/root USER/LOGNAME=root eksplisit
  + unit panel Environment=HOME=/root, dan setup.sh sendiri
  memaksa export HOME=/root bila root (sabuk pengaman jalur lain).
  Log panel membersihkan kode ANSI installer. Belum push.

- BUG HAProxy bind 80 (22 Des 2026, tes fresh panel noob): post-hook
  acme menyalakan nginx config bawaan paket yang memegang port 80;
  setup.sh me-restart HAProxy sebelum nginx, jadi HAProxy gagal
  "Address already in use" walau config di disk sudah benar.
  Perbaikan: sebelum loop service, stop haproxy+nginx, urutan
  restart nginx dulu baru HAProxy. Belum push.

- BUG clear TERM=dumb (22 Des 2026, tes fresh panel noob): ringkasan
  akhir setup.sh diawali `clear`; panel mengoper TERM=dumb, clear
  exit 1, set -e membunuh installer SESUDAH semua service aktif —
  panel melaporkan gagal, routing /panel/ tidak terpasang, panel
  404 dari luar dan log di HP bengong. Perbaikan: `clear || true`;
  panel memasang routing WALAU installer bahan exit nonzero.
  Belum push.

- DNSTT DeemXray di panel ROODYZAIN (22 Des 2026, tes fresh noob):
  output panel hanya SlowDNS 1FTunnel karena domain DNSTT kosong di
  Start Installation lalu default lama slow.<domain> dipakai jadi
  domain HC, file /etc/xray/dnstt-domain tidak pernah ditulis, dan
  inbound vless-dnstt tidak ada. Perbaikan: default domain DNSTT
  dnstt.<domain> (panel + setup.sh), HC tetap slow.<domain> terpisah,
  template xray.json inbound vless-dnstt 127.0.0.1:5353 (domain
  placeholder dnstt.invalid diganti setup.sh), binary gabungan
  slowdns-roodyzain (SHA 2ba0cb6b..., terbukti noob lama) dibundel
  fodder/slowdns-1ftunnel/*.b64.part* dan pegang UDP 53 dengan
  -dnstt-domain/-dnstt-forward 127.0.0.1:5353 + HC langsung ke sslh
  2222 (hc-loopback 5301 tidak lagi dipakai jalur utama). Akun VLESS
  disinkron ke vless-dnstt (add/trial/exp/rz_proto_inbounds/panel
  rzstate). DNSTT hanya VLESS type CAA MTU 1200. Belum push.
  Tambahan hari sama: section SlowDNS HC (VLESS+SSH, Type NULL,
  nameserver slow.<domain>, pubkey /root/slowdns/server.pub) tampil
  di output panel; VMess/Trojan tetap tanpa HC.

- Core custom DeemXray dibundel (22 Des 2026, perintah pemilik
  "push" sesudah DNSTT noob connect): bundel fodder/xray/
  xray-dnstt.b64.part00-04 diganti build 4c63e95-dirty
  (SHA ac2dd379..., xray.bin dari pemilik DeemXray, sama dengan
  xray-core/ repo noobzvpns) menggantikan build lama
  676eaf6-dirty (SHA 35f737ae...) yang DNSTT-nya tidak connect di
  DeemXray versi update. setup.sh: SHA sama = dilewati
  (idempoten), rakit + verifikasi SHA + tes config (config live
  bila ada, selain itu template) sebelum ganti, binary lama
  dibackup xray.official, pasang via .new+mv, gagal jalan =
  rollback backup. Jalur panel: Start Installation mengunduh
  repo ini lalu menjalankan setup.sh, jadi install fresh panel
  langsung dapat core custom. Isi binary tertutup/UPX, tidak bisa
  dipastikan bersih dari luar — keputusan pemilik.

- Core custom 26.12.22 dibundel (30 Des 2026, perintah pemilik
  "push semua"): bundel fodder/xray/ diganti Xray 26.12.22 buatan
  sendiri (source resmi + transport dnstt kompatibel DeemXray,
  SHA ee0450de..., live noob sejak 29 Des 2026) menggantikan
  26.11.9 ac2dd379...; setup.sh RZ_XRAY_CUSTOM_SHA ikut diganti,
  reinstall tidak men-downgrade core. Sama dengan xray-core/
  repo noobzvpns.
- ROLLBACK core ke xray.bin DeemXray (30 Des 2026, perintah
  pemilik "push semua"): core custom 26.12.22 ee0450de... di atas
  MERUSAK custom payload DeemXray (stream payload mentah ditolak
  bad MASK; log 182 PATCH /vless balas 101 cuma 46 byte), payload
  connect lagi di 182 sesudah core live di-rollback ke xray.bin
  26.11.9 ac2dd379... dari pemilik DeemXray. Bundel fodder/xray/
  (tetap 15 part) + RZ_XRAY_CUSTOM_SHA setup.sh dikembalikan ke
  ac2dd379... supaya install ulang tidak memasang lagi core yang
  merusak; sama dengan xray-core/ repo noobzvpns. Jangan bundel
  lagi 26.12.22 ee0450de... tanpa perbaikan payload + tes HP
  pemilik. Tambalan payload nginx/HAProxy + output ALPN per
  transport (rzlib) ikut ter-push putaran ini.
- Audit silang panel/terminal sisi TERMINAL (26 Des 2026, pemilik
  menyebut terminal eksplisit, setup.sh boleh disentuh; BELUM
  push/live): mode panel dideteksi dari penanda unit/env
  roodyzain-panel (RZ_MODE_PANEL=1/0 memaksa). selfupdate mode
  panel melewati 8 file menu terminal (menu, menussh, menuvless,
  menuvmess, menutrojan, menushadowsocks, menuhysteria2, features)
  di banding+salin+rollback — menu tidak hidup lagi, check tidak
  selamanya ada update. setup.sh mode panel: menu tidak disalin +
  sisa menu /usr/bin dibuang, auto-menu tidak dipasang (hook lama
  dibuang), routing panel dipertahankan (blok panel_backend +
  acl/use_backend + location /panel/ disimpan sebelum config
  ditimpa) dan apply-panel-routing.py di server dijalankan ulang
  sesudah service inti jalan (blok simpanan cadangan bila script
  gagal; tidak ada keduanya = catatan BELUM LENGKAP). Fresh
  terminal tanpa penanda tidak berubah. rz_cek_port_bentrok:
  panel.py/roodyzain-panel bukan proses asing, python3 lain
  pesannya menyebut panel.py, UDP 5302 ikut dicek. Surya:
  installer SlowDNS enable+restart slowdns-surya-loopback bila
  forward 5302 di-preserve dan unit ada (binary tetap TIDAK
  dibundel); output rzlib HC/Surya digerbang rantai lengkap
  (forward+unit loopback+binary executable, samakan panel);
  backup tambah unit+folder Surya + zz-roodyzain-conntrack.conf;
  RZ_ALL_SERVICES backup/features disamakan rzlib (termasuk
  slowdns-surya-loopback). fix memeriksa sslh + loopback HC/Surya
  bila unit ada (restart bila mati, tidak klaim ON bila mati).
  Buffer/conntrack gagal di installer mencetak baris BELUM AKTIF
  buffer/conntrack; setup.sh menangkap output installer dan
  mencatatnya BELUM LENGKAP. setnameserver + rzlib memilih
  pasangan DNSTT dari forward 5353 (bukan kemunculan pertama),
  pasangan Surya 5302 tidak ditimpa. Teruji mock: bash -n semua,
  selfupdate panel/terminal+rollback, setnameserver Surya-duluan
  + sisip DNSTT, fix sslh mati (hidup lagi + tetap mati),
  gerbang rzlib, fungsi setup (panel/port/blok routing/auto-menu),
  installer Surya mode tes. BELUM teruji VPS fresh/panel beneran
  (path apply-panel-routing.py + bentuk blok routing panel asli
  belum terbukti di server panel; pencarian script dibatasi
  folder panel yang masuk akal + override RZ_PANEL_ROUTING_SCRIPT).
- DNSTT DeemXray hilang di output terminal + inbound hilang di
  instalasi lama (27 Des 2026, BELUM push/live — menunggu perintah
  pemilik): rz_show_slowdns/rz_tg_slowdns (rzlib) kini punya seksi
  DNSTT DEEMXRAY VLESS saja, format samakan panel (Nameserver,
  DNS Server, Type DNS CAA, MTU 1200, link dnstt:// qtype=CAA).
  Gerbang jujur rz_slowdns_dnstt_siap: pasangan forward 5353 di
  unit (domain dari pasangan itu, BUKAN fallback file
  dnstt-domain yang bisa basi) + inbound vless-dnstt ada + client
  terdaftar di inbound itu + dnsttSettings.domain sama dengan
  domain forward. HC/Surya/1FTunnel tetap butuh client di inbound
  *-slowdns (slowdns_ok), DNSTT gerbangnya sendiri. Helper
  rz_ensure_vless_dnstt_inbound (rzlib): sisip inbound
  vless-dnstt 127.0.0.1:5353 tekstual di akhir array inbounds
  (config tidak ditulis ulang json.dumps, marker
  // __RZ_CLIENTS__ utuh), client disinkron dari semua inbound
  VLESS existing (id+email+level, dedup, UUID nol + flow
  dibuang), config kandidat diuji `xray run -test` SEBELUM
  menggantikan config live — Xray resmi menolak transport dnstt
  = config tidak disentuh, return 2, DNSTT dinyatakan BELUM
  AKTIF. Sukses: backup <config>.bak-dnstt-<timestamp> (path
  dicetak untuk rollback pemanggil) + pasang atomik.
  install-slowdns-1ftunnel mencoba sisip ini sebelum menyatakan
  DNSTT BELUM AKTIF (restart gagal = rollback backup). `fix`
  memeriksa DNSTT hanya bila forward 5353 ada (inbound hilang /
  domain beda = OFF, termasuk --check), memperbaikinya di Tahap 3
  termasuk mode --auto (deterministik, anti-spam notifikasi),
  sinkron dnsttSettings.domain bila inbound ada tapi beda.
  setup.sh tidak disentuh. Teruji mock lokal (lihat laporan
  tugas): output tampil/hilang sesuai gerbang, sisip inbound +
  idempoten + binary menolak, fix + installer mode tes.
  Belum teruji di VPS/HP — DNSTT connect dari HP tetap penentu.
- MaxDNS Shadowsocks SlowDNS (29 Des 2026, perintah pemilik "Push"
  sesudah tes HP MaxDNS SS connect di noob; LOKAL, belum push/live
  dari repo ini): binary gabungan diganti build maxdns2 (mode max
  MaxDNS + tuning download 1FTunnel, SHA-256 34f4a6e8...,
  4.231.320 byte) — bundel `slowdns-roodyzain.b64.part00-14`
  (potongan base64 400.000, pola sama), GABUNG_SHA256 installer +
  README fodder diperbarui. Installer: fresh membuat keypair
  terpisah `max.key`/`max.pub` di /root/slowdns-1ftunnel (binary
  gabungan -gen-key, existing tidak ditimpa, setengah ada =
  berhenti jujur), domain bawaan `ns-max.<domain>`, flag
  `-max-domain`/`-max-privkey-file`/`-max-upstream 127.0.0.1:443`
  masuk unit (disuntik juga ke template lama /usr/share), route
  `-xray-route` ditambahi `/ss-ws=127.0.0.1:10004` (target custom
  lama menang), domain/privkey/upstream custom unit lama
  di-preserve saat reinstall, verifikasi akhir wajib pasangan
  flag -max-* + route /ss-ws + max.pub 64 hex, state
  /etc/xray/slowdns-max-domain. setup.sh pola Surya persis:
  tangkap -max-domain unit lama/file, domain efektif
  (custom dipertahankan, turunan lama ditinggalkan), teruskan
  RZ_MAX_DOMAIN ke installer (+ relaunch background), verifikasi
  akhir flag+max.pub+service active (gagal = catatan belum
  lengkap), cek NS akhir ikut ns-max, ringkasan hanya bila
  terverifikasi. Output SS terminal+Telegram (rzlib
  rz_show_slowdns/rz_tg_slowdns cabang shadowsocks saja, protokol
  lain tidak berubah): seksi MAXDNS + link
  `maxdns://<pubkey64hex>@<domain>:53?domain=ns-max.<domain>&mode=max&resolver=auto&proto=shadowsocks&password=...&method=aes-128-gcm&addr=<domain>&port=443&sni=<domain>&path=%2Fss-ws&net=ws&tls=1#maxss`
  hanya bila rantai lengkap (flag -max-* di unit + max.pub
  pasangan privkey 64 hex + akun ss-ws method aes-128-gcm).
  setnameserver menolak nameserver baru bentrok domain MaxDNS.
  Record NS `ns-max.<domain>` -> `<domain>` manual di panel DNS.
  Teruji mock lokal: rakitan bundel SHA persis, installer
  RZ_TEST_MODE fresh (keypair+flag+route+NS ringkasan) +
  reinstall preserve custom (domain/privkey/upstream/route,
  keypair utuh) + template lama disuntik flag + keypair setengah
  ada berhenti tanpa menimpa, output SS tampil persis format +
  diam saat method salah/max.pub hilang/unit tanpa flag, cek NS
  setup melaporkan ns-max absen. BELUM teruji instalasi fresh
  VPS/panel beneran dari repo ini; connect HP terbukti di noob
  live sebelum bundel ini (binary sama persis SHA-nya).
