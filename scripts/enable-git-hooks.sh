#!/bin/sh
# Leaves personal hooks alone: git runs hooks from one directory only, so switching would disable them.
default_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/hooks" || exit 0
current_dir="$(git config core.hooksPath)"

[ -z "$current_dir" ] || [ "$current_dir" = "$default_dir" ] || exit 0
[ -z "$(find "$default_dir/" ! -type d ! -name '*.sample' 2>/dev/null)" ] || exit 0

git config core.hooksPath .githooks && echo "Turned on the pre-push lint hook" >&2
