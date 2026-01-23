#!/bin/bash
#
# organize_downloads.sh - Organizes files in ~/Downloads by type
#
# Usage: ./organize_downloads.sh [-n]
#   -n    Dry-run mode (preview changes without moving files)
#

set -euo pipefail

# Detect bash version for compatibility
BASH_MAJOR="${BASH_VERSINFO[0]}"
USE_MODERN_BASH=false
if [[ "$BASH_MAJOR" -ge 4 ]]; then
    USE_MODERN_BASH=true
fi

# Configuration
DOWNLOADS_DIR="$(pwd)"
SCRIPT_NAME="$(basename "$0")"
LOG_FILE="$DOWNLOADS_DIR/organize_$(date +%Y%m%d_%H%M%S).log"
DRY_RUN=false

# Parse arguments
while getopts "n" opt; do
    case $opt in
        n) DRY_RUN=true ;;
        *) echo "Usage: $0 [-n]"; exit 1 ;;
    esac
done

# Category definitions (extension -> folder)
# Use associative array on bash 4+, fallback function on bash 3.x
if [[ "$USE_MODERN_BASH" == true ]]; then
    declare -A EXT_MAP=(
        # Images
        [jpg]="Images" [jpeg]="Images" [png]="Images" [gif]="Images"
        [bmp]="Images" [svg]="Images" [webp]="Images" [ico]="Images"
        [tiff]="Images" [heic]="Images"

        # Documents
        [pdf]="Documents" [doc]="Documents" [docx]="Documents" [txt]="Documents"
        [odt]="Documents" [rtf]="Documents" [md]="Documents" [markdown]="Documents"

        # Compressed
        [zip]="Compressed" [tar]="Compressed" [gz]="Compressed" [tgz]="Compressed"
        [bz2]="Compressed" [xz]="Compressed" [7z]="Compressed" [rar]="Compressed"

        # Disk Images
        [iso]="DiskImages" [img]="DiskImages" [dmg]="DiskImages"
        [vmdk]="DiskImages" [vhd]="DiskImages" [qcow2]="DiskImages"

        # Executables
        [sh]="Executables" [appimage]="Executables" [deb]="Executables"
        [rpm]="Executables" [exe]="Executables" [msi]="Executables"
        [bin]="Executables" [run]="Executables"

        # Structured Data
        [json]="Structured_Data" [jsonl]="Structured_Data" [xml]="Structured_Data"
        [csv]="Structured_Data" [yaml]="Structured_Data" [yml]="Structured_Data"
        [html]="Structured_Data" [har]="Structured_Data" [toml]="Structured_Data"

        # Media
        [mp4]="Media" [mkv]="Media" [avi]="Media" [mov]="Media"
        [mp3]="Media" [wav]="Media" [flac]="Media" [ogg]="Media" [webm]="Media"

        # 3D Models
        [stl]="3D_Models" [obj]="3D_Models" [blend]="3D_Models"
        [fbx]="3D_Models" [3ds]="3D_Models"

        # Torrents
        [torrent]="Torrents"
    )
fi

# Fallback function for bash 3.x extension lookup
get_ext_category() {
    local ext="$1"
    case "$ext" in
        # Images
        jpg|jpeg|png|gif|bmp|svg|webp|ico|tiff|heic) echo "Images" ;;
        # Documents
        pdf|doc|docx|txt|odt|rtf|md|markdown) echo "Documents" ;;
        # Compressed
        zip|tar|gz|tgz|bz2|xz|7z|rar) echo "Compressed" ;;
        # Disk Images
        iso|img|dmg|vmdk|vhd|qcow2) echo "DiskImages" ;;
        # Executables
        sh|appimage|deb|rpm|exe|msi|bin|run) echo "Executables" ;;
        # Structured Data
        json|jsonl|xml|csv|yaml|yml|html|har|toml) echo "Structured_Data" ;;
        # Media
        mp4|mkv|avi|mov|mp3|wav|flac|ogg|webm) echo "Media" ;;
        # 3D Models
        stl|obj|blend|fbx|3ds) echo "3D_Models" ;;
        # Torrents
        torrent) echo "Torrents" ;;
        # Unknown
        *) echo "" ;;
    esac
}

# Cross-platform lowercase conversion
to_lowercase() {
    if [[ "$USE_MODERN_BASH" == true ]]; then
        echo "${1,,}"
    else
        echo "$1" | tr '[:upper:]' '[:lower:]'
    fi
}

# Counters
if [[ "$USE_MODERN_BASH" == true ]]; then
    declare -A CATEGORY_COUNTS
