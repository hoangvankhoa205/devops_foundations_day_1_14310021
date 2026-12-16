#!/usr/bin/env bash
# Runs on the EC2 instance (via remote-exec) after the app files are uploaded to ~/app.
set -euo pipefail

# Node 25 prebuilt binaries link libatomic; not guaranteed in the Ubuntu cloud image (no-op if present).
# Wait for cloud-init first so its apt run doesn't hold the dpkg lock.
cloud-init status --wait > /dev/null
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq libatomic1

curl -fsSL https://mise.run | sh
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

cd ~/app
mise trust .mise.toml
mise install
npm ci --omit=dev

# ponytail: nohup like the lab; app dies on reboot. Use a systemd unit if that matters.
NODE_ENV=production setsid nohup npm start > ~/app.log 2>&1 < /dev/null &
sleep 3
curl -fsS localhost:8080 > /dev/null || { cat ~/app.log; exit 1; }
