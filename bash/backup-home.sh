#!/usr/bin/env bash
set -euo pipefail

# ================= CONFIGURATION =================
# Update DRIVE_MOUNT if your Seagate drive mounts under a different label
DRIVE_MOUNT="/run/media/${USER}/Backup Plus"
DEST_DIR="${DRIVE_MOUNT}/fedora-3520/hajek/"
SOURCE_DIR="${HOME}/"
LOG_FILE="${HOME}/.local/state/home-backup.log"
ACL_BACKUP_FILE="${DEST_DIR}/home-permissions.acl.gz"

# Add folders or patterns to exclude (relative to your home directory)
EXCLUDES=(
    ".cache/"
    ".local/share/Trash/"
    ".local/share/containers/"
    ".local/share/Steam/"
    ".var/app/*/cache/"
    "Downloads/*.iso"
    "VirtualBox VMs/"
    ".local/share/libvirt/"
)
# =================================================

DRY_RUN=""
DELETE_FLAG=""

# Parse optional CLI flags
for arg in "$@"; do
    case "$arg" in
        --dry-run|-n)
            DRY_RUN="--dry-run"
            echo ">>> DRY RUN MODE ENABLED (no files will be modified) <<<"
            ;;
        --delete)
            DELETE_FLAG="--delete"
            echo ">>> DELETE MODE ENABLED (removed local files will be purged from backup) <<<"
            ;;
        --help|-h)
            echo "Usage: $(basename "$0") [--dry-run|-n] [--delete]"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg"
            echo "Usage: $(basename "$0") [--dry-run|-n] [--delete]"
            exit 1
            ;;
    esac
done

# 1. Verify the external drive is actually mounted
if ! mountpoint -q "$DRIVE_MOUNT"; then
    echo "ERROR: External drive is not mounted at '$DRIVE_MOUNT'."
    echo "Plug in the Seagate drive (or check its exact mount path via 'lsblk -f') and try again."
    exit 1
fi

# 2. Ensure backup target directory and log directory exist
mkdir -p "$DEST_DIR"
mkdir -p "$(dirname "$LOG_FILE")"

# 3. Dump Linux permissions & ACLs before syncing to NTFS
if [[ -z "$DRY_RUN" ]]; then
    echo "Saving Linux file permissions and ACLs to ${ACL_BACKUP_FILE}..."
    # -p (absolute/relative paths as given), -R (recursive), -s (skip files with only base entries)
    # Note: Omitting -s saves EVERY file's +x executable bit, which is essential for NTFS backups
    getfacl -R "$SOURCE_DIR" 2>/dev/null | gzip > "$ACL_BACKUP_FILE"
else
    echo ">>> DRY RUN: Skipping ACL permissions dump <<<"
fi

# 4. Build rsync exclude arguments
EXCLUDE_ARGS=()
for item in "${EXCLUDES[@]}"; do
    EXCLUDE_ARGS+=("--exclude=${item}")
done

echo "Starting backup of ${SOURCE_DIR} -> ${DEST_DIR}"
echo "Logging output to ${LOG_FILE}"

# 5. Run rsync with NTFS-safe flags
rsync -rltDv \
    --modify-window=1 \
    --no-perms \
    --no-owner \
    --no-group \
    --info=progress2 \
    --human-readable \
    --log-file="$LOG_FILE" \
    $DRY_RUN \
    $DELETE_FLAG \
    "${EXCLUDE_ARGS[@]}" \
    "$SOURCE_DIR" \
    "$DEST_DIR"

echo "Backup completed successfully at $(date)."

