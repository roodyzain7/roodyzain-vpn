# SlowDNS cara sg1 — template service + binary bundel + installer otomatis

VLESS/VMess/Trojan + SSH lewat SlowDNS, plus DNSTT DeemXray (VLESS).
Installer otomatisnya ada di
`project/install-slowdns-1ftunnel` (FITUR 1, 12 Des 2026) — dipanggil
setup.sh di akhir instalasi (Section 15b) dan bisa dijalankan ulang
dari menu Features [16]. Sejak 14 Des 2026 binary-nya dibundel di
repo (lihat di bawah), jadi fresh install dari repo langsung memasang
SlowDNS tanpa salin manual / tanpa bergantung ke VPS lain. `fix` juga
memakai installer ini bila SlowDNS belum terpasang.

## Arsitektur

```
HP --UDP 53--> slowdns-roodyzain (binary gabungan kita, pegang UDP 53)
   |- domain HC (slow-...) -----> -hc-forward 127.0.0.1:5301
   |   (binary HC resmi loopback)
   |- domain surya.* -----------> 127.0.0.1:5302
   |   (binary Surya loopback DIBUNDEL sejak 28 Des 2026; pasangan/
   |   domain/keypair lama di-preserve installer saat reinstall)
   |- domain x1ft-<domain> -----> -xray-route -> WS-SlowDNS 10090/10091/10092
   |- domain dnstt.<domain> ----> Xray vless-dnstt 127.0.0.1:5353
   '- domain ns1ft-<domain> ----> sslh 127.0.0.1:2222 (SSH)

sslh 127.0.0.1:2222: SSH -> Dropbear 127.0.0.1:2223,
                     HTTP/WS (--http) -> HAProxy 127.0.0.1:80,
                     lain -> Xray slowdns-mux 127.0.0.1:10089
Xray: *-slowdns 10086/10087/10088, slowdns-mux 10089,
      *-ws-slowdns 10090/10091/10092 (tanpa PROXY), vless-dnstt 5353
      (dnsttSettings.domain disinkronkan installer/setnameserver)
```

- Bila binary HC/Surya loopback tidak tersedia saat fresh install,
  1FTunnel (+DNSTT bila inbound-nya ada) tetap dipasang; ringkasan
  installer menyebut HC/Surya **BELUM AKTIF** (bukan sukses
  palsu). Verifikasi akhir mengecek listen 5301/5302 untuk jalur
  yang diklaim aktif, plus front UDP 53 dan sslh `--http`.
- Binary HC/Surya existing yang SHA-nya beda dari bundel **tidak
  ditimpa** (identitas + keypair/pubkey dipertahankan); bundel
  hanya dipasang bila binary belum ada.
- Reinstall: unit lama di-backup (`*.bak-install-slowdns.*`),
  pasangan `-dnstt-domain`/`-dnstt-forward` ekstra (termasuk Surya
  5302), `-mtu`, dan bind/listen custom di-merge ke unit baru; flag
  lama tak dikenal membuat installer berhenti keras tanpa menimpa
  unit lama. Nameserver dan pubkey tidak berubah saat reinstall.
- Buffer UDP wajib cap 416KB: installer memasang sysctl
  `net.core.rmem/wmem max+default=212992` persisten di
  `/etc/sysctl.d/zz-roodyzain-udp-buffer.conf` dan memverifikasi
  nilai runtime, plus conntrack 262144
  (`zz-roodyzain-conntrack.conf`) + NOTRACK UDP 53 dua arah; bila
  NOTRACK tidak bisa dipersistensikan (tanpa netfilter-persistent),
  installer memperingatkan keras bahwa aturan hilang sesudah reboot.
- Pasang binary atomik: rakit ke tmp, verifikasi SHA-256, chmod 755,
  backup binary lama, `mv`, verifikasi SHA sesudah mv; service yang
  diubah di-restart eksplisit lalu diverifikasi aktif + listen.

## Placeholder di template service

- `__RZ_SLOWDNS_DOMAIN__` — domain HC, mis. `slow-id.roodyzain.web.id`
  (juga disimpan di `/etc/xray/slowdns-domain` oleh setup.sh).
- `__RZ_DOMAIN__` — domain utama VPS, mis. `id.roodyzain.web.id`
  (placeholder di template; installer mengganti penuh jadi bentuk
  strip `x1ft-<domain>` / `ns1ft-<domain>`).
- `__RZ_DNSTT_DOMAIN__` — domain DNSTT DeemXray, mis. `dnstt.<domain>`
  (juga disimpan di `/etc/xray/dnstt-domain`).
- `__RZ_SURYA_DOMAIN__` — domain Surya, mis. `surya.<domain>`
  (juga disimpan di `/etc/xray/slowdns-surya-domain`).

## Binary — dibundel di repo sebagai base64 (keputusan pemilik 14 Des 2026)