fi
CATEGORY_COUNTS_FILE=""
TOTAL_MOVED=0
TOTAL_SKIPPED=0
DIRS_MOVED=0

# Initialize category counts (bash 3.x uses temp file)
init_category_counts() {
    if [[ "$USE_MODERN_BASH" == false ]]; then
        CATEGORY_COUNTS_FILE=$(mktemp)
        trap 'rm -f "$CATEGORY_COUNTS_FILE"' EXIT
    fi
}

# Increment category count
increment_category_count() {
    local category="$1"
    if [[ "$USE_MODERN_BASH" == true ]]; then
        CATEGORY_COUNTS[$category]=$((${CATEGORY_COUNTS[$category]:-0} + 1))
    else
        echo "$category" >> "$CATEGORY_COUNTS_FILE"
    fi
}

# Print category summary
print_category_summary() {
    if [[ "$USE_MODERN_BASH" == true ]]; then
        for category in "${!CATEGORY_COUNTS[@]}"; do
            log "  $category: ${CATEGORY_COUNTS[$category]}"
        done | sort
    else
        if [[ -f "$CATEGORY_COUNTS_FILE" ]]; then
            sort "$CATEGORY_COUNTS_FILE" | uniq -c | while read count category; do
                log "  $category: $count"
            done
            rm -f "$CATEGORY_COUNTS_FILE"
        fi
    fi
}

# Logging function
log() {
    local msg="$1"
    echo "$msg"
    if [[ "$DRY_RUN" == false ]]; then
        echo "$(date '+%Y-%m-%d %H:%M:%S') - $msg" >> "$LOG_FILE"
    fi
}

# Get unique destination path (handles duplicates)
get_unique_path() {
    local dest_dir="$1"
    local filename="$2"
    local base="${filename%.*}"
    local ext="${filename##*.}"
    local dest_path="$dest_dir/$filename"
    local counter=1

    # Handle files without extension
    if [[ "$base" == "$ext" ]]; then
        ext=""
    fi

    while [[ -e "$dest_path" ]]; do
        if [[ -n "$ext" && "$base" != "$ext" ]]; then
            dest_path="$dest_dir/${base}_${counter}.${ext}"
        else
            dest_path="$dest_dir/${filename}_${counter}"
        fi
        ((counter++))
    done

    echo "$dest_path"
}

# Determine category for a file
get_category() {
    local filepath="$1"
    local filename="$(basename "$filepath")"

    # Handle .tar.gz and similar double extensions
    if [[ "$filename" =~ \.(tar\.gz|tar\.bz2|tar\.xz)$ ]]; then
        echo "Compressed"
        return
    fi

    # Get extension (lowercase)
    local ext="${filename##*.}"
    ext=$(to_lowercase "$ext")

    # Check if extension is in our map (version-aware)
    local category_match=""
    if [[ "$USE_MODERN_BASH" == true ]]; then
        category_match="${EXT_MAP[$ext]:-}"
    else
        category_match=$(get_ext_category "$ext")
    fi

    if [[ -n "$category_match" ]]; then
        echo "$category_match"
        return
    fi

    # For files without extension or unknown extension, use file command
    local file_type
    file_type=$(file -b "$filepath" 2>/dev/null || echo "unknown")

    case "$file_type" in
        *ELF*executable*|*ELF*shared*|*Mach-O*executable*|*Mach-O*64-bit*)
            echo "Executables"
            return
            ;;
        *ASCII*text*|*UTF-8*text*)
            echo "Documents"
            return
            ;;
        *image*|*PNG*|*JPEG*|*GIF*)
            echo "Images"
            return
            ;;
        *gzip*|*Zip*|*compressed*|*archive*)
            echo "Compressed"
            return
            ;;
        *PDF*)
            echo "Documents"
            return
            ;;
    esac

    # Unknown type
    echo "Maybe_Trash"
}

# Move file to category folder
move_file() {
    local filepath="$1"
    local category="$2"
    local filename="$(basename "$filepath")"
    local dest_dir="$DOWNLOADS_DIR/$category"

    # Create category directory if needed
    if [[ "$DRY_RUN" == false ]]; then
        mkdir -p "$dest_dir"
    fi

    # Get unique destination path
    local dest_path
    dest_path=$(get_unique_path "$dest_dir" "$filename")

    if [[ "$DRY_RUN" == true ]]; then
        log "[DRY-RUN] Would move: $filename -> $category/"
    else
        mv "$filepath" "$dest_path"
        log "Moved: $filename -> $category/"
    fi

    # Update counters
    increment_category_count "$category"
    TOTAL_MOVED=$((TOTAL_MOVED + 1))
}

