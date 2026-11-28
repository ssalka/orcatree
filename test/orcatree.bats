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

# ---------------------------------------------------------------------------------------------
# Config and modes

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

# fake_yq <version line>: put a yq that prints <version line> first on PATH.
fake_yq() {
  mkdir -p "$ROOT/fake-yq"
  printf '#!/bin/sh\necho "%s"\n' "$1" >"$ROOT/fake-yq/yq"
  chmod +x "$ROOT/fake-yq/yq"
  PATH=$ROOT/fake-yq:$PATH
}

@test "a missing yq stops the run with the brew command" {
  without yq
  run orcatree 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *"yq isn't on PATH"*'brew install yq'* ]]
}

@test "the Python yq stops the run with the brew command" {
  fake_yq 'yq 3.4.3'
  run orcatree 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *"isn't mikefarah's yq v4"*'brew install yq'* ]]
}

@test "mikefarah's yq v3 isn't enough" {
  fake_yq 'yq (https://github.com/mikefarah/yq/) version 3.4.1'
  run orcatree 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'brew install yq'* ]]
}

@test "a mode from your config sets the skill" {
  both_configs
  run --separate-stderr orcatree --dry-run --json --proto 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.mode == "proto" and .skill == "prototype"' <<<"$output"
}

@test "a mode from the repo's .orcatree.yaml sets the skill" {
  both_configs
  run --separate-stderr orcatree --dry-run --json --dispatch 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.mode == "dispatch" and .skill == "dispatch"' <<<"$output"
}

@test "the repo's mode wins over yours, with a warning that names it" {
  both_configs
  run --separate-stderr orcatree --dry-run --json --grill 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.skill == "grill-hard"' <<<"$output"
  [ "$stderr" = "orcatree: the --grill mode in $ROOT/repos/pied-piper/.orcatree.yaml replaces the one in ~/.config/orcatree/config.yaml" ]
}

@test "there's no warning when the mode in use isn't defined twice" {
  both_configs
  run --separate-stderr orcatree --dry-run --json --proto 'Fix it'
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "the repo's modes come from the project's main checkout, even in a worktree" {
  both_configs
  mkdir -p "$ROOT/workspaces/feature-x"
  cd "$ROOT/workspaces/feature-x"
  run --separate-stderr orcatree --dry-run --json --dispatch 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.mode == "dispatch"' <<<"$output"
}

@test "with no mode, there's no skill" {
  both_configs
  run --separate-stderr orcatree --dry-run --json 'Fix it'
  jq -e '.mode == null and .skill == null' <<<"$output"
}

@test "an unknown mode flag is a usage error that lists the modes" {
  both_configs
  run orcatree --dry-run --gril 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'unknown option --gril. Modes here: --dispatch, --grill, --proto.'* ]]
}

@test "an unknown mode flag with no modes defined says so" {
  run orcatree --dry-run --grill 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'unknown option --grill. No modes are defined for this project.'* ]]
}

@test "two modes in one run are a usage error" {
  both_configs
  run --separate-stderr orcatree --dry-run --json --grill --proto 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.error.code == "multiple_modes" and (.error.message | test("--grill --proto"))' <<<"$output"
}

@test "a mode and --skill in one run are a usage error" {
  both_configs
  run --separate-stderr orcatree --dry-run --json --grill --skill prototype 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.error.code == "multiple_modes" and (.error.message | test("--grill --skill"))' <<<"$output"
}

@test "the same mode flag twice counts once" {
  both_configs
  run --separate-stderr orcatree --dry-run --json --proto --proto 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.mode == "proto"' <<<"$output"
}

@test "--skill starts the prompt with a skill without a mode" {
  user_skill prototype
  run --separate-stderr orcatree --dry-run --json --skill prototype 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.mode == null and .skill == "prototype"' <<<"$output"
}

@test "an empty config file has no modes" {
  user_config </dev/null
  run --separate-stderr orcatree --dry-run --json 'Fix it'
  [ "$status" -eq 0 ]
}

@test "an unknown top-level key is an error that names the file" {
  user_config <<<$'mode:\n  grill:\n    skill: grill-me'
  run --separate-stderr orcatree --dry-run --json 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.error.code == "config_invalid"' <<<"$output"
  jq -e '.error.message == "~/.config/orcatree/config.yaml: unknown key \"mode\" (the only top-level key is modes)"' <<<"$output"
}

