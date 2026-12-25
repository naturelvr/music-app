#!/bin/sh
# Asks for what signing in needs and keeps it on this laptop, outside the repository. See LINUX.md, 26.
set -e
here=$(cd "$(dirname "$0")" && pwd)
main=$(dirname "$(git -C "$here" rev-parse --path-format=absolute --git-common-dir)")
out=${VELA_BUILD:-$main/build/linux}
ask() {
    while :; do
        printf '%s\n> ' "$1" >&2
        read -r answer || exit 1
        answer=$(printf '%s' "$answer" | tr -d ' \t\r')
        case $answer in $2) printf '%s' "$answer"; return ;; esac
        printf 'That does not look right: it %s.\n' "$3" >&2
    done
}
key=$(ask "Supabase's publishable key" 'sb_publishable_?*' 'starts with sb_publishable_')
google=$(ask "The Desktop client's Client ID" '?*.apps.googleusercontent.com' 'ends in .apps.googleusercontent.com')
secret=$(ask "The Desktop client's Client secret" 'GOCSPX-?*' 'starts with GOCSPX-')
umask 077
mkdir -p "$out"
rm -f "$out/server.conf"
printf 'VELA_SERVER_URL=%s\nVELA_SERVER_KEY=%s\nVELA_GOOGLE_ID=%s\nVELA_GOOGLE_SECRET=%s\n' \
    https://mlksupuenqsykblcrswh.supabase.co "$key" "$google" "$secret" > "$out/server.conf"
echo "Saved."
