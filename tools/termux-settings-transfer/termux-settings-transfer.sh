#!/data/data/com.termux/files/usr/bin/bash
#
# Termux RU settings transfer - safe first prototype
# Backs up only selected Termux UI configuration files.
# Does NOT copy shell history, SSH keys, tokens, passwords, Debian, or packages.

set -euo pipefail

APP_NAME="Termux RU Settings Transfer"
BACKUP_DIR="$HOME/storage/shared/Termux-Backups"
WORK_DIR=""
VERSION="0.1.0"

say() { printf '\n[%s] %s\n' "$APP_NAME" "$*"; }
die() { printf '\nОШИБКА: %s\n' "$*" >&2; exit 1; }

cleanup() {
    if [ -n "${WORK_DIR:-}" ] && [ -d "$WORK_DIR" ]; then
        rm -rf "$WORK_DIR"
    fi
}
trap cleanup EXIT INT TERM

check_storage() {
    if [ ! -d "$HOME/storage/shared" ]; then
        say "Нет доступа к общей памяти Android."
        say "Выполните: termux-setup-storage"
        say "Разрешите доступ Termux к файлам и запустите скрипт снова."
        exit 1
    fi
}

check_tools() {
    command -v tar >/dev/null 2>&1 || die "Не найдена команда tar."
    command -v sha256sum >/dev/null 2>&1 || die "Не найдена sha256sum. Установите пакет coreutils: pkg install coreutils"
}

