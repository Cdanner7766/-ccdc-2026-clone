#!/bin/bash
# backup.sh — backs up critical system configuration files
# Usage: sudo bash backup.sh [backup_dir]
# Default backup dir: /root/.backups/<timestamp>

BACKUP_ROOT="${1:-/root/.backups}"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_DIR="${BACKUP_ROOT}/${TIMESTAMP}"
MANIFEST="${BACKUP_DIR}/MANIFEST.txt"
ARCHIVE="${BACKUP_ROOT}/backup_${TIMESTAMP}.tar.gz"

if [ "$(id -u)" -ne 0 ]; then
    echo "Error: must be run as root"
    exit 1
fi

mkdir -p "$BACKUP_DIR"

log() {
    echo "[+] $*"
}

backup_path() {
    local src="$1"
    if [ ! -e "$src" ]; then
        echo "  [skip] $src (not found)" >> "$MANIFEST"
        return
    fi
    local dest="${BACKUP_DIR}${src}"
    mkdir -p "$(dirname "$dest")"
    cp -a "$src" "$dest" 2>/dev/null && \
        echo "  [ok]   $src" >> "$MANIFEST" || \
        echo "  [err]  $src" >> "$MANIFEST"
}

# ── Manifest header ────────────────────────────────────────────────────────────
echo "Backup created: $(date)" > "$MANIFEST"
echo "Host: $(hostname)" >> "$MANIFEST"
echo "──────────────────────────────────────────" >> "$MANIFEST"

# ── Users & authentication ────────────────────────────────────────────────────
log "Backing up user/auth files..."
for f in /etc/passwd /etc/shadow /etc/group /etc/gshadow /etc/sudoers; do
    backup_path "$f"
done
backup_path /etc/sudoers.d
backup_path /etc/security
backup_path /etc/pam.d

# ── SSH ───────────────────────────────────────────────────────────────────────
log "Backing up SSH configuration..."
backup_path /etc/ssh

# Root and user SSH keys/known_hosts
backup_path /root/.ssh
for home in /home/*/; do
    [ -d "${home}.ssh" ] && backup_path "${home}.ssh"
done

# ── Network ───────────────────────────────────────────────────────────────────
log "Backing up network configuration..."
for f in /etc/hosts /etc/hostname /etc/resolv.conf /etc/nsswitch.conf \
          /etc/network /etc/NetworkManager /etc/sysconfig/network-scripts \
          /etc/netplan; do
    backup_path "$f"
done

# Capture current routing table and active connections
ip route show > "${BACKUP_DIR}/ip_route.txt" 2>/dev/null
(ss -plnt 2>/dev/null || netstat -tlpn 2>/dev/null) > "${BACKUP_DIR}/listening_ports.txt"

# ── System / init ─────────────────────────────────────────────────────────────
log "Backing up system/init configuration..."
backup_path /etc/fstab
backup_path /etc/crontab
backup_path /etc/cron.d
backup_path /etc/cron.daily
backup_path /etc/cron.hourly
backup_path /etc/cron.weekly
backup_path /etc/cron.monthly
backup_path /etc/rc.local
backup_path /etc/environment
backup_path /etc/profile
backup_path /etc/profile.d
backup_path /etc/sysctl.conf
backup_path /etc/sysctl.d

# Per-user crontabs
crontab_dir=/var/spool/cron
[ -d "$crontab_dir" ] && backup_path "$crontab_dir"
crontab_dir=/var/spool/cron/crontabs
[ -d "$crontab_dir" ] && backup_path "$crontab_dir"

# ── Systemd units (only non-vendor units) ────────────────────────────────────
backup_path /etc/systemd

# ── Web servers ───────────────────────────────────────────────────────────────
log "Backing up web server configuration..."
for dir in /etc/apache2 /etc/httpd /etc/nginx /etc/lighttpd; do
    backup_path "$dir"
done

# ── Databases ────────────────────────────────────────────────────────────────
log "Backing up database configuration..."
for dir in /etc/mysql /etc/postgresql /etc/mongod.conf /etc/redis; do
    backup_path "$dir"
done

# ── Firewall ──────────────────────────────────────────────────────────────────
log "Backing up firewall rules..."
backup_path /etc/iptables
backup_path /etc/nftables.conf
backup_path /etc/nftables.d
iptables-save > "${BACKUP_DIR}/iptables_rules.txt" 2>/dev/null
ip6tables-save > "${BACKUP_DIR}/ip6tables_rules.txt" 2>/dev/null

# ── PHP ───────────────────────────────────────────────────────────────────────
log "Backing up PHP configuration..."
for phpdir in /etc/php /etc/php5 /etc/php7 /etc/php8; do
    backup_path "$phpdir"
done

# ── Logging / audit ───────────────────────────────────────────────────────────
log "Backing up logging configuration..."
backup_path /etc/rsyslog.conf
backup_path /etc/rsyslog.d
backup_path /etc/audit
backup_path /etc/logrotate.conf
backup_path /etc/logrotate.d

# ── Wazuh ────────────────────────────────────────────────────────────────────
backup_path /var/ossec/etc

# ── Finish manifest ───────────────────────────────────────────────────────────
echo "──────────────────────────────────────────" >> "$MANIFEST"
echo "Backup complete: $(date)" >> "$MANIFEST"

# ── Create compressed archive ─────────────────────────────────────────────────
log "Creating archive ${ARCHIVE}..."
tar -czf "$ARCHIVE" -C "$BACKUP_ROOT" "$TIMESTAMP" 2>/dev/null
rm -rf "$BACKUP_DIR"

if [ -f "$ARCHIVE" ]; then
    SIZE=$(du -sh "$ARCHIVE" | cut -f1)
    echo ""
    echo "Backup complete!"
    echo "  Archive : $ARCHIVE"
    echo "  Size    : $SIZE"
    echo ""
    echo "To restore: sudo bash restore.sh $ARCHIVE"
else
    echo "Error: archive not created"
    exit 1
fi
