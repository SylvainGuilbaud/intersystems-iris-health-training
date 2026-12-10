#!/usr/bin/env bash

set -e

cd "$(dirname "$0")/iris/angular"

# Install dependencies on first run (node_modules is git-ignored)
if [ ! -d node_modules ]; then
  echo "Installing Angular dependencies (first run)..."
  npm install
fi

# 4200 is already used by the ../todo repo
npx ng serve --port "${PORT:-4300}"