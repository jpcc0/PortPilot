#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")" || exit 1
[[ -x ./scripts/setup ]] || {
    echo 'Keep Install.command in a complete PortPilot checkout. See docs/build.md for the Terminal install steps.' >&2
    exit 1
}
echo 'Installing from this checkout into ~/Applications. Login startup stays optional.'
exec ./scripts/setup --install
