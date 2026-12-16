#!/usr/bin/env bash
# Installs the app's dependencies. Run as the user that will run the app (app-user).
set -euo pipefail

# Install mise
curl -fsSL https://mise.run | sh
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

# Use mise to install Node.js and NPM (version pinned in .mise.toml)
cd "$HOME/app"
mise trust .mise.toml
mise install

# Use NPM to install the app's dependencies
npm ci --omit=dev
