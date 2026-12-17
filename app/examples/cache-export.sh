#!/bin/sh
# Use case: a CI runner starts with an empty builder. Export the layer cache
# next to the image, then a later build can read it back with --cache-from.
# Run from app/:
#   sh examples/cache-export.sh
set -eu
dest="${1:-/tmp/vervium-buildcache}"
mkdir -p "$dest"
docker buildx build \
  --progress=plain \
  --cache-to "type=local,dest=$dest,mode=max" \
  --load \
  -f examples/Dockerfile.cache \
  -t vervium:cache \
  .
echo "cache dir: $dest"
ls -la "$dest"
