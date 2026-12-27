#!/bin/bash
# Makes dist/VIceMac.zip, the file to attach to a GitHub release.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf dist; mkdir dist
bash build.sh "$PWD/dist/VIceMac.app"
codesign --verify --strict "dist/VIceMac.app"
ditto -c -k --keepParent dist/VIceMac.app dist/VIceMac.zip
rm -rf dist/VIceMac.app
shasum -a 256 dist/VIceMac.zip