Mengikuti pola binary Xray custom (`fodder/xray/xray-dnstt.b64.part*`):
keempat binary dipecah jadi bagian base64 di folder ini, installer
merangkainya bila binary belum ada dan memverifikasi SHA-256 sebelum
memakai. setup.sh Section 15b menyalin template + bagian bundel ke
`/usr/share/roodyzain/slowdns-1ftunnel/` supaya `fix` / menu
Features [16] bisa memasang ulang tanpa repo lokal.

- `dnstt-server` (1FTunnel v1.20260501.0+sc-fast28):
  `dnstt-server.b64.part00`–`part02` -> `/root/slowdns-1ftunnel/dnstt-server`.
  SHA-256: `f23b4453a07c128f130e3a01ad01bf63b172897ffa72f9df9a951f930c331b24`.
- `slowdns` (Go, HC loopback):
  `slowdns.b64.part00` -> `/root/slowdns/slowdns`.
  SHA-256: `4a455c89e219cc7d045beaf425f3870a023056bbe593aeb9be55f2f2948f98b7`.
- `slowdns-roodyzain` (binary gabungan pemegang UDP 53):
  `slowdns-roodyzain.b64.part00`–`part14` ->
  `/root/slowdns-1ftunnel/slowdns-roodyzain`.
  SHA-256: `88bb6e2d1e6e66f1226d82b94f29cc6c5222d9e97d65fc5a2b00f008f28e4376`
  (GABUNG_SHA256 di install-slowdns-1ftunnel, diverifikasi installer).
- `slowdns-surya` (Surya loopback):
  `slowdns-surya.b64.part00`–`part14` -> `/root/slowdns-surya/slowdns`.
  SHA-256: `f8512d73ede02dab6e5837e7f35fef8c2d8f16943c6b6035f97300e621dd4f92`
  (SURYA_SHA256 di install-slowdns-1ftunnel, diverifikasi installer;
  dibundel 28 Des 2026 atas perintah pemilik).
- Salin manual binary ke path tujuan tetap bisa (cadangan bila
  bagian bundel tidak ada) — SHA-256 front/1FTunnel tetap
  diverifikasi dan yang tidak cocok ditolak; pengecualian HC/Surya:
  binary existing beda SHA dipertahankan apa adanya (tidak
  ditimpa bundel) supaya identitas/pubkey tidak berubah.
  Keypair setengah ada tidak ditimpa installer; server.key mode 600.
- Keypair FRESH per VPS (jangan salin private key dari VPS lain):
  `dnstt-server -gen-key -privkey-file server.key -pubkey-file server.pub`
  untuk 1FTunnel, dan cara yang sama untuk slowdns HC (keypair terpisah).
  Public key dibaca output akun dari file `.pub` — JANGAN hardcode,
  JANGAN baca `.key`.

## Prasyarat manual (bila tidak pakai installer)

1. `apt install sslh`; pindah Dropbear internal 127.0.0.1:2222 ->
   127.0.0.1:2223 (di `/etc/default/dropbear`, `DROPBEAR_EXTRA_ARGS`).
2. sslh listen 127.0.0.1:2222: SSH -> 127.0.0.1:2223,
   HTTP/WS (`--http`) -> 127.0.0.1:80, selain itu -> 127.0.0.1:10089.
   Buffer UDP cap 416KB (sysctl rmem/wmem max+default=212992,
   `zz-roodyzain-udp-buffer.conf`) + conntrack 262144 + NOTRACK
   UDP 53 persisten (installer memasangnya; manual harus sama).
3. Rangkai kedua binary dari bagian bundel + buat keypair fresh
   (lihat di atas).
4. Salin kedua service dari folder ini ke
   `/etc/systemd/system/`, ganti placeholder, `daemon-reload`,
   `enable --now` keduanya.
5. Record DNS: NS `<hc-domain>`, NS `surya.<domain>`,
   NS `x1ft-<domain>`, NS `ns1ft-<domain>`, NS `<dnstt-domain>`
   -> `<domain-utama>`.
6. `setslowdns` mengganti domain HC; `setnameserver` mengganti
   nameserver (HC/x1ft/ns1ft/dnstt, Surya lewat panel) + sinkron
   dnsttSettings.domain config Xray.

## Yang sudah selesai

- (12 Des 2026) Installer otomatis langkah 1–4:
  `project/install-slowdns-1ftunnel` (+ menu Features [16] +
  setup.sh Section 15b).
- (14 Des 2026) Binary dibundel di repo (base64 dipecah bagian,
  pola Xray) + SHA-256 slowdns Go dicatat dan diverifikasi.
  `fix` memasang SlowDNS lewat installer ini bila belum terpasang
  (unduhan sg1 hanya cadangan install lama tanpa bagian bundel).