@test "an unknown key in a mode is an error" {
  repo_config <<<$'modes:\n  grill:\n    skill: grill-me\n    prefx: g'
  run orcatree --dry-run 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'.orcatree.yaml: mode "grill": unknown key "prefx"'* ]]
}

@test "a mode can't shadow a built-in flag" {
  user_config <<<$'modes:\n  branch:\n    skill: grill-me'
  run orcatree --dry-run 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'mode "branch" would shadow the built-in --branch'* ]]
}

@test "mode names and prefixes are lowercase words" {
  user_config <<<$'modes:\n  Grill:\n    skill: grill-me'
  run orcatree --dry-run 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'mode "Grill": mode names are lowercase letters, digits and hyphens'* ]]

  user_config <<<$'modes:\n  grill:\n    skill: grill-me\n    prefix: G_R'
  run orcatree --dry-run 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'mode "grill": a prefix is lowercase letters, digits and hyphens'* ]]
}

@test "a mode needs a skill name, without the slash" {
  user_config <<<$'modes:\n  grill:\n    prefix: g'
  run orcatree --dry-run 'Fix it'
  [[ $output == *'mode "grill" needs a skill'* ]]

  user_config <<<$'modes:\n  grill:\n    skill: /grill-me'
  run orcatree --dry-run 'Fix it'
  [[ $output == *'"/grill-me" isn'"'"'t a skill name (leave out the slash)'* ]]
}

@test "a config that isn't valid YAML is an error" {
  user_config <<<$'modes:\n  grill:\n    skill: [unclosed'
  run orcatree --dry-run 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *"config.yaml isn't valid YAML"* ]]
}

@test "XDG_CONFIG_HOME moves your config" {
  export XDG_CONFIG_HOME=$ROOT/xdg
  user_config user.yaml
  user_skill prototype
  run --separate-stderr orcatree --dry-run --json --proto 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.skill == "prototype"' <<<"$output"
}

# ---------------------------------------------------------------------------------------------
# Skill checks

# skill_status <skill>: run a dry run with --skill <skill> and print its exit status.
skill_status() {
  orcatree --dry-run --skill "$1" 'Fix it' >/dev/null 2>&1
  echo $?
}

@test "a skill can be a user or repo skill, or a user or repo command" {
  run skill_status grill-me
  [ "$output" = 2 ]

  user_skill grill-me
  run skill_status grill-me
  [ "$output" = 0 ]

  repo_skill dispatch
  run skill_status dispatch
  [ "$output" = 0 ]

  mkdir -p "$CLAUDE_CONFIG_DIR/commands" "$ROOT/repos/pied-piper/.claude/commands"
  touch "$CLAUDE_CONFIG_DIR/commands/standup.md" "$ROOT/repos/pied-piper/.claude/commands/ship.md"
  run skill_status standup
  [ "$output" = 0 ]
  run skill_status ship
  [ "$output" = 0 ]
}

@test "a missing skill stops the run and says where it looked" {
  both_configs
  rm -r "$CLAUDE_CONFIG_DIR/skills/prototype"
  run --separate-stderr orcatree --dry-run --json --proto 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.error.code == "skill_not_found"' <<<"$output"
  jq -e '.error.message | startswith("the --proto mode starts /prototype, but there'"'"'s no prototype skill or command in ~/.claude/skills, ~/.claude/commands")' <<<"$output"
}

@test "CLAUDE_CONFIG_DIR moves your skills" {
  CLAUDE_CONFIG_DIR=$ROOT/claude-config user_skill grill-me
  CLAUDE_CONFIG_DIR=$ROOT/claude-config run skill_status grill-me
  [ "$output" = 0 ]
}

# plugin <key> <scope> [project path]: install a plugin in Claude's plugin registry.
plugin() {
  local key=$1 scope=$2 project=${3:-} dir=$ROOT/plugins/${1%%@*}
  mkdir -p "$dir" "$CLAUDE_CONFIG_DIR/plugins"
  local registry=$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json
  [ -f "$registry" ] || echo '{"version":2,"plugins":{}}' >"$registry"
  jq --arg key "$key" --arg scope "$scope" --arg project "$project" --arg dir "$dir" '
    .plugins[$key] += [{scope: $scope, installPath: $dir, version: "1.0.0"}
      + (if $project == "" then {} else {projectPath: $project} end)]' \
    "$registry" >"$registry.new"
  mv "$registry.new" "$registry"
}

