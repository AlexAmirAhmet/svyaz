#!/usr/bin/env bash
# Достаёт ключ подписи из секрета SVYAZ_KEY вида BEGIN.пароль.base64.END и проверяет его.
set -euo pipefail
IFS=. read -r a password data z <<< "$(tr -d '[:space:]' <<< "${SVYAZ_KEY:-}")"
if [ "$a" != BEGIN ] || [ "$z" != END ]; then echo "::error::Секрет SVYAZ_KEY пустой или вставлен не целиком"; exit 1; fi
echo "::add-mask::$password"
base64 -d <<< "$data" > "$RUNNER_TEMP/svyaz.jks"
SVYAZ_KEY_PASSWORD="$password" keytool -list -keystore "$RUNNER_TEMP/svyaz.jks" -alias svyaz -storepass:env SVYAZ_KEY_PASSWORD | tail -1
{ echo "SVYAZ_KEY_FILE=$RUNNER_TEMP/svyaz.jks"; echo "SVYAZ_KEY_PASSWORD=$password"; } >> "$GITHUB_ENV"
