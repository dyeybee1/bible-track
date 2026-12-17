#!/usr/bin/env sh
set -eu

: "${SUPABASE_URL:?Vercel must provide SUPABASE_URL}"
: "${SUPABASE_PUBLISHABLE_KEY:?Vercel must provide SUPABASE_PUBLISHABLE_KEY}"

flutter/bin/flutter build web --release \
  --dart-define="SUPABASE_URL=${SUPABASE_URL}" \
  --dart-define="SUPABASE_PUBLISHABLE_KEY=${SUPABASE_PUBLISHABLE_KEY}"
node tools/build_pwa.cjs
