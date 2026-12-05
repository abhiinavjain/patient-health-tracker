#!/usr/bin/env bash
# Run on the server from the repo root: ./deploy/aws/setup.sh
# Idempotent: installs Docker and swap if missing, generates secrets once, then builds and starts the stack.
set -euo pipefail
cd "$(dirname "$0")/../.."
ENV_FILE=deploy/aws/.env.prod

if ! command -v docker >/dev/null; then
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker "$USER"
fi
if ! swapon --show | grep -q /swapfile; then   # the web build needs more than 2 GB RAM on a t3.small
  sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile >/dev/null && sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
fi

if [ ! -f "$ENV_FILE" ]; then
  ip=$(curl -fsS https://checkip.amazonaws.com)
  umask 077
  cat > "$ENV_FILE" <<EOT
SITE_ADDRESS=${SITE_ADDRESS:-${ip//./-}.sslip.io}
POSTGRES_PASSWORD=$(openssl rand -hex 24)
JWT_SECRET=$(openssl rand -base64 48 | tr -d '\n')
SEED_PASSWORD=${SEED_PASSWORD:-demo-password-123}
EOT
  echo "Created $ENV_FILE (secrets stay on this server)."
fi

sudo docker compose -f docker-compose.yml -f deploy/aws/docker-compose.prod.yml --env-file "$ENV_FILE" up -d --build
echo "Site: https://$(grep ^SITE_ADDRESS "$ENV_FILE" | cut -d= -f2)"
