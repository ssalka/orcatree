# Shared by the bats files. test/fakes comes first on PATH, HOME, XDG_* and CLAUDE_CONFIG_DIR
# point into a temp dir, and CODEX_HOME is unset, so the tests never touch the real Orca, Claude
# or Codex.
#
# shellcheck shell=bash

# shellcheck disable=SC2034 # the bats files read ORCATREE_BIN, BRIDGE_BIN and the rest
setup() {
  ROOT=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  FIXTURES=$BATS_TEST_DIRNAME/fixtures
  ORCATREE_BIN=$BATS_TEST_DIRNAME/../bin/orcatree
  BRIDGE_BIN=$BATS_TEST_DIRNAME/../libexec/orcatree-bridge
  export FAKE_ROOT=$ROOT FAKE_FIXTURES=$FIXTURES FAKE_LOG_DIR=$ROOT/log FAKE_STATE=$ROOT/state
  export HOME=$ROOT/home
  export XDG_CONFIG_HOME=$HOME/.config XDG_STATE_HOME=$HOME/.local/state
  export CLAUDE_CONFIG_DIR=$HOME/.claude
  export TMPDIR=$ROOT/tmp
  export PATH=$BATS_TEST_DIRNAME/fakes:$PATH
  unset CODEX_HOME ORCATREE_DEFAULT_PROJECT ORCATREE_NAMING_MODEL ORCATREE_CODEX_NAMING_MODEL
  unset ORCATREE_NAMING_TIMEOUT
  unset ORCATREE_SETUP_TIMEOUT
  mkdir -p "$FAKE_LOG_DIR" "$FAKE_STATE" "$HOME" "$TMPDIR" "$ROOT/elsewhere" "$ROOT/workspaces"
  touch "$FAKE_LOG_DIR/orca.log" "$FAKE_LOG_DIR/claude.log" "$FAKE_LOG_DIR/codex.log"
  make_repo pied-piper
  make_repo aviato-ios-app
  make_repo aviato-web
  cd "$ROOT/repos/pied-piper" || return 1
}

# make_repo <name>: a git repo with one commit, as a project's main checkout.
make_repo() {
  local dir=$ROOT/repos/$1
  mkdir -p "$dir"
  git -C "$dir" init -q -b main
  git -C "$dir" -c user.name=test -c user.email=test@example.com \
    commit -q --allow-empty -m 'Initial commit'
}

# without <command>: limit PATH to the fakes and the tools the script uses, minus <command>.
without() {
  local dir=$ROOT/sandbox-bin cmd found
  mkdir -p "$dir"
  for cmd in orca claude codex bash cat cp cut dirname env git grep head jq ls mkdir mktemp readlink rm sed \
    sleep sort touch tr wc yq; do
    [ "$cmd" = "$1" ] && continue
    found=$(command -v "$cmd") || continue
    case $found in /*) ln -sf "$found" "$dir/$cmd" ;; esac
  done
  PATH=$dir
}

# user_config [fixture]: install a user config. With no fixture, read it from stdin.
user_config() {
  mkdir -p "$XDG_CONFIG_HOME/orcatree"
  if [ $# -gt 0 ]; then
    cp "$FIXTURES/config/$1" "$XDG_CONFIG_HOME/orcatree/config.yaml"
  else
    cat >"$XDG_CONFIG_HOME/orcatree/config.yaml"
  fi
}

# repo_config [fixture]: install pied-piper's .orcatree.yaml. With no fixture, read it from stdin.
repo_config() {
  if [ $# -gt 0 ]; then
    cp "$FIXTURES/config/$1" "$ROOT/repos/pied-piper/.orcatree.yaml"
  else
    cat >"$ROOT/repos/pied-piper/.orcatree.yaml"
  fi
}

# user_skill <name> / repo_skill <name>: a skill in ~/.claude/skills or pied-piper/.claude/skills.
user_skill() {
  mkdir -p "$CLAUDE_CONFIG_DIR/skills/$1"
  touch "$CLAUDE_CONFIG_DIR/skills/$1/SKILL.md"
}
repo_skill() {
  mkdir -p "$ROOT/repos/pied-piper/.claude/skills/$1"
  touch "$ROOT/repos/pied-piper/.claude/skills/$1/SKILL.md"
}

# both_configs: the user and repo fixture configs, with the skills they name.
both_configs() {
  user_config user.yaml
  repo_config repo.yaml
  user_skill grill-me
  user_skill prototype
  repo_skill dispatch
  repo_skill grill-hard
}

# orca_calls <subcommand>: the logged orca calls for a subcommand such as "worktree create".
orca_calls() {
  jq -c --arg cmd "$1" 'select(.[0:2] == ($cmd | split(" ")))' "$FAKE_LOG_DIR/orca.log"
}

# includes <lines>: write pied-piper's .worktreeinclude, and gitignore and create .env files and
# .mcp.json in its main checkout.
includes() {
  local main=$ROOT/repos/pied-piper
  printf '%s\n' "$@" >"$main/.worktreeinclude"
  printf '%s\n' '.env' '.mcp.json' 'missing.env' >"$main/.gitignore"
  mkdir -p "$main/packages/api"
  echo 'SECRET=1' >"$main/packages/api/.env"
  echo '{}' >"$main/.mcp.json"
  echo 'tracked' >"$main/tracked.txt"
}
