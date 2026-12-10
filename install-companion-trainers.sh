#!/usr/bin/env bash
set -euo pipefail

cd /opt/amd-trainer

install_companion() {
    local prefix="$1" stage="$2" name="$3"
    local root="/opt/trainer-companions/${name}"
    local repository revision
    repository="$(sed -nE "s/^${prefix}_TRAINER_REPOSITORY = \"([^\"]+)\"$/\1/p" "/opt/trainer/${stage}.py")"
    revision="$(sed -nE "s/^${prefix}_TRAINER_REVISION = \"([0-9a-f]{40})\"$/\1/p" "/opt/trainer/${stage}.py")"
    test -n "$repository" && test -n "$revision" || return 1

    git init -q "$root"
    git -C "$root" fetch -q --depth=1 "$repository" "$revision"
    git -C "$root" checkout -q --detach FETCH_HEAD
    if [[ "$prefix" == OWW ]]; then
        git -C "$root" apply /opt/trainer/openwakeword-quality.patch
    fi
    git -C "$root" apply "/opt/amd-trainer/${name}-rocm.patch"
}

install_companion OWW openwakeword_stage openwakeword
install_companion NWW nanowakeword_stage nanowakeword
