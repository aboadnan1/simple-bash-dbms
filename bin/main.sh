#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# Base directories (compute relative to this script)
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_DIR="${DB_DIR:-$BASE_DIR/../databases}"
LIB_DIR="${LIB_DIR:-$BASE_DIR/../lib}"

mkdir -p "$DB_DIR"

# source library (will also source tables when connecting)
if [ -f "$LIB_DIR/functions.sh" ]; then
    # shellcheck source=/dev/null
    . "$LIB_DIR/functions.sh"
else
    echo "Error: lib/functions.sh not found."
    echo "Looked in: $LIB_DIR/functions.sh"
    exit 1
fi

main_menu() {
    while true; do
        clear
        echo "========================================"
        echo "            Simple Bash DBMS            "
        echo "========================================"
        echo "1) Create Database"
        echo "2) List Databases"
        echo "3) Connect To Database"
        echo "4) Drop Database"
        echo "0) Exit"
        echo "----------------------------------------"
        read -rp "Choose: " choice
        case "$choice" in
            1) create_database ;;
            2) list_databases ;;
            3) connect_database_interactive ;;
            4) drop_database ;;
            0) echo "Goodbye!"; exit 0 ;;
            *) echo "Invalid choice"; read -rp "Press Enter to continue..." _ ;;
        esac
    done
}

# trap ctrl+c to return to menu gracefully
trap 'echo; echo "Interrupted — returning to menu."; read -rp "Press Enter..." _' INT

main_menu

