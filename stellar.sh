#!/usr/bin/env bash
# Installer tema Stellar v3 untuk Pterodactyl Panel v1.15.x
# Pemakaian:  sudo bash install.sh [/var/www/pterodactyl]
# Jalankan dari folder hasil ekstrak stellar-v3.zip (yang berisi folder "pterodactyl/").
set -euo pipefail

PANEL_DIR="${1:-/var/www/pterodactyl}"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pterodactyl"
WEB_USER="${WEB_USER:-www-data}"
BACKUP="/root/stellar-backup-$(date +%Y%m%d-%H%M%S).tar.gz"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mGAGAL:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ]            || fail "Jalankan sebagai root (sudo)."
[ -d "$SRC_DIR" ]               || fail "Folder 'pterodactyl/' tema tidak ditemukan di sebelah install.sh."
[ -f "$PANEL_DIR/artisan" ]     || fail "Panel tidak ditemukan di $PANEL_DIR (artisan tidak ada)."
command -v node >/dev/null      || fail "Node.js belum terpasang (butuh versi 22+)."
[ "$(node -p 'process.versions.node.split(".")[0]')" -ge 22 ] || fail "Node.js harus 22 atau lebih baru (sekarang $(node -v))."
command -v composer >/dev/null  || fail "Composer belum terpasang."
command -v yarn >/dev/null      || { say "Memasang yarn..."; npm i -g yarn; }

say "Backup file panel yang akan ditimpa -> $BACKUP"
( cd "$SRC_DIR" && find . -type f ) | while read -r f; do
    [ -f "$PANEL_DIR/$f" ] && echo "$f"
done > /tmp/stellar-files.txt
[ -f "$PANEL_DIR/resources/scripts/assets/css/GlobalStylesheet.ts" ] && \
    echo "./resources/scripts/assets/css/GlobalStylesheet.ts" >> /tmp/stellar-files.txt
tar -czf "$BACKUP" -C "$PANEL_DIR" -T /tmp/stellar-files.txt
rm -f /tmp/stellar-files.txt

cd "$PANEL_DIR"
say "Mode maintenance ON"
php artisan down
trap 'php artisan up || true' EXIT

say "Menyalin tema ke panel"
rm -f resources/scripts/assets/css/GlobalStylesheet.ts   # sudah diganti GlobalStylesheet.tsx
cp -r "$SRC_DIR"/. "$PANEL_DIR"/

say "Memasang dependency & build frontend (beberapa menit)"
yarn install
yarn build:production

say "Composer & database"
composer install --no-dev --optimize-autoloader
php artisan migrate --seed --force

say "Bersihkan cache & atur izin"
php artisan view:clear
php artisan config:clear
php artisan cache:clear
chown -R "$WEB_USER":"$WEB_USER" "$PANEL_DIR"/*

say "Selesai. Backup ada di $BACKUP"
say "Buka panel lalu tekan Ctrl+F5. Atur warna di Admin > Theme."
