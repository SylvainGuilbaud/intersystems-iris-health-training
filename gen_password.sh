#!/usr/bin/env bash
# Generates a random password (letters, digits, symbols that are safe in shells, URLs and .env files).
# Usage: ./gen_password.sh [length=24] [--copy]
#   --copy   puts it in the macOS clipboard (pbcopy) instead of printing it
# The password contains at least one lowercase, uppercase, digit and symbol letter.
set -euo pipefail
LEN=24; COPY=0
for a in "$@"; do
    case "$a" in
        --copy) COPY=1 ;;
        ''|*[!0-9]*) echo "Usage: $0 [length>=12] [--copy]" >&2; exit 1 ;;
        *) LEN="$a" ;;
    esac
done
[ "$LEN" -ge 12 ] || { echo "ERROR: length must be >= 12" >&2; exit 1; }

gen() { LC_ALL=C tr -dc 'A-Za-z0-9_.@%+=-' </dev/urandom | head -c "$LEN" || true; }  # SIGPIPE from tr is expected
PW="$(gen)"
until [[ "$PW" =~ [a-z] && "$PW" =~ [A-Z] && "$PW" =~ [0-9] && "$PW" =~ [_.@%+=-] ]]; do PW="$(gen)"; done

if [ "$COPY" = 1 ]; then printf %s "$PW" | pbcopy; echo "Password ($LEN characters) copied to the clipboard."
else printf '%s\n' "$PW"; fi
