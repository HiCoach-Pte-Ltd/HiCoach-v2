#!/usr/bin/env bash
# Set-up script for a Claude Code cloud session on HiCoach v2.
#
# Joshua pastes this file into the cloud environment's "Setup script" box once
# (claude.ai, Code, the environment's settings). It runs as root each time a
# session's container is built fresh, from the folder that holds the
# repository checkouts, before Claude starts. It installs what
# docs/handover/2026-12-05-slice-1-handover.md ("Workspace setup that worked")
# lists, so a session doesn't spend about 10 minutes building Ruby:
#   - Ruby 3.4.13 (backend/.ruby-version), built from source, because the
#     usual Ruby download hosts don't have it here
#   - Flutter 3.50.1, checked against its sha256
#   - the postgres user's password for the local PostgreSQL 16
#   - the backend's gems and the app's packages
# The environment's network must reach github.com and storage.googleapis.com.
# Each step is skipped when its result is already there.
set -euo pipefail

# When a step fails, say which certificate and proxy settings exist at that
# moment (names and paths only), so the next session can see why a download
# was refused.
diag() {
  echo "setup script failed near line $1; certificate and proxy settings at that moment:"
  for v in SSL_CERT_FILE CURL_CA_BUNDLE GIT_SSL_CAINFO NODE_EXTRA_CA_CERTS REQUESTS_CA_BUNDLE; do
    p="${!v:-}"; echo "  $v=${p:-unset} $([ -n "$p" ] && [ -f "$p" ] && echo exists || true)"
  done
  for v in HTTPS_PROXY https_proxy HTTP_PROXY; do
    if [ -n "${!v:-}" ]; then echo "  $v is set"; else echo "  $v unset"; fi
  done
  ls -la /root/.ccr /usr/local/share/ca-certificates 2>&1 | tail -n 12 || true
  curl -sS -o /dev/null -m 20 -w '  curl to rubygems.org: %{http_code}\n' https://rubygems.org/api/v1/versions/rake/latest.json 2>&1 | tail -n 2 || true
}
trap 'diag $LINENO' ERR

RUBY_PREFIX="${RUBY_PREFIX:-/opt/rbenv/versions/3.4.13}"
FLUTTER_DIR="${FLUTTER_DIR:-/opt/flutter}"
FLUTTER_SHA=4ad17fc8462fbcef2ba19ff4a78c0a16b7147fde1add8578e267ea62cdb92678
REPO="$(pwd)/HiCoach-v2"
[ -d "$REPO" ] || REPO="$(pwd)"

if [ ! -x "$RUBY_PREFIX/bin/ruby" ]; then
  base="$(ls -d /opt/rbenv/versions/3.3.*/bin/ruby 2>/dev/null | tail -1 || true)"
  [ -n "$base" ] || base="$(command -v ruby)"
  src="$(mktemp -d)"
  git clone -q --depth 1 --branch v3_4_13 https://github.com/ruby/ruby.git "$src"
  # The Ruby build downloads its bundled gems with a tool that trusts only the
  # certificates shipped in the Ruby source (tool/downloader.rb), whatever
  # SSL_CERT_FILE says, so it refuses this network's gateway (21 Dec 2026).
  # Fetch them with curl, which trusts the system certificates; the build
  # downloads only the gems that are missing from gems/. A line with a fourth
  # word is a gem the build makes from its git source; leave those to it.
  grep -v '^#' "$src/gems/bundled_gems" | while read -r name ver _ rev; do
    [ -n "$name" ] && [ -z "$rev" ] || continue
    curl -fsSL -o "$src/gems/$name-$ver.gem" "https://rubygems.org/downloads/$name-$ver.gem"
  done
  (cd "$src" && ./autogen.sh >/dev/null \
    && ./configure -q --prefix="$RUBY_PREFIX" --disable-install-doc --with-baseruby="$base" \
    && make -s -j"$(nproc)" >/dev/null && make -s install >/dev/null)
  rm -rf "$src"
fi

if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
  tar_file="$(mktemp)"
  curl -fsSL -o "$tar_file" \
    https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.1-stable.tar.xz
  echo "$FLUTTER_SHA  $tar_file" | sha256sum -c --quiet
  mkdir -p "$(dirname "$FLUTTER_DIR")"
  tar -xJf "$tar_file" -C "$(dirname "$FLUTTER_DIR")"
  [ "$(dirname "$FLUTTER_DIR")/flutter" = "$FLUTTER_DIR" ] || mv "$(dirname "$FLUTTER_DIR")/flutter" "$FLUTTER_DIR"
  rm -f "$tar_file"
  git config --global --add safe.directory "$FLUTTER_DIR"
  "$FLUTTER_DIR/bin/flutter" --disable-analytics >/dev/null
fi

if command -v service >/dev/null && [ -d /usr/lib/postgresql ]; then
  service postgresql start >/dev/null
  su postgres -c "psql -q -c \"ALTER USER postgres PASSWORD 'postgres'\""
  service postgresql stop >/dev/null
fi

if [ -f "$REPO/backend/Gemfile" ]; then
  (cd "$REPO/backend" && PATH="$RUBY_PREFIX/bin:$PATH" bundle install --quiet)
fi
if [ -f "$REPO/mobile/pubspec.yaml" ]; then
  (cd "$REPO/mobile" && "$FLUTTER_DIR/bin/flutter" pub get >/dev/null)
fi
