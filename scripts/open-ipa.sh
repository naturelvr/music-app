#!/bin/sh
# open-ipa.sh <file.ipa.locked> <file.ipa>: opens an app file from GitHub (0.54.0). It is locked there because the
# project is public. Only the laptop has the key; if it is lost: a new pair, and build again.
exec openssl smime -decrypt -binary -inform DER -in "$1" -inkey "$HOME/.config/vela/ipa.key" -out "$2"
