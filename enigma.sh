#!/usr/bin/env bash
#
# Enigma - installer tema Pterodactyl Panel (branch 1.0-develop, Node.js 22+)
#
# Pemakaian:
#   bash install.sh [install|uninstall|status] [opsi]
#
# Opsi:
#   --path DIR     lokasi panel (default: /var/www/pterodactyl atau $PTERODACTYL_PATH)
#   --yes, -y      jangan bertanya (setuju otomatis)
#   --no-build     hanya salin/pulihkan file, build frontend dilakukan manual
#   --dry-run      tampilkan apa yang akan dilakukan tanpa mengubah apa pun
#   --help, -h     bantuan ini
#
set -Eeuo pipefail

THEME_ZIP_URL="${ENIGMA_ZIP_URL:-https://raw.githubusercontent.com/Astra-Devl/installer/main/theme/enigma.zip}"
TMP_DIR=""
THEME_DIR=""
BASE_HASHES=""

PANEL_DIR="${PTERODACTYL_PATH:-/var/www/pterodactyl}"
ACTION="install"
ASSUME_YES=0
DO_BUILD=1
DRY_RUN=0

if [ -t 1 ]; then
    C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'; C_DIM=$'\033[2m'; C_BLD=$'\033[1m'; C_OFF=$'\033[0m'
else
    C_RED=""; C_GRN=""; C_YEL=""; C_DIM=""; C_BLD=""; C_OFF=""
fi

info() { printf '%s\n' "${C_BLD}==>${C_OFF} $*"; }
ok()   { printf '%s\n' "${C_GRN}[OK]${C_OFF} $*"; }
warn() { printf '%s\n' "${C_YEL}[PERINGATAN]${C_OFF} $*" >&2; }
die()  { printf '%s\n' "${C_RED}[GAGAL]${C_OFF} $*" >&2; exit 1; }

cleanup() {
    [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ] && rm -rf "$TMP_DIR"
}
trap cleanup EXIT

usage() {
    cat <<'EOF'
Enigma - installer tema Pterodactyl Panel (branch 1.0-develop, Node.js 22+)

Pemakaian:
  bash install.sh [install|uninstall|status] [opsi]

Opsi:
  --path DIR     lokasi panel (default: /var/www/pterodactyl atau $PTERODACTYL_PATH)
  --yes, -y      jangan bertanya (setuju otomatis)
  --no-build     hanya salin/pulihkan file, build frontend dilakukan manual
  --dry-run      tampilkan apa yang akan dilakukan tanpa mengubah apa pun
  --help, -h     bantuan ini
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        install|uninstall|status) ACTION="$1" ;;
        --path)     [ $# -ge 2 ] || die "--path butuh nilai"; PANEL_DIR="$2"; shift ;;
        --yes|-y)   ASSUME_YES=1 ;;
        --no-build) DO_BUILD=0 ;;
        --dry-run)  DRY_RUN=1 ;;
        --help|-h)  usage; exit 0 ;;
        *) die "Opsi tidak dikenal: $1 (coba --help)" ;;
    esac
    shift
done

PANEL_DIR="${PANEL_DIR%/}"
BACKUP_DIR="$PANEL_DIR/.enigma-backup"
ORIG_DIR="$BACKUP_DIR/original"
CREATED_LIST="$BACKUP_DIR/created.list"

run() {
    if [ "$DRY_RUN" -eq 1 ]; then printf '%s\n' "${C_DIM}(dry-run) $*${C_OFF}"; else "$@"; fi
}

confirm() {
    [ "$ASSUME_YES" -eq 1 ] && return 0
    local ans
    if [ -r /dev/tty ]; then
        read -r -p "$1 [y/N] " ans </dev/tty || return 1
    else
        read -r -p "$1 [y/N] " ans || return 1
    fi
    case "$ans" in y|Y|yes|YA|ya|Ya) return 0 ;; *) return 1 ;; esac
}

theme_files() {
    (
        cd "$THEME_DIR" && find . -type f \
            ! -name 'base.sha256' \
            ! -name '.DS_Store' \
            ! -path './__MACOSX/*' \
            | sed 's|^\./||' | LC_ALL=C sort
    )
}

sha() { sha256sum "$1" | cut -d' ' -f1; }

