#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# Expect CURRENT_DB and DB_DIR to be set (sourced from main)
if [ -z "${CURRENT_DB:-}" ]; then
    echo "CURRENT_DB not set. الرجاء الاتصال بقاعدة أولاً."
    return 1
fi
TABLE_DIR="${DB_DIR%/}/$CURRENT_DB"
mkdir -p "$TABLE_DIR"

# Helper: print table header+rows nicely
pretty_print_table() {
    local meta_file="$1"
    local data_file="$2"
    if [ ! -f "$meta_file" ]; then
        echo "Meta file missing."
        return
    fi
    local cols
    cols=$(sed -n '2p' "$meta_file")
    if [ ! -f "$data_file" ] || [ ! -s "$data_file" ]; then
        echo "Columns: $(echo "$cols" | sed 's/,/ | /g')"
        echo "(no rows)"
        return
    fi
    # print header
    echo "$cols" | sed 's/,/ | /g'
    printf '%*s\n' "$(echo "$cols" | wc -c)" '' | tr ' ' '-'
    while IFS=',' read -r -a arr; do
        local row=""
        for v in "${arr[@]}"; do row+="$v | "; done
        row="${row::-3}"
        echo "$row"
    done < "$data_file"
}

create_table() {
    clear
    echo "Create Table in database: $CURRENT_DB"
    read -rp "Enter Table Name: " tname
    tname="$(echo "$tname" | tr -d '[:space:]')"
    if [ -z "$tname" ]; then echo "Table name cannot be empty!"; read -rp "Press Enter..." _; return; fi
    if [ -f "$TABLE_DIR/$tname.data" ]; then echo "Table already exists!"; read -rp "Press Enter..." _; return; fi

    # ask columns one by one (more user friendly)
    echo "Enter columns one by one. Type empty name to finish."
    declare -a colnames=()
    declare -a types=()
    while true; do
        read -rp "Column name (or empty to finish): " col
        col="$(echo "$col" | tr -d '[:space:]')"
        if [ -z "$col" ]; then break; fi
        if [[ "$col" =~ [^a-zA-Z0-9_] ]]; then echo "Only letters, numbers, underscore allowed."; continue; fi
        # ask datatype
        while true; do
            read -rp "Datatype for '$col' (int/string) [string]: " dtype
            dtype="${dtype:-string}"
            if [[ "$dtype" == "int" || "$dtype" == "string" ]]; then
                break
            else
                echo "Allowed datatypes: int or string"
            fi
        done
        colnames+=("$col")
        types+=("$dtype")
    done

    if [ ${#colnames[@]} -eq 0 ]; then echo "No columns provided."; read -rp "Press Enter..." _; return; fi

    # ask PK
    read -rp "Do you want to set a Primary Key? (y/n): " want_pk
    pk_col=""
    if [[ "$want_pk" =~ ^[Yy]$ ]]; then
        echo "Choose column number to be PK:"
        for i in "${!colnames[@]}"; do printf "%3d) %s (%s)\n" $((i+1)) "${colnames[$i]}" "${types[$i]}"; done
        while true; do
            read -rp "Enter column number for PK: " num
            if [[ "$num" =~ ^[0-9]+$ ]] && (( num>=1 && num<=${#colnames[@]} )); then
                pk_col="${colnames[$((num-1))]}"
                break
            else
                echo "Invalid choice."
            fi
        done
    fi

    # write meta: 1st line pk (blank if none), 2nd line columns, 3rd line datatypes
    local cols_line
    cols_line=$(IFS=,; echo "${colnames[*]}")
    local types_line
    types_line=$(IFS=,; echo "${types[*]}")

    {
        printf "%s\n" "$pk_col"
        printf "%s\n" "$cols_line"
        printf "%s\n" "$types_line"
    } > "$TABLE_DIR/$tname.meta"
    : > "$TABLE_DIR/$tname.data"
    echo "Table '$tname' created with columns: $cols_line"
    [ -n "$pk_col" ] && echo "Primary Key: $pk_col"
    read -rp "Press Enter to continue..." _
}

list_tables() {
    clear
    echo "Tables in database: $CURRENT_DB"
    shopt -s nullglob
    local -a tlist=()
    for f in "$TABLE_DIR"/*.data; do tlist+=("$(basename "${f%.data}")"); done
    shopt -u nullglob

    if [ ${#tlist[@]} -eq 0 ]; then
        echo "(no tables)"
    else
        for i in "${!tlist[@]}"; do printf "%3d) %s\n" $((i+1)) "${tlist[$i]}"; done
    fi
    read -rp "Press Enter to continue..." _
}

insert_into_table() {
    clear
    read -rp "Enter Table Name to insert into: " tname
    meta="$TABLE_DIR/$tname.meta"
    data="$TABLE_DIR/$tname.data"
    if [ ! -f "$meta" ]; then echo "Table does not exist!"; read -rp "Press Enter..." _; return; fi

    pk_col=$(sed -n '1p' "$meta")
    columns=$(sed -n '2p' "$meta")
    types=$(sed -n '3p' "$meta")
    IFS=',' read -ra COLS <<< "$columns"
    IFS=',' read -ra TYPES <<< "$types"

    declare -a values=()
    local pk_index=-1
    if [ -n "$pk_col" ]; then
        for i in "${!COLS[@]}"; do
            if [ "${COLS[$i]}" = "$pk_col" ]; then pk_index=$i; break; fi
        done
    fi

    for i in "${!COLS[@]}"; do
        col="${COLS[$i]}"
        dtype="${TYPES[$i]}"
        while true; do
            read -rp "Enter value for $col ($dtype): " val
            # validate no comma
            if [[ "$val" == *","* ]]; then
                echo "Value cannot contain comma ','"
                continue
            fi
            # type checks
            if [ "$dtype" = "int" ]; then
                if ! [[ "$val" =~ ^-?[0-9]+$ ]]; then
                    echo "النوع int يتطلب قيمة رقمية صحيحة. حاول ثانية."
                    continue
                fi
            fi
            # PK uniqueness check
            if (( i == pk_index )); then
                if [ -s "$data" ]; then
                    # awk check on column i+1
                    if awk -F',' -v k="$((i+1))" -v v="$val" '$k==v{exit 0} END{exit 1}' "$data"; then
                        echo "Error: Primary Key value '$val' already exists. Enter different value."
                        continue
                    fi
                fi
            fi
            break
        done
        values+=("$val")
    done

    row="$(IFS=,; echo "${values[*]}")"
    echo "$row" >> "$data"
    echo "Row inserted successfully!"
    read -rp "Press Enter to continue..." _
}

select_from_table() {
    clear
    read -rp "Enter table name to select from: " tablename
    TABLE_FILE="$TABLE_DIR/${tablename}.data"
    META_FILE="$TABLE_DIR/${tablename}.meta"

    if [ ! -f "$TABLE_FILE" ] || [ ! -f "$META_FILE" ]; then
        echo "Table not found!"
        read -rp "Press Enter to continue..." _
        return
    fi

    pretty_print_table "$META_FILE" "$TABLE_FILE"
    echo
    read -rp "Press Enter to continue..." _
}

update_table() {
    clear
    read -rp "Enter Table Name to update: " tname
    meta="$TABLE_DIR/$tname.meta"
    data="$TABLE_DIR/$tname.data"
    if [ ! -f "$meta" ]; then echo "Table does not exist!"; read -rp "Press Enter..." _; return; fi

    pk_col=$(sed -n '1p' "$meta")
    columns=$(sed -n '2p' "$meta")
    types=$(sed -n '3p' "$meta")
    IFS=',' read -ra COLS <<< "$columns"
    IFS=',' read -ra TYPES <<< "$types"

    mapfile -t rows < "$data"
    if [ ${#rows[@]} -eq 0 ]; then echo "(no rows)"; read -rp "Press Enter..." _; return; fi

    echo "Which column do you want to modify?"
    for i in "${!COLS[@]}"; do printf "%3d) %s (%s)\n" $((i+1)) "${COLS[$i]}" "${TYPES[$i]}"; done
    read -rp "Enter column number: " cnum
    if ! [[ "$cnum" =~ ^[0-9]+$ ]] || (( cnum<1 || cnum> ${#COLS[@]} )); then echo "Invalid column selection."; read -rp "Press Enter..." _; return; fi
    col_index=$((cnum-1))
    col_name="${COLS[$col_index]}"
    col_type="${TYPES[$col_index]}"

    echo "Rows:"
    for i in "${!rows[@]}"; do
        vals="${rows[$i]}"
        display="$(echo "$vals" | sed 's/,/ | /g')"
        printf "%4d) %s\n" $((i+1)) "$display"
    done

    read -rp "Choose row number to update: " rnum
    if ! [[ "$rnum" =~ ^[0-9]+$ ]] || (( rnum<1 || rnum> ${#rows[@]} )); then echo "Invalid row number."; read -rp "Press Enter..." _; return; fi
    row_index=$((rnum-1))
    IFS=',' read -ra old_vals <<< "${rows[$row_index]}"
    old_val="${old_vals[$col_index]}"
    echo "Old value: $old_val"
    read -rp "Enter new value: " new_val
    if [[ "$new_val" == *","* ]]; then echo "Value cannot contain comma ','"; read -rp "Press Enter..." _; return; fi
    if [ "$col_type" = "int" ]; then
        if ! [[ "$new_val" =~ ^-?[0-9]+$ ]]; then echo "Invalid int value."; read -rp "Press Enter..." _; return; fi
    fi
    # If updating PK, ensure uniqueness
    if [ -n "$pk_col" ] && [ "${COLS[$col_index]}" = "$pk_col" ]; then
        if awk -F',' -v k="$((col_index+1))" -v v="$new_val" '$k==v{exit 0} END{exit 1}' "$data"; then
            echo "New primary key value already exists. Cancelled."
            read -rp "Press Enter..." _
            return
        fi
    fi

    # perform update
    tmpf="$(mktemp)"
    awk -F',' -v OFS=',' -v linen="$((row_index+1))" -v col="$((col_index+1))" -v new="$new_val" '
        { if(NR==linen){ $col=new } print }
    ' "$data" > "$tmpf" && mv "$tmpf" "$data"

    echo "Value updated and saved."
    read -rp "Press Enter to return to the table menu..." _
}

delete_from_table() {
    clear
    read -rp "Enter Table Name to delete from: " tname
    data_file="$TABLE_DIR/$tname.data"
    if [ ! -f "$data_file" ]; then echo "Table does not exist!"; read -rp "Press Enter..." _; return; fi

    mapfile -t rows < "$data_file"
    if [ ${#rows[@]} -eq 0 ]; then echo "(no rows)"; read -rp "Press Enter..." _; return; fi

    echo "Rows:"
    for i in "${!rows[@]}"; do printf "%4d) %s\n" $((i+1)) "$(echo "${rows[$i]}" | sed 's/,/ | /g')"; done
    read -rp "Choose row number to delete: " rnum
    if ! [[ "$rnum" =~ ^[0-9]+$ ]] || (( rnum<1 || rnum> ${#rows[@]} )); then echo "Invalid row number."; read -rp "Press Enter..." _; return; fi
    read -rp "Confirm delete row #$rnum ? (y/n): " conf
    if [[ "$conf" =~ ^[Yy]$ ]]; then
        tmpf="$(mktemp)"
        awk -v linen="$rnum" 'NR!=linen{print}' "$data_file" > "$tmpf" && mv "$tmpf" "$data_file"
        echo "Row #$rnum deleted."
    else
        echo "Deletion canceled."
    fi
    read -rp "Press Enter to continue..." _
}

drop_table_from_db() {
    clear
    echo "Drop Table from database: $CURRENT_DB"
    shopt -s nullglob
    local -a tlist=()
    for f in "$TABLE_DIR"/*.data; do tlist+=("$(basename "${f%.data}")"); done
    shopt -u nullglob

    if [ ${#tlist[@]} -eq 0 ]; then echo "(no tables)"; read -rp "Press Enter..." _; return; fi
    for i in "${!tlist[@]}"; do printf "%3d) %s\n" $((i+1)) "${tlist[$i]}"; done
    read -rp "Choose table to drop (number or name): " choice
    local selected=""
    if [[ "$choice" =~ ^[0-9]+$ ]]; then
        idx=$((choice-1))
        if (( idx>=0 && idx < ${#tlist[@]} )); then selected="${tlist[$idx]}"; fi
    else
        for t in "${tlist[@]}"; do if [ "$t" = "$choice" ]; then selected="$t"; break; fi; done
    fi
    if [ -z "$selected" ]; then echo "Invalid selection."; read -rp "Press Enter..." _; return; fi
    read -rp "Confirm drop table '$selected'? (y/n): " ans
    if [[ "$ans" =~ ^[Yy]$ ]]; then rm -f "$TABLE_DIR/$selected.data" "$TABLE_DIR/$selected.meta"; echo "Table '$selected' dropped."; else echo "Drop canceled."; fi
    read -rp "Press Enter to continue..." _
}

table_menu() {
    while true; do
        clear
        echo "========================================"
        echo " Database: $CURRENT_DB"
        echo "----------------------------------------"
        echo "1) Create Table"
        echo "2) List Tables"
        echo "3) Insert Into Table"
        echo "4) Select From Table"
        echo "5) Update Table"
        echo "6) Delete From Table"
        echo "7) Drop Table"
        echo "0) Back to Main Menu"
        echo "----------------------------------------"
        read -rp "Choose: " choice
        case "$choice" in
            1) create_table ;;
            2) list_tables ;;
            3) insert_into_table ;;
            4) select_from_table ;;
            5) update_table ;;
            6) delete_from_table ;;
            7) drop_table_from_db ;;
            0) break ;;
            *) echo "Invalid choice"; read -rp "Press Enter..." _ ;;
        esac
    done
}

