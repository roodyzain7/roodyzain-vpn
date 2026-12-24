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
HP --UDP 53--> slowdns-roodyzain (binary gabungan HC+1FTunnel+DNSTT)
   |- domain HC (slow-...) -----> sslh 127.0.0.1:2222
   |   (loopback HC slowdns Go 127.0.0.1:5301 juga dipasang)
   |- domain x1ft-<domain> -----> -xray-route -> WS-SlowDNS 10090/10091/10092
   |- domain dnstt.<domain> ----> Xray vless-dnstt 127.0.0.1:5353
   '- domain ns1ft-<domain> ----> sslh 127.0.0.1:2222 (SSH)

sslh 127.0.0.1:2222: SSH -> Dropbear 127.0.0.1:2223,
                     non-SSH -> Xray slowdns-mux 127.0.0.1:10089
Xray: *-slowdns 10086/10087/10088, slowdns-mux 10089,
      *-ws-slowdns 10090/10091/10092 (tanpa PROXY), vless-dnstt 5353
      (dnsttSettings.domain disinkronkan installer/setnameserver)
```

## Placeholder di template service

- `__RZ_SLOWDNS_DOMAIN__` — domain HC, mis. `slow-id.roodyzain.web.id`
  (juga disimpan di `/etc/xray/slowdns-domain` oleh setup.sh).
- `__RZ_DOMAIN__` — domain utama VPS, mis. `id.roodyzain.web.id`
  (placeholder di template; installer mengganti penuh jadi bentuk
  strip `x1ft-<domain>` / `ns1ft-<domain>`).
- `__RZ_DNSTT_DOMAIN__` — domain DNSTT DeemXray, mis. `dnstt.<domain>`
  (juga disimpan di `/etc/xray/dnstt-domain`).

## Binary — dibundel di repo sebagai base64 (keputusan pemilik 14 Des 2026)

Mengikuti pola binary Xray custom (`fodder/xray/xray-dnstt.b64.part*`):
ketiga binary dipecah jadi bagian base64 di folder ini, installer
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
  `slowdns-roodyzain.b64.part00`–`part13` ->
  `/root/slowdns-1ftunnel/slowdns-roodyzain`.
  SHA-256: `dcfc980b779b5cde100340df322c6d4051d5396318801736e7ce140763e8abc6`
  (GABUNG_SHA256 di install-slowdns-1ftunnel, diverifikasi installer).
- Salin manual binary ke path tujuan tetap bisa (cadangan bila
  bagian bundel tidak ada) — SHA-256 semuanya tetap diverifikasi,
  binary yang tidak cocok ditolak. Keypair setengah ada tidak
  ditimpa installer; server.key mode 600.
- Keypair FRESH per VPS (jangan salin private key dari VPS lain):
  `dnstt-server -gen-key -privkey-file server.key -pubkey-file server.pub`
  untuk 1FTunnel, dan cara yang sama untuk slowdns HC (keypair terpisah).
  Public key dibaca output akun dari file `.pub` — JANGAN hardcode,
  JANGAN baca `.key`.

## Prasyarat manual (bila tidak pakai installer)

1. `apt install sslh`; pindah Dropbear internal 127.0.0.1:2222 ->
   127.0.0.1:2223 (di `/etc/default/dropbear`, `DROPBEAR_EXTRA_ARGS`).
2. sslh listen 127.0.0.1:2222: SSH -> 127.0.0.1:2223,
   selain SSH -> 127.0.0.1:10089.
3. Rangkai kedua binary dari bagian bundel + buat keypair fresh
   (lihat di atas).
4. Salin kedua service dari folder ini ke
   `/etc/systemd/system/`, ganti placeholder, `daemon-reload`,
   `enable --now` keduanya.
5. Record DNS: NS `<hc-domain>`, NS `x1ft-<domain>`,
   NS `ns1ft-<domain>`, NS `<dnstt-domain>` -> `<domain-utama>`.
6. `setslowdns` mengganti domain HC; `setnameserver` mengganti
   keempat nameserver (HC/x1ft/ns1ft/dnstt) + sinkron
   dnsttSettings.domain config Xray.

## Yang sudah selesai

- (12 Des 2026) Installer otomatis langkah 1–4:
  `project/install-slowdns-1ftunnel` (+ menu Features [16] +
  setup.sh Section 15b).
- (14 Des 2026) Binary dibundel di repo (base64 dipecah bagian,
  pola Xray) + SHA-256 slowdns Go dicatat dan diverifikasi.
  `fix` memasang SlowDNS lewat installer ini bila belum terpasang
  (unduhan sg1 hanya cadangan install lama tanpa bagian bundel).
