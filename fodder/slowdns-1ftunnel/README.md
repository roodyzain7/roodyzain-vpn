# SlowDNS cara sg1 — template service + installer otomatis

Desain ini live di VPS 126 sejak 11 Des 2026 (VLESS/VMess/Trojan +
SSH lewat SlowDNS). Installer otomatisnya ada di
`project/install-slowdns-1ftunnel` (FITUR 1, 12 Des 2026) — dipanggil
setup.sh di akhir instalasi (Section 15b, bila binary sudah disalin
operator) dan bisa dijalankan ulang dari menu Features [16].
Fresh install dari repo TANPA binary operator tetap jalan — SlowDNS
hanya dilewati dengan peringatan, lalu bisa dipasang belakangan.

## Arsitektur

```
HP --UDP 53--> dnstt-server (1FTunnel, /root/slowdns-1ftunnel)
   |- domain HC (slow-...) -----> slowdns Go loopback 127.0.0.1:5301
   |                                -> sslh 127.0.0.1:2222
   |- domain x1ft.<domain> ------> -xray-route -> WS 10001/10002/10003
   '- domain ns1ft.<domain> -----> sslh 127.0.0.1:2222 (SSH)

sslh 127.0.0.1:2222: SSH -> Dropbear 127.0.0.1:2223,
                     non-SSH -> Xray slowdns-mux 127.0.0.1:10089
Xray: vless-slowdns 10086, vmess-slowdns 10087, trojan-slowdns 10088,
      slowdns-mux dokodemo-door 10089 (sniffing + routing per protokol)
```

## Placeholder di template service

- `__RZ_SLOWDNS_DOMAIN__` — domain HC, mis. `slow-id.roodyzain.web.id`
  (juga disimpan di `/etc/xray/slowdns-domain` oleh setup.sh).
- `__RZ_DOMAIN__` — domain utama VPS, mis. `id.roodyzain.web.id`.
  Domain 1FTunnel diturunkan darinya: `x1ft.<domain>`, `ns1ft.<domain>`.

## Binary — TIDAK dibundel di repo (lisensi NEXUS)

- `dnstt-server` (1FTunnel): operator menyalin sendiri dari VPS
  NEXUS-nya ke `/root/slowdns-1ftunnel/dnstt-server`.
  SHA-256 yang dipakai 11 Des 2026:
  `f23b4453a07c128f130e3a01ad01bf63b172897ffa72f9df9a951f930c331b24`
  (v1.20260501.0+sc-fast28). Verifikasi SHA sebelum memasang.
- `slowdns` (Go, HC loopback): ke `/root/slowdns/slowdns`.
- Keypair FRESH per VPS (jangan salin private key dari VPS lain):
  `dnstt-server -gen-key -privkey-file server.key -pubkey-file server.pub`
  untuk 1FTunnel, dan cara yang sama untuk slowdns HC (keypair terpisah).
  Public key dibaca output akun dari file `.pub` — JANGAN hardcode,
  JANGAN baca `.key`.

## Prasyarat manual (sampai installer dibangun)

1. `apt install sslh`; pindah Dropbear internal 127.0.0.1:2222 ->
   127.0.0.1:2223 (di `/etc/default/dropbear`, `DROPBEAR_EXTRA_ARGS`).
2. sslh listen 127.0.0.1:2222: SSH -> 127.0.0.1:2223,
   selain SSH -> 127.0.0.1:10089.
3. Salin kedua binary + buat keypair fresh (lihat di atas).
4. Salin kedua service dari folder ini ke
   `/etc/systemd/system/`, ganti placeholder, `daemon-reload`,
   `enable --now` keduanya.
5. Record DNS: NS `<hc-domain>` -> `<domain-utama>`,
   NS `x1ft.<domain>` -> `<domain-utama>`,
   NS `ns1ft.<domain>` -> `<domain-utama>`.
6. `setslowdns` mengganti domain HC di kedua service (bukan di
   config Xray lagi).

## Yang masih perlu dibangun

- (SELESAI 12 Des 2026) Installer otomatis untuk langkah 1–4 di atas:
  `project/install-slowdns-1ftunnel` (+ menu Features [16]).
  Snippet integrasi setup.sh (Section 15b) + entri menu ada di laporan
  FITUR 1 — diterapkan koordinator, bukan di commit ini.
- Catat SHA-256 binary slowdns Go (HC loopback) di repo — saat ini
  installer hanya memeriksa binary itu ada + bisa dieksekusi, tidak
  memverifikasi checksum-nya (SHA-nya tidak tercatat di mana pun).
