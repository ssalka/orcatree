#!/usr/bin/env bash
#
# Symlinks bin/orcatree into ~/.local/bin, and warns when that folder isn't on PATH or a
# dependency is missing. Run it again after moving the clone.

set -eu

here=$(cd "$(dirname "$0")" && pwd -P)
bin_dir=$HOME/.local/bin
link=$bin_dir/orcatree

if [ -e "$link" ] && [ ! -L "$link" ]; then
  echo "install.sh: $link exists and isn't a symlink, so it was left alone" >&2
  exit 1
fi

mkdir -p "$bin_dir"
ln -sfn "$here/bin/orcatree" "$link"
echo "Linked $link -> $here/bin/orcatree"

case ":$PATH:" in
  *":$bin_dir:"*) ;;
  *)
    echo "warning: $bin_dir isn't on your PATH. Add this line to your shell profile:" >&2
    echo "  export PATH=\"\$HOME/.local/bin:\$PATH\"" >&2
    ;;
esac

for cmd in orca jq git yq; do
  command -v "$cmd" >/dev/null 2>&1 || echo "warning: orcatree needs $cmd, which isn't on PATH" >&2
done
if ! command -v claude >/dev/null 2>&1 && ! command -v codex >/dev/null 2>&1; then
  echo "warning: orcatree needs claude or codex on PATH" >&2
fi
if command -v yq >/dev/null 2>&1 && ! yq --version 2>&1 | grep -q mikefarah; then
  echo "warning: the yq on PATH isn't mikefarah's yq v4. Install it with: brew install yq" >&2
fi
