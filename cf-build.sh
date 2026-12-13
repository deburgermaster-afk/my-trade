#!/usr/bin/env bash
# Cloudflare Workers build: installs Flutter, builds web into build/web.
# If the current Dart code fails to compile, the analyzer + build log are
# published at /build-log.txt and the last known-good app code is built
# instead, so the live site (and /research) keeps working.
set -uo pipefail
GOOD=1d4613f
if [ ! -x flutter/bin/flutter ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 flutter
fi
export PATH="$PWD/flutter/bin:$PATH"
flutter --version
flutter config --enable-web --no-analytics
LOG=/tmp/build-log.txt
echo "commit: $(git rev-parse --short HEAD 2>/dev/null) built $(date -u)" > $LOG
flutter pub get >> $LOG 2>&1
echo "=== flutter analyze ===" >> $LOG
flutter analyze --no-fatal-infos --no-fatal-warnings lib >> $LOG 2>&1
echo "=== flutter build ===" >> $LOG
if flutter build web --release >> $LOG 2>&1; then
  echo "RESULT: OK" >> $LOG
else
  echo "RESULT: FAILED - building fallback $GOOD" >> $LOG
  cp -r web /tmp/web-new
  git fetch --depth=20 origin "$GOOD" >> $LOG 2>&1 || git fetch --unshallow >> $LOG 2>&1 || true
  git checkout "$GOOD" -- lib pubspec.yaml >> $LOG 2>&1
  rm -rf web && cp -r /tmp/web-new web
  flutter pub get >> /dev/null 2>&1
  flutter build web --release >> $LOG 2>&1 || { cat $LOG; exit 1; }
fi
cp $LOG build/web/build-log.txt
tail -40 $LOG
