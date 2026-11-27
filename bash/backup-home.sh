#!/usr/bin/env bash
set -euo pipefail

# ================= CONFIGURATION =================
# Keep double quotes around the path and do NOT use backslashes for spaces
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

RSYNC_OPTS=()
DRY_RUN=false
STRICT_MODE=false

# Parse optional CLI flags
for arg in "$@"; do
    case "$arg" in
        --dry-run|-n)
            DRY_RUN=true
            RSYNC_OPTS+=("--dry-run")
            echo ">>> DRY RUN MODE ENABLED (no files will be modified) <<<"
            ;;
        --delete)
            RSYNC_OPTS+=("--delete")
            echo ">>> DELETE MODE ENABLED (removed local files will be purged from backup) <<<"
            ;;
        --strict)
            STRICT_MODE=true
            echo ">>> STRICT MODE ENABLED (will abort if NTFS-illegal filenames are found) <<<"
            ;;
        --help|-h)
            echo "Usage: $(basename "$0") [--dry-run|-n] [--delete] [--strict]"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg"
            echo "Usage: $(basename "$0") [--dry-run|-n] [--delete] [--strict]"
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

# 3. Pre-flight check for NTFS-illegal characters in filenames
echo "Scanning for NTFS-incompatible filenames in ${SOURCE_DIR}..."
FIND_PRUNE_ARGS=()
for item in "${EXCLUDES[@]}"; do
    # Strip trailing slash for find -path matching
    clean_item="${item%/}"
    FIND_PRUNE_ARGS+=(-path "${HOME}/${clean_item}" -prune -o)
done

# Find files/folders containing : * ? " < > | \ or ending in a space or period
BAD_FILES=$(find "$HOME" "${FIND_PRUNE_ARGS[@]}" \
    \( -name '*[:*?"<>|\\]*' -o -name '* ' -o -name '*.' \) \
    -not -path "$HOME" \
    -print 2>/dev/null || true)

if [[ -n "$BAD_FILES" ]]; then
    BAD_COUNT=$(printf '%s\n' "$BAD_FILES" | wc -l)
    echo ""
    echo "WARNING: Found ${BAD_COUNT} item(s) with NTFS-illegal characters (:, *, ?, \", <, >, |, \\) or trailing spaces/dots:"
    echo "-------------------------------------------------------------------"
    printf '%s\n' "$BAD_FILES"
    echo "-------------------------------------------------------------------"

    if [[ "$STRICT_MODE" == true ]]; then
        echo "ERROR: Aborting backup because --strict was specified."
        echo "Rename or add the items above to EXCLUDES, then re-run."
        exit 2
    fi

    echo "Note: rsync will skip these items unless they are renamed or added to EXCLUDES."
    echo ""
else
    echo "Pre-flight check passed: No NTFS-illegal filenames found."
fi

# 4. Dump Linux permissions & ACLs before syncing to NTFS
if [[ "$DRY_RUN" == false ]]; then
    echo "Saving Linux file permissions and ACLs to ${ACL_BACKUP_FILE}..."
    # '|| true' ensures a broken symlink or unreadable file won't abort the backup via pipefail
    getfacl -R "$SOURCE_DIR" 2>/dev/null | gzip > "$ACL_BACKUP_FILE" || true
else
    echo ">>> DRY RUN: Skipping ACL permissions dump <<<"
fi

# 5. Build rsync exclude arguments
EXCLUDE_ARGS=()
for item in "${EXCLUDES[@]}"; do
    EXCLUDE_ARGS+=("--exclude=${item}")
done

# Record the current line count of the log file so we only parse errors from THIS run
LOG_START_LINE=0
if [[ -f "$LOG_FILE" ]]; then
    LOG_START_LINE=$(wc -l < "$LOG_FILE")
fi

echo "Starting backup of ${SOURCE_DIR} -> ${DEST_DIR}"
echo "Logging output to ${LOG_FILE}"

# 6. Run rsync and safely capture its exit code without triggering 'set -e'
RSYNC_EXIT=0
rsync -rltDv \
    --modify-window=1 \
    --no-perms \
    --no-owner \
    --no-group \
    --info=progress2 \
    --human-readable \
    --log-file="$LOG_FILE" \
    "${RSYNC_OPTS[@]}" \
    "${EXCLUDE_ARGS[@]}" \
    "$SOURCE_DIR" \
    "$DEST_DIR" || RSYNC_EXIT=$?

# 7. Evaluate rsync exit status and report skipped NTFS-incompatible files
echo ""
case "$RSYNC_EXIT" in
    0)
        echo "Backup completed cleanly at $(date) with 0 errors."
        ;;
    23|24)
        echo "WARNING: Backup finished at $(date) with partial transfer warnings (exit code ${RSYNC_EXIT})."
        echo "This usually means a few files had NTFS-illegal characters (like ':', '?', '*') or vanished during transfer."
        echo "--- Skipped / Problematic Files in This Run ---"
        tail -n +"$((LOG_START_LINE + 1))" "$LOG_FILE" \

            | grep -E "rsync: (mkstemp|recv_generator|send_files|stat|opendir)|failed:" \
            || echo "(Check ${LOG_FILE} for exact warning lines.)"
        echo "-----------------------------------------------"
        ;;
    *)
        echo "ERROR: Backup failed with rsync exit code ${RSYNC_EXIT} at $(date)."
        echo "Check ${LOG_FILE} for details."
        exit "$RSYNC_EXIT"
        ;;
esac
