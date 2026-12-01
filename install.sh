#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Earlier revisions installed a compiled QML plugin next to the package.
for qml_root in \
    "${HOME}/.local/lib/qt6/qml" \
    "${HOME}/.local/lib64/qt6/qml"
do
    legacy="${qml_root}/org/kde/plasma/wallpapers/immich"
    if [[ -d "$legacy" ]]; then
        rm -rf "$legacy"
        echo "Removed old compiled plugin: $legacy"
    fi
done

"$ROOT_DIR/kpac" install

echo
echo "If Immich is not visible yet, restart plasmashell or log out and back in."
