#!/usr/bin/env bats
#
# Tests for bin/orcatree. test/fakes comes first on PATH, and HOME, XDG_* and CLAUDE_CONFIG_DIR
# point into a temp dir, so the tests never touch the real Orca or Claude. To run the script
# under the bash 3.2 that macOS ships, set ORCATREE_TEST_BASH=/bin/bash.

bats_require_minimum_version 1.5.0

setup() {
  ROOT=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  FIXTURES=$BATS_TEST_DIRNAME/fixtures
  ORCATREE_BIN=$BATS_TEST_DIRNAME/../bin/orcatree
  export FAKE_ROOT=$ROOT FAKE_FIXTURES=$FIXTURES FAKE_LOG_DIR=$ROOT/log FAKE_STATE=$ROOT/state
  export HOME=$ROOT/home
  export XDG_CONFIG_HOME=$HOME/.config XDG_STATE_HOME=$HOME/.local/state
  export CLAUDE_CONFIG_DIR=$HOME/.claude
  export TMPDIR=$ROOT/tmp
  export PATH=$BATS_TEST_DIRNAME/fakes:$PATH
  unset ORCATREE_DEFAULT_PROJECT ORCATREE_NAMING_MODEL ORCATREE_NAMING_TIMEOUT
  unset ORCATREE_SETUP_TIMEOUT
  mkdir -p "$FAKE_LOG_DIR" "$FAKE_STATE" "$HOME" "$TMPDIR" "$ROOT/elsewhere" "$ROOT/workspaces"
  touch "$FAKE_LOG_DIR/orca.log" "$FAKE_LOG_DIR/claude.log"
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

# orcatree <args>: run the script under test, with nothing on stdin.
orcatree() {
  "${ORCATREE_TEST_BASH:-bash}" "$ORCATREE_BIN" "$@" </dev/null
}

# piped <text> <args>: run the script under test with <text> on stdin.
piped() {
  local text=$1
  shift
  printf '%s' "$text" | "${ORCATREE_TEST_BASH:-bash}" "$ORCATREE_BIN" "$@"
}

# without <command>: limit PATH to the fakes and the tools the script uses, minus <command>.
without() {
  local dir=$ROOT/sandbox-bin cmd found
  mkdir -p "$dir"
  for cmd in orca claude bash cat cp dirname env git grep head jq ls mkdir mktemp rm sed sleep \
    sort touch tr wc yq; do
    [ "$cmd" = "$1" ] && continue
    found=$(command -v "$cmd") || continue
    case $found in /*) ln -sf "$found" "$dir/$cmd" ;; esac
  done
  PATH=$dir
}

# ---------------------------------------------------------------------------------------------
# Arguments

@test "--help prints the usage and exits 0" {
  run orcatree --help
  [ "$status" -eq 0 ]
  [[ $output == *'Usage:'* ]]
  [[ $output == *'--dry-run'* ]]
}

@test "-h is --help" {
  run orcatree -h
  [ "$status" -eq 0 ]
  [[ $output == *'Usage:'* ]]
}

@test "--version prints the version" {
  run orcatree --version
  [ "$status" -eq 0 ]
  [[ $output == 'orcatree '[0-9]* ]]
}

@test "no prompt is a usage error" {
  run orcatree --bg
  [ "$status" -eq 2 ]
  [[ $output == *'no prompt'* ]]
}

@test "a blank prompt is a usage error" {
  run orcatree '   '
  [ "$status" -eq 2 ]
  [[ $output == *'no prompt'* ]]
}

@test "an unknown short option is a usage error" {
  run orcatree -x 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'unknown option -x'* ]]
}

@test "an option that can't be a mode name is a usage error" {
  run orcatree --Grill 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'unknown option --Grill'* ]]
}

@test "a value flag without a value is a usage error" {
  run orcatree 'Fix it' --project
  [ "$status" -eq 2 ]
  [[ $output == *'--project needs a value'* ]]

  run orcatree --model= 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'--model needs a value'* ]]
}

@test "a boolean flag or mode flag can't take a value" {
  run orcatree --bg=yes 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *"--bg doesn't take a value"* ]]

  run orcatree --grill=yes 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *"--grill doesn't take a value"* ]]
}

@test "--json reports a usage error as JSON on stdout" {
  run --separate-stderr orcatree --json
  [ "$status" -eq 2 ]
  jq -e '.error.code == "usage" and (.error.message | test("no prompt"))' <<<"$output"
  [ -z "$stderr" ]
}

@test "--json applies to an error found before --json is parsed" {
  run --separate-stderr orcatree -x --json 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.error.message == "unknown option -x"' <<<"$output"
}

@test "a prompt can come from stdin" {
  run piped 'Fix the login bug' --bg
  [[ $output != *'no prompt'* ]]
}

@test "a missing dependency stops the run" {
  without jq
  run orcatree 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *"jq isn't on PATH"* ]]
}

@test "a missing dependency is reported as JSON without jq" {
  without jq
  run --separate-stderr orcatree --json 'Fix it'
  [ "$status" -eq 2 ]
  [ "$output" = '{"error":{"code":"missing_dependency","message":"jq isn'"'"'t on PATH"}}' ]
}

# ---------------------------------------------------------------------------------------------
# Orca and the project

# project_of <args>: run a dry run and print the project it picked.
project_of() {
  orcatree --dry-run --json "$@" 'Fix it' | jq -r .project
}

@test "--project matches a display name exactly" {
  run project_of --project aviato-web
  [ "$output" = aviato-web ]
}

@test "--project ignores case and also takes a project id" {
  run project_of --project Pied-Piper
  [ "$output" = pied-piper ]
  run project_of --project github:pied-piper/pied-piper
  [ "$output" = pied-piper ]
}

@test "--project matches a unique prefix" {
  run project_of --project pied
  [ "$output" = pied-piper ]
  run project_of --project aviato-i
  [ "$output" = aviato-ios-app ]
}

@test "an ambiguous --project prefix lists the matches" {
  run --separate-stderr orcatree --dry-run --json --project aviato 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.error.code == "project_ambiguous"' <<<"$output"
  jq -e '.error.message | test("aviato-ios-app, aviato-web")' <<<"$output"
}

@test "an unknown --project lists the valid names" {
  run orcatree --dry-run --project nope 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'"nope" doesn'"'"'t match any Orca project'* ]]
  [[ $output == *'pied-piper, aviato-ios-app, aviato-web, remote-only'* ]]
}

@test "a project without a checkout on this machine is an error" {
  run orcatree --dry-run --project remote-only 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'remote-only has no checkout on this machine'* ]]
}

@test "the main checkout you're in picks the project" {
  run project_of
  [ "$output" = pied-piper ]
}

@test "a folder inside an Orca worktree picks its project" {
  mkdir -p "$ROOT/workspaces/feature-x/packages/api"
  cd "$ROOT/workspaces/feature-x/packages/api"
  run project_of
  [ "$output" = pied-piper ]
}

@test "a main checkout that Orca's worktree list misses is matched by its repo path" {
  mkdir -p "$ROOT/repos/aviato-web/src"
  cd "$ROOT/repos/aviato-web/src"
  run project_of
  [ "$output" = aviato-web ]
  grep -qx '\["worktree","current","--json"\]' "$FAKE_LOG_DIR/orca.log"
}

@test "ORCATREE_DEFAULT_PROJECT applies outside every registered repo" {
  cd "$ROOT/elsewhere"
  ORCATREE_DEFAULT_PROJECT=aviato-i run project_of
  [ "$output" = aviato-ios-app ]
}

@test "ORCATREE_DEFAULT_PROJECT doesn't override the folder you're in" {
  ORCATREE_DEFAULT_PROJECT=aviato-web run project_of
  [ "$output" = pied-piper ]
}

@test "--project overrides the folder you're in" {
  run project_of --project aviato-web
  [ "$output" = aviato-web ]
}

@test "outside every repo, with no default, the run stops and lists the projects" {
  cd "$ROOT/elsewhere"
  run orcatree --dry-run 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *"you aren't in an Orca project's folder"* ]]
  [[ $output == *'pied-piper, aviato-ios-app, aviato-web, remote-only'* ]]
}

@test "Orca is started when its runtime isn't reachable" {
  FAKE_ORCA_DOWN=1 run --separate-stderr orcatree --dry-run --json 'Fix it'
  [ "$status" -eq 0 ]
  [[ $stderr == *"Orca isn't running, so starting it"* ]]
  grep -qx '\["open"\]' "$FAKE_LOG_DIR/orca.log"
  jq -e '.project == "pied-piper"' <<<"$output"
}

@test "Orca isn't started when it's already reachable" {
  run orcatree --dry-run 'Fix it'
  [ "$status" -eq 0 ]
  run ! grep -q '"open"' "$FAKE_LOG_DIR/orca.log"
}

@test "the run stops when Orca still isn't reachable after orca open" {
  FAKE_ORCA_DOWN=1 FAKE_ORCA_OPEN_FAILS=1 run --separate-stderr orcatree --dry-run --json 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.error.code == "orca_unreachable"' <<<"$output"
}