backup() {
    check_storage
    mkdir -p "$BACKUP_DIR"
    WORK_DIR="$(mktemp -d "$TMPDIR/termux-ru-backup.XXXXXX")"
    mkdir -p "$WORK_DIR/payload/.termux"

    local copied=0
    local f
    for f in termux.properties colors.properties font.ttf; do
        if [ -f "$HOME/.termux/$f" ]; then
            cp -p "$HOME/.termux/$f" "$WORK_DIR/payload/.termux/$f"
            copied=$((copied + 1))
        fi
    done

    [ "$copied" -gt 0 ] || die "Не найдены поддерживаемые файлы в ~/.termux. Создавать пустую копию не буду."

    cat > "$WORK_DIR/payload/manifest.txt" <<EOF
format=termux-ru-settings-backup
schema_version=1
tool_version=$VERSION
created_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
device=$(getprop ro.product.manufacturer 2>/dev/null || printf unknown) $(getprop ro.product.model 2>/dev/null || printf unknown)
included=.termux/termux.properties,.termux/colors.properties,.termux/font.ttf (only files present)
excluded=Debian,packages,home data,SSH keys,tokens,passwords,shell history,Android IME settings
EOF

    local stamp archive
    stamp="$(date '+%Y%m%d-%H%M%S')"
    archive="$BACKUP_DIR/termux-settings-$stamp.tar.gz"
    tar -czf "$archive" -C "$WORK_DIR/payload" .
    (cd "$BACKUP_DIR" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256")

    say "Резервная копия создана:"
    printf '%s\n' "$archive"
    say "В архив включено файлов: $copied"
    say "Проверка целостности:"
    (cd "$BACKUP_DIR" && sha256sum -c "$(basename "$archive").sha256")
}

restore() {
    check_storage
    local archive="${1:-}"
    if [ -z "$archive" ]; then
        printf '\nНайденные резервные копии:\n'
        if [ -d "$BACKUP_DIR" ]; then
            for item in "$BACKUP_DIR"/termux-settings-*.tar.gz; do
                [ -f "$item" ] && basename "$item"
            done | sort
        fi
        printf '\nВведите полный путь к архиву: '
        IFS= read -r archive
    fi
    [ -f "$archive" ] || die "Архив не найден: $archive"

    local checksum_file="${archive}.sha256"
    [ -f "$checksum_file" ] || die "Нет файла контрольной суммы $checksum_file. Восстановление отменено."
    (cd "$(dirname "$archive")" && sha256sum -c "$(basename "$checksum_file")") || die "Контрольная сумма не совпала."

    WORK_DIR="$(mktemp -d "$TMPDIR/termux-ru-restore.XXXXXX")"
    mkdir -p "$WORK_DIR/unpacked/.termux" "$WORK_DIR/current"
    tar -tzf "$archive" > "$WORK_DIR/archive-list.txt"

    # Reject unexpected paths and files. Extraction is limited to this allow-list.
    local entry
    while IFS= read -r entry; do
        case "$entry" in
            ./|./.termux/|./manifest.txt|.manifest.txt|./.termux/termux.properties|./.termux/colors.properties|./.termux/font.ttf|./.termux)
                ;;
            *)
                die "Архив содержит неизвестный путь '$entry'. Восстановление отменено."
                ;;
        esac
    done < "$WORK_DIR/archive-list.txt"

    # Extract only allow-listed regular-file members to stdout; never unpack archive paths.
    local member
    for member in ./manifest.txt ./.termux/termux.properties ./.termux/colors.properties ./.termux/font.ttf; do
        if grep -Fxq "$member" "$WORK_DIR/archive-list.txt"; then
            [ "$(grep -Fxc "$member" "$WORK_DIR/archive-list.txt")" -eq 1 ] || die "В архиве повторяется путь '$member'."
            case "$member" in
                ./manifest.txt) tar -xOzf "$archive" "$member" > "$WORK_DIR/unpacked/manifest.txt" ;;
                ./.termux/*) 
                    local filename="${member##*/}"
                    tar -xOzf "$archive" "$member" > "$WORK_DIR/unpacked/.termux/$filename"
                    ;;
            esac
        fi
    done
    [ -f "$WORK_DIR/unpacked/manifest.txt" ] || die "В архиве отсутствует manifest.txt."
    grep -q '^format=termux-ru-settings-backup$' "$WORK_DIR/unpacked/manifest.txt" || die "Неверный формат архива."
    grep -q '^schema_version=1$' "$WORK_DIR/unpacked/manifest.txt" || die "Версия архива не поддерживается."

    local found=0 f
    mkdir -p "$HOME/.termux"
    for f in termux.properties colors.properties font.ttf; do
        if [ -f "$WORK_DIR/unpacked/.termux/$f" ]; then
            found=$((found + 1))
            if [ -f "$HOME/.termux/$f" ]; then
                cp -p "$HOME/.termux/$f" "$WORK_DIR/current/$f"
            fi
        fi
    done
    [ "$found" -gt 0 ] || die "В архиве нет поддерживаемых файлов."

    # Preserve a rollback copy before changing anything.
    if [ "$(find "$WORK_DIR/current" -maxdepth 1 -type f | wc -l)" -gt 0 ]; then
        local rollback="$BACKUP_DIR/before-restore-$(date '+%Y%m%d-%H%M%S').tar.gz"
        mkdir -p "$WORK_DIR/current/.termux"
        for f in termux.properties colors.properties font.ttf; do
            if [ -f "$WORK_DIR/current/$f" ]; then
                cp -p "$WORK_DIR/current/$f" "$WORK_DIR/current/.termux/$f"
                rm "$WORK_DIR/current/$f"
            fi
        done
        tar -czf "$rollback" -C "$WORK_DIR/current" .
        (cd "$BACKUP_DIR" && sha256sum "$(basename "$rollback")" > "$(basename "$rollback").sha256")
        say "Текущие файлы сохранены отдельно: $rollback"
    fi

    for f in termux.properties colors.properties font.ttf; do
        if [ -f "$WORK_DIR/unpacked/.termux/$f" ]; then
            install -m 600 "$WORK_DIR/unpacked/.termux/$f" "$HOME/.termux/$f"
        fi
    done

    say "Настройки восстановлены. Перезагрузите настройки командой:"
    printf 'termux-reload-settings\n'
    say "Если команда отсутствует, закройте и заново откройте Termux."
}

menu() {
    printf '\n%s v%s\n' "$APP_NAME" "$VERSION"
    printf '1. Создать резервную копию настроек\n'
    printf '2. Восстановить настройки из архива\n'
    printf '3. Выход\n'
    printf 'Выберите действие: '
    local choice
    IFS= read -r choice
    case "$choice" in
        1) backup ;;
        2) restore ;;
        3) exit 0 ;;
        *) die "Неизвестный пункт меню." ;;
    esac
}

check_tools
menu