prepare_theme() {
    command -v unzip >/dev/null 2>&1 || die "unzip tidak ditemukan. Pasang dengan: apt install -y unzip"

    TMP_DIR="$(mktemp -d)"
    local zip_file="$TMP_DIR/enigma.zip"
    local extract_dir="$TMP_DIR/extracted"

    info "Mengunduh arsip tema dari $THEME_ZIP_URL"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$THEME_ZIP_URL" -o "$zip_file" || die "Gagal mengunduh $THEME_ZIP_URL"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$zip_file" "$THEME_ZIP_URL" || die "Gagal mengunduh $THEME_ZIP_URL"
    else
        die "curl atau wget tidak ditemukan. Pasang salah satu terlebih dahulu."
    fi

    mkdir -p "$extract_dir"
    unzip -q "$zip_file" -d "$extract_dir" || die "Gagal mengekstrak enigma.zip (file rusak atau bukan ZIP valid)"

    if [ -d "$extract_dir/theme" ]; then
        THEME_DIR="$extract_dir/theme"
        [ -f "$extract_dir/base.sha256" ] && BASE_HASHES="$extract_dir/base.sha256"
    else
        local subdirs=()
        mapfile -t subdirs < <(find "$extract_dir" -mindepth 1 -maxdepth 1 -type d ! -name '__MACOSX')
        if [ "${#subdirs[@]}" -eq 1 ] && [ -d "${subdirs[0]}/theme" ]; then
            THEME_DIR="${subdirs[0]}/theme"
            [ -f "${subdirs[0]}/base.sha256" ] && BASE_HASHES="${subdirs[0]}/base.sha256"
        elif [ "${#subdirs[@]}" -eq 1 ] && [ ! -d "$extract_dir/resources" ] && [ -d "${subdirs[0]}/resources" ]; then
            THEME_DIR="${subdirs[0]}"
            [ -f "${subdirs[0]}/base.sha256" ] && BASE_HASHES="${subdirs[0]}/base.sha256"
        else
            THEME_DIR="$extract_dir"
            [ -f "$extract_dir/base.sha256" ] && BASE_HASHES="$extract_dir/base.sha256"
        fi
    fi

    [ -d "$THEME_DIR" ] && [ -n "$(theme_files)" ] || die "Arsip enigma.zip kosong atau struktur temanya tidak valid."
}

check_panel() {
    [ -d "$PANEL_DIR" ] || die "Folder panel tidak ditemukan: $PANEL_DIR (pakai --path)"
    [ -f "$PANEL_DIR/artisan" ] && [ -f "$PANEL_DIR/package.json" ] \
        || die "$PANEL_DIR bukan folder Pterodactyl Panel (artisan/package.json tidak ada)"
    [ -f "$PANEL_DIR/resources/scripts/components/NavigationBar.tsx" ] \
        || die "Frontend React Pterodactyl tidak ditemukan di $PANEL_DIR/resources/scripts"
    if [ "$DRY_RUN" -eq 0 ] && [ ! -w "$PANEL_DIR/resources/scripts" ]; then
        die "Tidak ada izin tulis ke $PANEL_DIR. Jalankan dengan sudo/root."
    fi
}

check_tools() {
    [ "$DO_BUILD" -eq 1 ] || return 0
    command -v node >/dev/null 2>&1 || die "Node.js tidak ditemukan. Panel ini butuh Node.js 22 atau lebih baru."
    local major
    major="$(node -p 'process.versions.node.split(".")[0]')"
    [ "$major" -ge 22 ] || die "Node.js $(node -v) terlalu lama. Panel ini butuh Node.js 22 atau lebih baru."
    command -v yarn >/dev/null 2>&1 || die "Yarn tidak ditemukan. Pasang dengan: npm install -g yarn"
}

check_compat() {
    if [ -z "$BASE_HASHES" ] || [ ! -f "$BASE_HASHES" ]; then
        warn "File base.sha256 tidak ada di dalam enigma.zip; pengecekan versi upstream dilewati."
        return 0
    fi

    local mismatch=() hash path cur theme_hash
    while read -r hash path; do
        [ -n "${path:-}" ] || continue
        [ -f "$PANEL_DIR/$path" ] || { mismatch+=("$path (tidak ada di panel)"); continue; }
        cur="$(sha "$PANEL_DIR/$path")"
        theme_hash="$(sha "$THEME_DIR/$path")"
        if [ "$cur" != "$hash" ] && [ "$cur" != "$theme_hash" ]; then
            mismatch+=("$path")
        fi
    done < "$BASE_HASHES"

    if [ "${#mismatch[@]}" -eq 0 ]; then
        ok "Versi panel cocok dengan dasar tema."
        return 0
    fi
    warn "File berikut berbeda dari versi upstream yang dipakai tema ini:"
    printf '    - %s\n' "${mismatch[@]}" >&2
    warn "Panel kamu mungkin versi lain atau sudah dimodifikasi. File di atas akan DITIMPA (cadangan asli disimpan)."
    confirm "Lanjutkan?" || die "Dibatalkan."
}

make_backup() {
    if [ -d "$ORIG_DIR" ]; then
        info "Cadangan asli sudah ada ($BACKUP_DIR), dipakai ulang."
        return 0
    fi
    info "Membuat cadangan file asli di $BACKUP_DIR"
    run mkdir -p "$ORIG_DIR"
    local f
    while read -r f; do
        if [ -f "$PANEL_DIR/$f" ]; then
            run mkdir -p "$ORIG_DIR/$(dirname "$f")"
            run cp -p "$PANEL_DIR/$f" "$ORIG_DIR/$f"
        else
            [ "$DRY_RUN" -eq 1 ] || printf '%s\n' "$f" >> "$CREATED_LIST"
        fi
    done < <(theme_files)
    [ "$DRY_RUN" -eq 1 ] || touch "$CREATED_LIST"
}

