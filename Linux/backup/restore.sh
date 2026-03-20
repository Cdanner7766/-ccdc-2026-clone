#!/bin/bash
# restore.sh — restore system configuration from a backup archive
# Usage: sudo bash restore.sh <backup.tar.gz> [--dry-run]
#
# Options:
#   --dry-run   list what would be restored without touching the filesystem

ARCHIVE="$1"
DRY_RUN=false

for arg in "$@"; do
    [ "$arg" = "--dry-run" ] && DRY_RUN=true
done

if [ -z "$ARCHIVE" ]; then
    echo "Usage: sudo bash restore.sh <backup.tar.gz> [--dry-run]"
    exit 1
fi

if [ ! -f "$ARCHIVE" ]; then
    echo "Error: archive not found: $ARCHIVE"
    exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "Error: must be run as root"
    exit 1
fi

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

log() { echo "[+] $*"; }
warn() { echo "[!] $*"; }

# ── Extract archive ───────────────────────────────────────────────────────────
log "Extracting $ARCHIVE ..."
tar -xzf "$ARCHIVE" -C "$WORK_DIR" 2>/dev/null
if [ $? -ne 0 ]; then
    echo "Error: failed to extract archive"
    exit 1
fi

# Find the timestamped subdirectory inside the archive
BACKUP_DIR=$(find "$WORK_DIR" -mindepth 1 -maxdepth 1 -type d | head -1)
if [ -z "$BACKUP_DIR" ]; then
    echo "Error: unexpected archive structure"
    exit 1
fi

if [ "$DRY_RUN" = true ]; then
    echo "=== DRY RUN — no files will be written ==="
fi

# ── Show manifest if present ──────────────────────────────────────────────────
MANIFEST="${BACKUP_DIR}/MANIFEST.txt"
if [ -f "$MANIFEST" ]; then
    echo ""
    cat "$MANIFEST"
    echo ""
fi

RESTORED=0
SKIPPED=0
ERRORS=0

# ── Restore a single path from the backup ────────────────────────────────────
restore_path() {
    local rel_src="$1"    # path relative to BACKUP_DIR (e.g. /etc/passwd)
    local src="${BACKUP_DIR}${rel_src}"
    local dest="$rel_src"

    if [ ! -e "$src" ]; then
        return
    fi

    if [ "$DRY_RUN" = true ]; then
        echo "  [would restore] $dest"
        RESTORED=$((RESTORED + 1))
        return
    fi

    mkdir -p "$(dirname "$dest")" 2>/dev/null
    if cp -a "$src" "$dest" 2>/dev/null; then
        echo "  [ok]   $dest"
        RESTORED=$((RESTORED + 1))
    else
        warn "  [err]  $dest"
        ERRORS=$((ERRORS + 1))
    fi
}

# ── Walk every path that was captured under /etc and other roots ─────────────
log "Restoring files..."

# Iterate all files captured under recognisable root paths
for root_dir in etc root home var; do
    src_root="${BACKUP_DIR}/${root_dir}"
    [ -d "$src_root" ] || continue

    while IFS= read -r -d '' entry; do
        # entry is absolute path inside BACKUP_DIR, e.g.:
        #   /tmp/work/20240101_120000/etc/passwd
        rel="${entry#$BACKUP_DIR}"   # => /etc/passwd
        restore_path "$rel"
    done < <(find "$src_root" -not -type d -print0)
done

# ── Prompt to reload services ─────────────────────────────────────────────────
if [ "$DRY_RUN" = false ] && [ $RESTORED -gt 0 ]; then
    echo ""
    log "Restored $RESTORED file(s), $ERRORS error(s)."
    echo ""
    echo "You may need to reload affected services, e.g.:"
    echo "  systemctl reload sshd"
    echo "  systemctl reload nginx || systemctl reload apache2"
    echo "  iptables-restore < ${BACKUP_DIR}/iptables_rules.txt"
elif [ "$DRY_RUN" = true ]; then
    echo ""
    echo "Dry run complete — $RESTORED file(s) would be restored."
fi