@test "a plugin:skill is found in the installed plugin's skills or commands" {
  plugin explainer@market user
  mkdir -p "$ROOT/plugins/explainer/skills/diagram" "$ROOT/plugins/explainer/commands"
  touch "$ROOT/plugins/explainer/skills/diagram/SKILL.md" "$ROOT/plugins/explainer/commands/recap.md"
  run skill_status explainer:diagram
  [ "$output" = 0 ]
  run skill_status explainer:recap
  [ "$output" = 0 ]
  run skill_status explainer:missing
  [ "$output" = 2 ]
  run skill_status other:diagram
  [ "$output" = 2 ]
}

@test "a plugin's own SKILL.md is the skill named after the plugin" {
  plugin explainer@market user
  touch "$ROOT/plugins/explainer/SKILL.md"
  run skill_status explainer:explainer
  [ "$output" = 0 ]
}

@test "a plugin installed for another project doesn't count" {
  plugin explainer@market project /somewhere/else
  mkdir -p "$ROOT/plugins/explainer/skills/diagram"
  touch "$ROOT/plugins/explainer/skills/diagram/SKILL.md"
  run skill_status explainer:diagram
  [ "$output" = 2 ]

  plugin explainer@market project "$ROOT/repos/pied-piper"
  run skill_status explainer:diagram
  [ "$output" = 0 ]
}

@test "a missing plugin skill names the plugin" {
  run orcatree --dry-run --skill explainer:diagram 'Fix it'
  [ "$status" -eq 2 ]
  [[ $output == *'--skill starts /explainer:diagram, but no installed explainer plugin has a skill or command named diagram'* ]]
}

# ---------------------------------------------------------------------------------------------
# Modes in --help

@test "--help lists the modes in the project you're in, and where each comes from" {
  both_configs
  run --separate-stderr orcatree --help
  [ "$status" -eq 0 ]
  [[ $output == *'Modes in pied-piper:'* ]]
  [[ $output == *'--dispatch'*'/dispatch'*'.orcatree.yaml'* ]]
  [[ $output == *'--grill'*'/grill-hard'*'.orcatree.yaml, replacing yours'* ]]
  [[ $output == *'--proto'*'/prototype'*'your config'* ]]
}

@test "--help outside every project lists only your modes" {
  both_configs
  cd "$ROOT/elsewhere"
  run orcatree --help
  [ "$status" -eq 0 ]
  [[ $output == *'Your modes:'* ]]
  [[ $output == *'/grill-me'*'your config'* ]]
  [[ $output != *'dispatch'* ]]
}

@test "--help without modes says where to define them" {
  run orcatree --help
  [[ $output == *'Modes in pied-piper: none yet. Define them in ~/.config/orcatree/config.yaml or '*'/repos/pied-piper/.orcatree.yaml.'* ]]
}

@test "--help doesn't start Orca" {
  both_configs
  FAKE_ORCA_DOWN=1 run orcatree --help
  [ "$status" -eq 0 ]
  [[ $output == *'Your modes:'* ]]
  run ! grep -q '"open"' "$FAKE_LOG_DIR/orca.log"
}

@test "--help --project lists that project's modes" {
  both_configs
  cd "$ROOT/elsewhere"
  run orcatree --help --project pied
  [[ $output == *'Modes in pied-piper:'*'--dispatch'* ]]
}

@test "--help --json prints the modes as JSON" {
  both_configs
  run --separate-stderr orcatree --help --json
  [ "$status" -eq 0 ]
  jq -e '.project == "pied-piper"' <<<"$output"
  jq -e '[.modes[].name] == ["grill", "proto", "dispatch"]' <<<"$output"
  jq -e '.modes[] | select(.name == "dispatch") | .prefix == "manager"' <<<"$output"
  jq -e '.modes[] | select(.name == "grill") | .replaces and .skill == "grill-hard"' <<<"$output"
}

@test "--help still works with a broken config, and warns about it" {
  user_config <<<$'modes: [1'
  run --separate-stderr orcatree --help
  [ "$status" -eq 0 ]
  [[ $output == *'Usage:'* ]]
  [[ $stderr == *"isn't valid YAML"* ]]
}