fix_owner() {
    [ "$DRY_RUN" -eq 0 ] && [ "$(id -u)" -eq 0 ] || return 0
    local owner
    owner="$(stat -c '%u:%g' "$PANEL_DIR/artisan")"
    [ "$owner" = "0:0" ] && return 0
    chown -R "$owner" "$PANEL_DIR/resources" "$PANEL_DIR/public/assets" "$PANEL_DIR/tailwind.config.js" 2>/dev/null || true
}

as_panel_user() {
    if [ "$(id -u)" -eq 0 ]; then
        local u
        u="$(stat -c '%U' "$PANEL_DIR/artisan")"
        if [ "$u" != "root" ] && [ "$u" != "UNKNOWN" ] && command -v runuser >/dev/null 2>&1; then
            runuser -u "$u" -- "$@"
            return
        fi
    fi
    "$@"
}

build_frontend() {
    [ "$DO_BUILD" -eq 1 ] || { warn "Build dilewati (--no-build). Jalankan manual: cd $PANEL_DIR && yarn install && yarn build:production"; return 0; }
    info "Membangun frontend (butuh beberapa menit)"
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '%s\n' "${C_DIM}(dry-run) yarn install && yarn build:production${C_OFF}"
        return 0
    fi
    (
        cd "$PANEL_DIR"
        if [ ! -d node_modules ]; then
            yarn install --frozen-lockfile || yarn install
        fi
        yarn build:production
    )
    fix_owner
    if command -v php >/dev/null 2>&1; then
        (cd "$PANEL_DIR" && as_panel_user php artisan optimize:clear >/dev/null 2>&1) \
            && ok "Cache Laravel dibersihkan." || warn "Gagal membersihkan cache. Jalankan: php artisan optimize:clear"
    else
        warn "php tidak ditemukan di PATH. Jalankan manual: php artisan optimize:clear"
    fi
}

do_install() {
    check_panel
    check_tools
    prepare_theme
    check_compat
    make_backup

    info "Menyalin file tema ke $PANEL_DIR"
    local f count=0
    while read -r f; do
        run mkdir -p "$PANEL_DIR/$(dirname "$f")"
        run cp "$THEME_DIR/$f" "$PANEL_DIR/$f"
        count=$((count + 1))
    done < <(theme_files)
    ok "$count file disalin."
    fix_owner

    build_frontend
    ok "Enigma terpasang. Muat ulang panel dengan Ctrl+F5."
}

do_uninstall() {
    check_panel
    check_tools
    [ -d "$ORIG_DIR" ] || die "Cadangan asli tidak ditemukan di $BACKUP_DIR. Tidak ada yang bisa dipulihkan."
    confirm "Pulihkan tampilan bawaan Pterodactyl dan hapus tema Enigma?" || die "Dibatalkan."

    local f
    info "Memulihkan file asli"
    while read -r f; do
        run mkdir -p "$PANEL_DIR/$(dirname "$f")"
        run cp -p "$ORIG_DIR/$f" "$PANEL_DIR/$f"
    done < <(cd "$ORIG_DIR" && find . -type f | sed 's|^\./||')

    if [ -f "$CREATED_LIST" ]; then
        info "Menghapus file yang ditambahkan tema"
        while read -r f; do
            [ -n "$f" ] && run rm -f "$PANEL_DIR/$f"
        done < "$CREATED_LIST"
    fi
    run rm -rf "$BACKUP_DIR"
    fix_owner

    build_frontend
    ok "Tema Enigma dihapus, tampilan bawaan dipulihkan."
}

do_status() {
    check_panel
    prepare_theme
    local f total=0 same=0
    while read -r f; do
        total=$((total + 1))
        if [ -f "$PANEL_DIR/$f" ] && [ "$(sha "$PANEL_DIR/$f")" = "$(sha "$THEME_DIR/$f")" ]; then same=$((same + 1)); fi
    done < <(theme_files)
    if [ "$same" -eq "$total" ]; then
        ok "Enigma terpasang penuh ($same/$total file)."
    elif [ "$same" -eq 0 ]; then
        info "Enigma belum terpasang."
    else
        warn "Terpasang sebagian ($same/$total file cocok). Jalankan install lagi."
    fi
    [ -d "$ORIG_DIR" ] && info "Cadangan asli tersedia di $BACKUP_DIR" || true
}

case "$ACTION" in
    install)   do_install ;;
    uninstall) do_uninstall ;;
    status)    do_status ;;
esac
