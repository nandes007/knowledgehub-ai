#!/bin/sh
# KnowledgeHub AI installer / upgrader.
#   curl -fsSL https://raw.githubusercontent.com/nandes007/knowledgehub-ai/main/install.sh | sh
# First run: downloads the stack into ./knowledgehub and generates secrets.
# Later runs: refresh docker-compose.yml, pull new images, restart. knowledgehub.env is kept.
set -eu

REF="${KH_REF:-main}"
DIR="${KH_DIR:-knowledgehub}"
BASE="https://raw.githubusercontent.com/nandes007/knowledgehub-ai/$REF/deploy/selfhost"

die() { echo "error: $*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || die "Docker is not installed: https://docs.docker.com/engine/install/"
docker compose version >/dev/null 2>&1 || die "the Docker Compose plugin is missing: https://docs.docker.com/compose/install/"
command -v curl >/dev/null 2>&1 || die "curl is required"

mkdir -p "$DIR"
cd "$DIR"

echo "Downloading docker-compose.yml ($REF)..."
curl -fsSL "$BASE/docker-compose.yml" -o docker-compose.yml

if [ ! -f knowledgehub.env ]; then
  echo "Creating knowledgehub.env..."
  curl -fsSL "$BASE/knowledgehub.env" -o knowledgehub.env.tmp
  # Each __GENERATE__ gets its own secret.
  while grep -q '__GENERATE__' knowledgehub.env.tmp; do
    secret=$(LC_ALL=C tr -dc 'a-f0-9' </dev/urandom | head -c 64)
    sed "1,/__GENERATE__/s/__GENERATE__/$secret/" knowledgehub.env.tmp >knowledgehub.env.tmp2
    mv knowledgehub.env.tmp2 knowledgehub.env.tmp
  done
  mv knowledgehub.env.tmp knowledgehub.env
  chmod 600 knowledgehub.env
fi

if ! grep -Eq '^OPENAI_API_KEY=.+' knowledgehub.env; then
  cat <<EOF

KnowledgeHub AI is downloaded to $(pwd).

Next steps:
  1. Set OPENAI_API_KEY (and optionally SITE_ADDRESS) in $(pwd)/knowledgehub.env
  2. Re-run this installer, or start it yourself:
       cd $(pwd) && docker compose --env-file knowledgehub.env up -d
EOF
  exit 0
fi

docker compose --env-file knowledgehub.env pull
docker compose --env-file knowledgehub.env up -d

site=$(sed -n 's/^SITE_ADDRESS=//p' knowledgehub.env)
port=$(sed -n 's/^HTTP_PORT=//p' knowledgehub.env)
if [ -n "$site" ]; then
  url="https://$site"
elif [ -z "$port" ] || [ "$port" = 80 ]; then
  url="http://localhost"
else
  url="http://localhost:$port"
fi

cat <<EOF

KnowledgeHub AI is running. Open $url

Create the first instance admin:
  cd $(pwd) && docker compose --env-file knowledgehub.env exec backend \\
    python -m app.cli create-instance-admin --email you@example.com --password 'change-me'

Upgrade later by re-running the installer.
EOF
