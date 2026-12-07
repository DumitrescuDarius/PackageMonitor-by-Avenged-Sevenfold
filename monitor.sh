#!/bin/bash

DATA_DIR="./data"

mkdir -p "$DATA_DIR/packages"
mkdir -p "$DATA_DIR/dates"

# Ensure checkpoint is a directory
if [[ -f "$DATA_DIR/checkpoint" ]]; then
    rm "$DATA_DIR/checkpoint"
fi

mkdir -p "$DATA_DIR/checkpoint"

touch "$DATA_DIR/installed.db"
touch "$DATA_DIR/removed.db"

if [[ ! -s "$DATA_DIR/installed.db" ]]; then
    printf '%s\t%s\t%s\n' "name" "version" "date" \
        > "$DATA_DIR/installed.db"
fi

if [[ ! -s "$DATA_DIR/removed.db" ]]; then
    printf '%s\t%s\n' "name" "date" \
        > "$DATA_DIR/removed.db"
fi

echo "Initializing package database..."

declare -A packages
declare -A dates

# Load existing installed packages
while IFS=$'\t' read -r name version date; do
    [[ "$name" == "name" || -z "$name" ]] && continue

    packages["$name"]="$version"
    dates["$name"]="$date"
done < "$DATA_DIR/installed.db"

# Find log files
LOG_FILES=(/var/log/dpkg.log*)

# Process oldest logs first
for ((i=${#LOG_FILES[@]}-1; i>=0; i--)); do

    LOG_FILE="${LOG_FILES[i]}"

    [[ -f "$LOG_FILE" ]] || continue

    LOG_NAME=$(basename "$LOG_FILE")
    CHECKPOINT_FILE="$DATA_DIR/checkpoint/$LOG_NAME"

    INODE=$(stat -c '%d:%i' "$LOG_FILE")

    # Read checkpoint
    LINES=0
    OLD_INODE=""

    if [[ -f "$CHECKPOINT_FILE" ]]; then
        read -r OLD_INODE LINES < "$CHECKPOINT_FILE"
    fi

    # Detect file replacement
    if [[ "$OLD_INODE" != "$INODE" ]]; then
        LINES=0
    fi

    [[ "$LINES" =~ ^[0-9]+$ ]] || LINES=0

    echo "Processing $LOG_FILE (line $LINES)"

    CURRENT_LINE=0

    # Select log reader
    if [[ "$LOG_FILE" == *.gz ]]; then
        LOG_READER=(zcat)
    else
        LOG_READER=(cat)
    fi

    while read -r date time action field4 field5 field6; do

        ((CURRENT_LINE++))

        # Skip processed lines
        if (( CURRENT_LINE <= LINES )); then
            continue
        fi

        PACKAGE=""
        VERSION=""

        if [[ "$action" == "install" ]]; then

            PACKAGE="$field4"
            VERSION="$field6"

            packages["$PACKAGE"]="$VERSION"
            dates["$PACKAGE"]="$date"

        elif [[ "$action" == "upgrade" ]]; then

            PACKAGE="$field4"
            VERSION="$field6"

            packages["$PACKAGE"]="$VERSION"

        elif [[ "$action" == "status" && "$field4" == "installed" ]]; then

            PACKAGE="$field5"
            VERSION="$field6"

            packages["$PACKAGE"]="$VERSION"
            dates["$PACKAGE"]="${dates[$PACKAGE]:-$date}"

        elif [[ "$action" == "remove" || "$action" == "purge" ]]; then

            PACKAGE="$field4"
            VERSION="$field5"

            unset 'packages[$PACKAGE]'
            unset 'dates[$PACKAGE]'

            printf '%s\t%s\n' "$PACKAGE" "$date" \
                >> "$DATA_DIR/removed.db"

        fi

        if [[ -n "$PACKAGE" ]]; then

            # Package history
            printf '%s\t%s\t%s\t%s\n' \
                "$date" "$time" "$action" "$VERSION" \
                >> "$DATA_DIR/packages/$PACKAGE.log"

            # Date history
            printf '%s\t%s\t%s\n' \
                "$time" "$action" "$VERSION" \
                >> "$DATA_DIR/dates/$date.log"

        fi

        # Update checkpoint every 100 lines
        if (( CURRENT_LINE % 100 == 0 )); then
            printf '%s %s\n' "$INODE" "$CURRENT_LINE" \
                > "$CHECKPOINT_FILE"
        fi

    done < <("${LOG_READER[@]}" "$LOG_FILE")

    # Save final checkpoint
    printf '%s %s\n' "$INODE" "$CURRENT_LINE" \
        > "$CHECKPOINT_FILE"

done

# Rebuild installed database
TEMP_FILE="$DATA_DIR/installed.tmp"

printf '%s\t%s\t%s\n' "name" "version" "date" > "$TEMP_FILE"

for package in "${!packages[@]}"; do

    printf '%s\t%s\t%s\n' \
        "$package" "${packages[$package]}" "${dates[$package]}" \
        >> "$TEMP_FILE"

done

mv "$TEMP_FILE" "$DATA_DIR/installed.db"

echo "Initialization complete!"