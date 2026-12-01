#!/usr/bin/env bash
# Per-screen cache lists share one photo directory.
# A photo file is removed only when no screen still lists it.
set -euo pipefail

usage() {
    echo "usage: cachectl.sh stat|touch|trim|clear DIR INSTANCE [MAX] [ASSET]" >&2
    exit 2
}

is_safe_id() {
    [[ "$1" =~ ^[A-Za-z0-9-]+$ ]]
}

[[ $# -ge 3 ]] || usage
command_name="$1"
cache_dir="$2"
instance="$3"
is_safe_id "$instance" || usage

files_dir="$cache_dir/files"
inst_dir="$cache_dir/instances"
manifest="$inst_dir/$instance"

mkdir -p "$cache_dir"
exec 9>"$cache_dir/lock"
flock 9

referenced_elsewhere() {
    local asset="$1"
    local pending="$2"
    local file
    if [[ -n "$pending" && -f "$pending" ]] && grep -qxF -- "$asset" "$pending"; then
        return 0
    fi
    shopt -s nullglob
    for file in "$inst_dir"/*; do
        [[ "$(basename "$file")" == "$instance" ]] && continue
        if grep -qxF -- "$asset" "$file"; then
            return 0
        fi
    done
    return 1
}

delete_asset_files() {
    local asset="$1"
    rm -f \
        "$files_dir/$asset.jpg" \
        "$files_dir/$asset.png" \
        "$files_dir/$asset.webp" \
        "$files_dir/$asset.gif" \
        "$files_dir/$asset.heic" \
        "$files_dir/$asset.part"
}

drop_oldest_until() {
    local pending="$1"
    local max="$2"
    local count old
    while true; do
        count="$(grep -c . "$pending" || true)"
        if (( count <= max )); then
            break
        fi
        old="$(head -n 1 "$pending")"
        tail -n +2 "$pending" > "$pending.next"
        mv "$pending.next" "$pending"
        if ! referenced_elsewhere "$old" "$pending"; then
            delete_asset_files "$old"
        fi
    done
}

case "$command_name" in
    stat)
        count=0
        bytes=0
        if [[ -f "$manifest" ]]; then
            while IFS= read -r asset || [[ -n "$asset" ]]; do
                [[ -z "$asset" ]] && continue
                count=$((count + 1))
                for ext in jpg png webp gif heic; do
                    file="$files_dir/$asset.$ext"
                    if [[ -s "$file" ]]; then
                        bytes=$((bytes + $(stat -c %s "$file")))
                        break
                    fi
                done
            done < "$manifest"
        fi
        printf '%s %s\n' "$count" "$bytes"
        ;;
    touch)
        [[ $# -eq 5 ]] || usage
        max_photos="$4"
        asset="$5"
        [[ "$max_photos" =~ ^[0-9]+$ ]] || usage
        is_safe_id "$asset" || usage
        if (( max_photos < 1 )); then
            max_photos=1
        fi
        mkdir -p "$files_dir" "$inst_dir"
        pending="$(mktemp)"
        if [[ -f "$manifest" ]]; then
            grep -vxF -- "$asset" "$manifest" > "$pending" || true
        fi
        printf '%s\n' "$asset" >> "$pending"
        drop_oldest_until "$pending" "$max_photos"
        mv "$pending" "$manifest"
        ;;
    trim)
        [[ $# -eq 4 ]] || usage
        max_photos="$4"
        [[ "$max_photos" =~ ^[0-9]+$ ]] || usage
        if (( max_photos < 1 )); then
            max_photos=1
        fi
        mkdir -p "$inst_dir"
        pending="$(mktemp)"
        if [[ -f "$manifest" ]]; then
            cat "$manifest" > "$pending"
        fi
        drop_oldest_until "$pending" "$max_photos"
        mv "$pending" "$manifest"
        ;;
    clear)
        mkdir -p "$inst_dir"
        pending="$(mktemp)"
        : > "$pending"
        if [[ -f "$manifest" ]]; then
            while IFS= read -r asset || [[ -n "$asset" ]]; do
                [[ -z "$asset" ]] && continue
                if ! referenced_elsewhere "$asset" "$pending"; then
                    delete_asset_files "$asset"
                fi
            done < "$manifest"
            rm -f "$manifest"
        fi
        rm -f "$pending"
        ;;
    list)
        if [[ -f "$manifest" ]]; then
            while IFS= read -r asset || [[ -n "$asset" ]]; do
                [[ -z "$asset" ]] && continue
                for ext in jpg png webp gif heic; do
                    if [[ -s "$files_dir/$asset.$ext" ]]; then
                        printf '%s\n' "$asset"
                        break
                    fi
                done
            done < "$manifest"
        fi
        ;;
    *)
        usage
        ;;
esac
