#!/usr/bin/env bash
# Cloudflare Pages build: installs Flutter, builds web into build/web.
set -euo pipefail
if [ ! -x flutter/bin/flutter ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 flutter
fi
export PATH="$PWD/flutter/bin:$PATH"
flutter --version
flutter config --enable-web --no-analytics
flutter pub get
flutter build web --release
