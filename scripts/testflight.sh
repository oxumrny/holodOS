#!/usr/bin/env bash
# Выпуск в TestFlight: архив, подпись и загрузка в App Store Connect без Xcode.
#
#   scripts/testflight.sh HolodOS              # holodOS
#   scripts/testflight.sh SuddenlyHungry       # Suddenly Hungry
#   scripts/testflight.sh both                 # обе
#   scripts/testflight.sh both --archive-only  # собрать и подписать, но не загружать
#
# Вход в App Store Connect — аккаунт из Xcode → Settings → Accounts.
# Если он не подходит, можно положить ключ App Store Connect API в ~/.appstoreconnect/
# и рядом файл release.env с двумя строками (сам ключ скрипт не читает и не выводит):
#   ASC_KEY_ID=ABC123DEFG
#   ASC_ISSUER_ID=00000000-0000-0000-0000-000000000000
# Ключ — ~/.appstoreconnect/AuthKey_<ASC_KEY_ID>.p8.
set -euo pipefail

usage() {
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

say() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nОстановлено: %s\n' "$*" >&2; exit 1; }

[[ $# -ge 1 ]] || usage

TARGET="$1"; shift
ARCHIVE_ONLY=false
for arg in "$@"; do
  case "$arg" in
    --archive-only) ARCHIVE_ONLY=true ;;
    *) usage ;;
  esac
done

case "$TARGET" in
  HolodOS) SCHEMES=(HolodOS) ;;
  SuddenlyHungry) SCHEMES=(SuddenlyHungry) ;;
  both) SCHEMES=(HolodOS SuddenlyHungry) ;;
  *) usage ;;
esac

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROJECT="$ROOT/ios/HolodOS/HolodOS.xcodeproj"
TEAM_ID="DFAK7479VW"
OUT="$ROOT/build/release"

# --- Проверки: в TestFlight уходит только то, что лежит в main на GitHub ---
# --archive-only ничего не загружает, поэтому его можно запускать из любой ветки.
cd "$ROOT"
if ! $ARCHIVE_ONLY; then
  BRANCH="$(git branch --show-current)"
  [[ "$BRANCH" == "main" ]] || fail "сейчас ветка $BRANCH, выпускаем только из main."
  [[ -z "$(git status --porcelain)" ]] || fail "есть незакоммиченные изменения (git status)."
  git fetch --quiet origin main
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] \
    || fail "локальный main не совпадает с GitHub — сделай git pull (или push)."
fi
[[ -f "$ROOT/ios/HolodOS/Configs/Secrets.xcconfig" ]] \
  || fail "нет ios/HolodOS/Configs/Secrets.xcconfig — без него приложение не подключится к базе."

# --- Вход в App Store Connect ---
AUTH_ARGS=()
if [[ -f "$HOME/.appstoreconnect/release.env" ]]; then
  # shellcheck disable=SC1091
  source "$HOME/.appstoreconnect/release.env"
fi
if [[ -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]]; then
  KEY_PATH="$HOME/.appstoreconnect/AuthKey_${ASC_KEY_ID}.p8"
  [[ -f "$KEY_PATH" ]] || fail "указан ASC_KEY_ID, но нет файла ~/.appstoreconnect/AuthKey_${ASC_KEY_ID}.p8."
  AUTH_ARGS=(-authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
  echo "Вход: ключ App Store Connect API ($ASC_KEY_ID)."
else
  echo "Вход: аккаунт из Xcode → Settings → Accounts."
fi

# Номер сборки: дата и время, всегда больше прошлого. Версия (1.0) не меняется.
BUILD="$(date +%Y%m%d.%H%M)"
COMMIT="$(git rev-parse --short HEAD)"
BRANCH="$(git branch --show-current)"
mkdir -p "$OUT"

# --- Настройки выгрузки ---
DESTINATION="upload"
$ARCHIVE_ONLY && DESTINATION="export"
EXPORT_OPTIONS="$OUT/ExportOptions-$BUILD.plist"
cat > "$EXPORT_OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINATION</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
  <key>testFlightInternalTestingOnly</key><false/>
</dict>
</plist>
PLIST

say "Сборка $BUILD из $BRANCH ($COMMIT): ${SCHEMES[*]}"
$ARCHIVE_ONLY && echo "Режим --archive-only: в App Store Connect ничего не загружается."

DONE=()
for SCHEME in "${SCHEMES[@]}"; do
  ARCHIVE="$OUT/$SCHEME-$BUILD.xcarchive"
  LOG="$OUT/$SCHEME-$BUILD.log"

  say "$SCHEME: архив (лог — $LOG)"
  if ! xcodebuild archive \
      -project "$PROJECT" \
      -scheme "$SCHEME" \
      -configuration Release \
      -destination 'generic/platform=iOS' \
      -archivePath "$ARCHIVE" \
      -allowProvisioningUpdates \
      ${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"} \
      CURRENT_PROJECT_VERSION="$BUILD" \
      > "$LOG" 2>&1; then
    grep -E "error:|BUILD FAILED|ARCHIVE FAILED" "$LOG" | tail -20 >&2 || true
    fail "$SCHEME: архив не собрался. Подробности в $LOG"
  fi

  if $ARCHIVE_ONLY; then
    say "$SCHEME: подпись для App Store, без загрузки"
  else
    say "$SCHEME: подпись и загрузка в App Store Connect"
  fi
  if ! xcodebuild -exportArchive \
      -archivePath "$ARCHIVE" \
      -exportOptionsPlist "$EXPORT_OPTIONS" \
      -exportPath "$OUT/$SCHEME-$BUILD" \
      -allowProvisioningUpdates \
      ${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"} \
      >> "$LOG" 2>&1; then
    grep -iE "error|failed" "$LOG" | tail -20 >&2 || true
    fail "$SCHEME: выгрузка не прошла. Подробности в $LOG"
  fi

  if ! $ARCHIVE_ONLY; then
    # Метка выпуска: по ней видно, что менялось с прошлого раза.
    TAG="release/$(echo "$SCHEME" | tr '[:upper:]' '[:lower:]')-$BUILD"
    git tag -a "$TAG" -m "$SCHEME $BUILD в TestFlight" HEAD
    git push --quiet origin "$TAG" || echo "Метку $TAG не удалось отправить на GitHub — она есть локально."
  fi
  DONE+=("$SCHEME")
done

say "Готово"
for SCHEME in "${DONE[@]}"; do
  if $ARCHIVE_ONLY; then
    echo "  $SCHEME $BUILD — собран и подписан, не загружен ($OUT/$SCHEME-$BUILD)."
  else
    echo "  $SCHEME $BUILD — загружен. В TestFlight появится через 10–30 минут."
  fi
done