# Move directory to Directories folder
move_directory() {
    local dirpath="$1"
    local dirname="$(basename "$dirpath")"
    local dest_dir="$DOWNLOADS_DIR/Directories"

    if [[ "$DRY_RUN" == false ]]; then
        mkdir -p "$dest_dir"
    fi

    local dest_path
    dest_path=$(get_unique_path "$dest_dir" "$dirname")

    if [[ "$DRY_RUN" == true ]]; then
        log "[DRY-RUN] Would move directory: $dirname -> Directories/"
    else
        mv "$dirpath" "$dest_path"
        log "Moved directory: $dirname -> Directories/"
    fi

    DIRS_MOVED=$((DIRS_MOVED + 1))
}

# Move macOS .app bundle to Applications folder
move_app_bundle() {
    local apppath="$1"
    local appname="$(basename "$apppath")"
    local dest_dir="$DOWNLOADS_DIR/Applications"

    if [[ "$DRY_RUN" == false ]]; then
        mkdir -p "$dest_dir"
    fi

    local dest_path
    dest_path=$(get_unique_path "$dest_dir" "$appname")

    if [[ "$DRY_RUN" == true ]]; then
        log "[DRY-RUN] Would move app: $appname -> Applications/"
    else
        mv "$apppath" "$dest_path"
        log "Moved app: $appname -> Applications/"
    fi

    increment_category_count "Applications"
    TOTAL_MOVED=$((TOTAL_MOVED + 1))
}

# Main execution
main() {
    init_category_counts
    log "=========================================="
    log "Downloads Organizer - Started"
    if [[ "$DRY_RUN" == true ]]; then
        log "Running in DRY-RUN mode (no changes will be made)"
    fi
    log "=========================================="

    cd "$DOWNLOADS_DIR"

    # Define category folders to skip
    local -a CATEGORY_FOLDERS=(
        "Images" "Documents" "Compressed" "DiskImages" "Executables"
        "Structured_Data" "Media" "3D_Models" "Torrents" "Maybe_Trash"
        "Directories" "Applications"
    )

    # Process files first
    log ""
    log "Processing files..."
    log "------------------------------------------"

    for item in "$DOWNLOADS_DIR"/*; do
        [[ -e "$item" ]] || continue

        local basename="$(basename "$item")"

        # Skip the script itself
        if [[ "$basename" == "$SCRIPT_NAME" ]]; then
            log "Skipping self: $basename"
            TOTAL_SKIPPED=$((TOTAL_SKIPPED + 1))
            continue
        fi

        # Skip log files
        if [[ "$basename" =~ ^organize_.*\.log$ ]]; then
            log "Skipping log file: $basename"
            TOTAL_SKIPPED=$((TOTAL_SKIPPED + 1))
            continue
        fi

        # Handle directories
        if [[ -d "$item" ]]; then
            # Skip category folders
            local is_category=false
            for cat in "${CATEGORY_FOLDERS[@]}"; do
                if [[ "$basename" == "$cat" ]]; then
                    is_category=true
                    break
                fi
            done

            if [[ "$is_category" == true ]]; then
                log "Skipping category folder: $basename"
                TOTAL_SKIPPED=$((TOTAL_SKIPPED + 1))
                continue
            fi

            # Handle macOS .app bundles
            if [[ "$basename" == *.app ]]; then
                move_app_bundle "$item"
                continue
            fi

            # Move non-category directory
            move_directory "$item"
            continue
        fi

        # Handle regular files
        if [[ -f "$item" ]]; then
            local category
            category=$(get_category "$item")
            move_file "$item" "$category"
        fi
    done

    # Clean up empty directories
    if [[ "$DRY_RUN" == false ]]; then
        log ""
        log "Cleaning up empty directories..."
        log "------------------------------------------"

        find "$DOWNLOADS_DIR" -mindepth 1 -maxdepth 1 -type d -empty -exec rmdir {} \; 2>/dev/null || true
    fi

    # Print summary
    log ""
    log "=========================================="
    log "SUMMARY"
    log "=========================================="
    log "Total files moved: $TOTAL_MOVED"
    log "Total directories moved: $DIRS_MOVED"
    log "Total items skipped: $TOTAL_SKIPPED"
    log ""
    log "Files by category:"
    print_category_summary

    if [[ "$DRY_RUN" == false ]]; then
        log ""
        log "Log file: $LOG_FILE"
    fi

    log "=========================================="
    log "Done!"
}

main "$@"
