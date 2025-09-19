#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# compute DB_DIR and LIB_DIR relative to this file if not set
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd "$LIB_DIR/.." && pwd)"
DB_DIR="${DB_DIR:-$BASE_DIR/databases}"

# small UI helper
draw_box_title() {
    local title="$1"
    local width=${2:-60}
    printf '%*s\n' "$width" '' | tr ' ' '='
    printf " %s\n" "$title"
    printf '%*s\n' "$width" '' | tr ' ' '-'
}

create_database() {
    clear
    draw_box_title "Create Database"
    read -rp "Enter Database Name: " dbname
    dbname="$(echo "$dbname" | tr -d '[:space:]')"
    if [ -z "$dbname" ]; then
        echo "Name cannot be empty!"
        read -rp "Press Enter to continue..." _
        return
    fi
    if [[ "$dbname" =~ [^a-zA-Z0-9_\-] ]]; then
        echo "Only letters, numbers, '-' and '_' allowed."
        read -rp "Press Enter to continue..." _
        return
    fi
    if [ -d "$DB_DIR/$dbname" ]; then
        echo "Database '$dbname' already exists!"
    else
        mkdir -p "$DB_DIR/$dbname"
        echo "Database '$dbname' created successfully!"
    fi
    read -rp "Press Enter to continue..." _
}

list_databases() {
    clear
    draw_box_title "Available Databases"
    shopt -s nullglob
    local -a dbs=()
    for d in "$DB_DIR"/*/; do dbs+=("$(basename "${d%/}")"); done
    shopt -u nullglob

    if [ ${#dbs[@]} -eq 0 ]; then
        echo "No databases found."
    else
        printf "%-4s %-30s %-10s\n" "No." "Database Name" "Size"
        printf "%-4s %-30s %-10s\n" "---" "-------------" "----"
        for i in "${!dbs[@]}"; do
            local name="${dbs[$i]}"
            local sz
            sz=$(du -sh "$DB_DIR/$name" 2>/dev/null | awk '{print $1}')
            printf "%-4s %-30s %-10s\n" "$((i+1))." "$name" "${sz:-0}"
        done
    fi
    echo "----------------------------------------"
    read -rp "Press Enter to continue..." _
}

connect_database_interactive() {
    clear
    draw_box_title "Choose Database to Connect"
    shopt -s nullglob
    local -a dbs=()
    for d in "$DB_DIR"/*/; do dbs+=("$(basename "${d%/}")"); done
    shopt -u nullglob

    if [ ${#dbs[@]} -eq 0 ]; then
        echo "No databases to connect."
        read -rp "Press Enter to continue..." _
        return
    fi

    for i in "${!dbs[@]}"; do printf "%3d) %s\n" $((i+1)) "${dbs[$i]}"; done
    echo "----------------------------------------"
    read -rp "Choose database to connect (number or name): " choice

    local selected=""
    if [[ "$choice" =~ ^[0-9]+$ ]]; then
        idx=$((choice-1))
        if (( idx >= 0 && idx < ${#dbs[@]} )); then selected="${dbs[$idx]}"; fi
    else
        for db in "${dbs[@]}"; do if [ "$db" = "$choice" ]; then selected="$db"; break; fi; done
    fi

    if [ -z "$selected" ]; then
        echo "Invalid selection."
        read -rp "Press Enter to continue..." _
        return
    fi

    export CURRENT_DB="$selected"
    echo "Connected to database: $CURRENT_DB"
    if [ -f "$LIB_DIR/tables.sh" ]; then
        # shellcheck source=/dev/null
        . "$LIB_DIR/tables.sh"
        table_menu
    else
        echo "Error: lib/tables.sh not found."
        read -rp "Press Enter to continue..." _
    fi
}

drop_database() {
    clear
    draw_box_title "Drop Database"
    shopt -s nullglob
    local -a dbs=()
    for d in "$DB_DIR"/*/; do dbs+=("$(basename "${d%/}")"); done
    shopt -u nullglob

    if [ ${#dbs[@]} -eq 0 ]; then
        echo "No databases available."
        read -rp "Press Enter to continue..." _
        return
    fi

    for i in "${!dbs[@]}"; do printf "%3d) %s\n" $((i+1)) "${dbs[$i]}"; done
    read -rp "Choose database to delete (number or name): " choice

    local selected=""
    if [[ "$choice" =~ ^[0-9]+$ ]]; then
        idx=$((choice-1))
        if (( idx >= 0 && idx < ${#dbs[@]} )); then selected="${dbs[$idx]}"; fi
    else
        for db in "${dbs[@]}"; do if [ "$db" = "$choice" ]; then selected="$db"; break; fi; done
    fi

    if [ -z "$selected" ]; then
        echo "Invalid selection."
        read -rp "Press Enter to continue..." _
        return
    fi

    read -rp "Are you sure you want to delete database '$selected'? (y/n): " ans
    if [[ "$ans" =~ ^[Yy]$ ]]; then
        rm -rf "$DB_DIR/$selected"
        echo "Database '$selected' deleted."
    else
        echo "Deletion canceled."
    fi
    read -rp "Press Enter to continue..." _
}

