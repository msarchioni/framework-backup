#!/bin/bash
# Script di backup automatico per Framework Desktop
# Combina Timeshift (sistema) + rsync (home)

BACKUP_DISK="/dev/nvme1n1"
BACKUP_MOUNT="/mnt/backup"
LOG_FILE="/var/log/framework-backup.log"
HOME_BACKUP_DIR="$BACKUP_MOUNT/home-backup"

# Funzione di logging
log_message() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

# Banner iniziale
log_message "=========================================="
log_message "Avvio backup automatico Framework Desktop"
log_message "=========================================="

# Verifica che il disco sia montato
if ! mountpoint -q "$BACKUP_MOUNT"; then
    log_message "ERROR: Disco backup non montato in $BACKUP_MOUNT"
    exit 1
fi

# Verifica spazio disponibile
AVAILABLE_SPACE=$(df -BG "$BACKUP_MOUNT" | awk 'NR==2 {print $4}' | sed 's/G//')
log_message "Spazio disponibile: ${AVAILABLE_SPACE}GB"

if [ "$AVAILABLE_SPACE" -lt 50 ]; then
    log_message "WARNING: Spazio disponibile basso: ${AVAILABLE_SPACE}GB"
fi

# ========================================
# FASE 1: Snapshot Timeshift del sistema
# ========================================
log_message "FASE 1: Creazione snapshot Timeshift..."

if sudo timeshift --create --comments "Automated backup $(date +%Y%m%d_%H%M)" --tags D >> "$LOG_FILE" 2>&1; then
    log_message "✓ Snapshot Timeshift completato con successo"
else
    log_message "✗ ERROR: Snapshot Timeshift fallito"
    exit 1
fi

# ========================================
# FASE 2: Backup incrementale /home
# ========================================
log_message "FASE 2: Backup dati utente (/home)..."

# Crea directory se non esiste
mkdir -p "$HOME_BACKUP_DIR"

# Backup incrementale con hard links per risparmiare spazio
CURRENT_BACKUP="$HOME_BACKUP_DIR/$(date +%Y%m%d_%H%M)"
LATEST_LINK="$HOME_BACKUP_DIR/latest"

# Opzioni rsync per backup incrementale intelligente
RSYNC_OPTS=(
    -aAXv
    --delete
    --delete-excluded
    --exclude='.cache/'
    --exclude='.local/share/Trash/'
    --exclude='*.tmp'
    --exclude='.thumbnails/'
    --exclude='lost+found/'
)

# Se esiste backup precedente, usa hard links
if [ -d "$LATEST_LINK" ]; then
    RSYNC_OPTS+=(--link-dest="$LATEST_LINK")
    log_message "Backup incrementale (link-dest: $LATEST_LINK)"
else
    log_message "Primo backup completo di /home"
fi

# Esegui backup
if rsync "${RSYNC_OPTS[@]}" /home/ "$CURRENT_BACKUP/" >> "$LOG_FILE" 2>&1; then
    log_message "✓ Backup /home completato"
    
    # Aggiorna symlink "latest"
    ln -nsf "$CURRENT_BACKUP" "$LATEST_LINK"
    log_message "✓ Link 'latest' aggiornato"
else
    log_message "✗ WARNING: Backup /home completato con errori (vedi log)"
fi

# ========================================
# FASE 3: Backup extra configurazioni GRUB
# ========================================
log_message "FASE 3: Backup configurazioni GRUB..."

GRUB_BACKUP_DIR="$BACKUP_MOUNT/grub-backup"
mkdir -p "$GRUB_BACKUP_DIR"

if cp /etc/default/grub "$GRUB_BACKUP_DIR/grub-$(date +%Y%m%d)" 2>> "$LOG_FILE"; then
    log_message "✓ Backup GRUB config salvato"
else
    log_message "✗ WARNING: Backup GRUB fallito"
fi

# ========================================
# FASE 4: Cleanup vecchi backup
# ========================================
log_message "FASE 4: Cleanup vecchi snapshot..."

# Mantieni solo gli ultimi 7 snapshot Timeshift
sudo timeshift --delete --older-than 7 >> "$LOG_FILE" 2>&1

# Mantieni solo gli ultimi 14 backup /home
find "$HOME_BACKUP_DIR" -maxdepth 1 -type d -name "2*" | sort -r | tail -n +15 | while read dir; do
    log_message "Rimozione vecchio backup: $dir"
    rm -rf "$dir"
done

# ========================================
# RIEPILOGO FINALE
# ========================================
FINAL_SPACE=$(df -BG "$BACKUP_MOUNT" | awk 'NR==2 {print $4}' | sed 's/G//')
USED_SPACE=$(df -BG "$BACKUP_MOUNT" | awk 'NR==2 {print $3}' | sed 's/G//')

log_message "=========================================="
log_message "Backup completato con successo!"
log_message "Spazio usato: ${USED_SPACE}GB"
log_message "Spazio disponibile: ${FINAL_SPACE}GB"
log_message "=========================================="

exit 0
