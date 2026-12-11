#!/usr/bin/env bats
#
# Tests for libexec/orcatree-bridge, the front end the macOS app runs. What a run does is tested
# through the command line in orcatree.bats. These tests cover what the bridge adds: its commands
# and the events it reports.

bats_require_minimum_version 1.5.0

load helpers

# bridge <args>: run the bridge, with nothing on stdin.
bridge() {
  "${ORCATREE_TEST_BASH:-bash}" "$BRIDGE_BIN" "$@" </dev/null
}

# piped <text> <args>: run the bridge with <text> on stdin.
piped() {
  local text=$1
  shift
  printf '%s' "$text" | "${ORCATREE_TEST_BASH:-bash}" "$BRIDGE_BIN" "$@"
}

# last_event: the last line of $output, which says how the command ended.
last_event() {
  tail -n 1 <<<"$output"
}

# events <name>: the lines of $output that are <name> events.
events() {
  jq -c --arg name "$1" 'select(.event == $name)' <<<"$output"
}

# ---------------------------------------------------------------------------------------------
# Events

@test "every line the bridge prints is a JSON object with an event" {
  both_configs
  run --separate-stderr bridge run --grill 'Rework the score panel (ENG-812)'
  [ "$status" -eq 0 ]
  jq -e 'type == "object" and (.event | type) == "string"' <<<"$output"
}

@test "an unknown command is a usage error" {
  run bridge frobnicate
  [ "$status" -eq 2 ]
  jq -e '.event == "error" and .error.code == "usage"' <<<"$output"
}

# ---------------------------------------------------------------------------------------------
# doctor

@test "doctor reports the version, the dependencies and where things are" {
  run --separate-stderr bridge doctor
  [ "$status" -eq 0 ]
  jq -e --arg home "$HOME" '.event == "doctor" and (.version | test("^[0-9]")) and .orca == "running"
    and ([.dependencies[].name] == ["orca", "claude", "codex", "jq", "git", "yq"])
    and all(.dependencies[]; .problem == null and (.path | startswith("/")))
    and .userConfig == $home + "/.config/orcatree/config.yaml"
    and .promptDir == $home + "/.local/state/orcatree/prompts"
    and .draftDir == $home + "/.local/state/orcatree/drafts"
    and .imageDir == $home + "/.local/state/orcatree/images"
    and .defaultProject == null' <<<"$output"
}

@test "doctor says when Orca isn't running, and doesn't start it" {
  FAKE_ORCA_DOWN=1 run --separate-stderr bridge doctor
  [ "$status" -eq 0 ]
  jq -e '.orca == "stopped"' <<<"$output"
  [ -z "$(orca_calls open)" ]
}

@test "doctor names what's wrong with a dependency instead of failing" {
  mkdir -p "$ROOT/fake-yq"
  printf '#!/bin/sh\necho "yq 3.4.3"\n' >"$ROOT/fake-yq/yq"
  chmod +x "$ROOT/fake-yq/yq"
  PATH=$ROOT/fake-yq:$PATH run --separate-stderr bridge doctor
  [ "$status" -eq 0 ]
  jq -e '.dependencies[] | select(.name == "yq") | .problem | test("mikefarah")' <<<"$output"
}

@test "doctor still answers when jq is missing" {
  local jq
  jq=$(command -v jq)
  without jq
  run --separate-stderr bridge doctor
  [ "$status" -eq 0 ]
  "$jq" -e '.orca == "unknown"
    and (.dependencies[] | select(.name == "jq") | .path == null and .problem == "jq isn'"'"'t on PATH")' \
    <<<"$output"
}

@test "doctor passes ORCATREE_DEFAULT_PROJECT on" {
  ORCATREE_DEFAULT_PROJECT=aviato-web run --separate-stderr bridge doctor
  jq -e '.defaultProject == "aviato-web"' <<<"$output"
}

# ---------------------------------------------------------------------------------------------
# open, projects, modes, worktrees

@test "open starts Orca when it isn't running" {
  FAKE_ORCA_DOWN=1 run --separate-stderr bridge open
  [ "$status" -eq 0 ]
  [ "$(last_event)" = '{"event":"opened"}' ]
  [ -n "$(events warning)" ]
  [ -n "$(orca_calls open)" ]
}

@test "open does nothing when Orca is running" {
  run --separate-stderr bridge open
  [ "$status" -eq 0 ]
  [ "$output" = '{"event":"opened"}' ]
  [ -z "$(orca_calls open)" ]
}

@test "projects lists each project with its checkout, or null without one" {
  cd "$ROOT/elsewhere"
  run --separate-stderr bridge projects
  [ "$status" -eq 0 ]
  jq -e --arg root "$ROOT" '.event == "projects" and .default == null
    and ([.projects[].name] == ["pied-piper", "aviato-ios-app", "aviato-web", "remote-only"])
    and .projects[0] == {id: "github:pied-piper/pied-piper", name: "pied-piper",
      path: ($root + "/repos/pied-piper")}
    and .projects[3].path == null' <<<"$output"
}

@test "projects names the default: the folder's project, then ORCATREE_DEFAULT_PROJECT" {
  run --separate-stderr bridge projects
  jq -e '.default == "github:pied-piper/pied-piper"' <<<"$output"

  cd "$ROOT/elsewhere"
  ORCATREE_DEFAULT_PROJECT=aviato-w run --separate-stderr bridge projects
  jq -e '.default == "repo:r-aviato-web"' <<<"$output"

  ORCATREE_DEFAULT_PROJECT=nonesuch run --separate-stderr bridge projects
  [ "$status" -eq 0 ]
  jq -e '.default == null' <<<"$output"
}

@test "projects doesn't start Orca" {
  FAKE_ORCA_DOWN=1 run --separate-stderr bridge projects
  [ "$status" -eq 2 ]
  jq -e '.event == "error" and .error.code == "orca_unreachable"' <<<"$output"
  [ -z "$(orca_calls open)" ]
}

@test "modes lists a project's modes, and where each file is" {
  both_configs
  cd "$ROOT/elsewhere"
  run --separate-stderr bridge modes --project pied-piper
  [ "$status" -eq 0 ]
  jq -e --arg root "$ROOT" --arg home "$HOME" '.event == "modes" and .project == "pied-piper"
    and .projectId == "github:pied-piper/pied-piper"
    and .userConfig == $home + "/.config/orcatree/config.yaml"
    and .repoConfig == $root + "/repos/pied-piper/.orcatree.yaml"
    and (.modes | map(.name) | index("grill") != null)
    and (.modes[] | select(.name == "grill") | .replaces == true and .skill == "grill-hard")' \
    <<<"$output"
}

@test "modes without a project lists only yours" {
  both_configs
  cd "$ROOT/elsewhere"
  run --separate-stderr bridge modes
  [ "$status" -eq 0 ]
  jq -e '.project == null and .projectId == null and .repoConfig == null
    and (.modes[] | select(.name == "grill") | .skill == "grill-me")' <<<"$output"
}

@test "modes reports a broken config as a warning, and still lists the rest" {
  both_configs
  echo 'colour: blue' | repo_config
  run --separate-stderr bridge modes
  [ "$status" -eq 0 ]
  jq -e '.message | test("unknown key")' <<<"$(events warning)"
  jq -e '.modes | map(.name) | index("proto") != null' <<<"$(last_event)"
}

@test "worktrees lists the project's worktrees, without the archived ones" {
  run --separate-stderr bridge worktrees --project pied-piper
  [ "$status" -eq 0 ]
  jq -e --arg root "$ROOT" '.event == "worktrees" and (.worktrees | length) == 2
    and .worktrees[0] == {id: ("r-pied-piper::" + $root + "/repos/pied-piper"),
      path: ($root + "/repos/pied-piper"), name: "pied-piper", branch: "main", main: true}
    and .worktrees[1].name == "Feature X" and .worktrees[1].branch == "feature-x"
    and .worktrees[1].main == false' <<<"$output"
  [[ $(orca_calls 'worktree list') == *'"--repo","id:r-pied-piper"'* ]]
}

@test "worktrees for an unknown project is an error" {
  run --separate-stderr bridge worktrees --project hooli
  [ "$status" -eq 2 ]
  jq -e '.error.code == "project_not_found"' <<<"$output"
}

# ---------------------------------------------------------------------------------------------
# issue

@test "issue finds the key in a prompt on stdin, without Orca or Claude" {
  run --separate-stderr piped 'Rework the score panel (ENG-812)' issue
  [ "$status" -eq 0 ]
  [ "$output" = '{"event":"issue","issue":"ENG-812","link":{"flag":"--linear-issue","value":"ENG-812"}}' ]
  [ ! -s "$FAKE_LOG_DIR/orca.log" ]
  [ ! -s "$FAKE_LOG_DIR/claude.log" ]
}

@test "issue reports a reference URL as a link without a key" {
  run --separate-stderr bridge issue 'Fix https://github.com/pied-piper/pied-piper/issues/42 now'
  [ "$output" = '{"event":"issue","issue":null,"link":{"flag":"--reference","value":"https://github.com/pied-piper/pied-piper/issues/42"}}' ]
}

@test "issue with nothing to find, or no prompt at all, is null" {
  run --separate-stderr bridge issue 'Use UTF-8 everywhere'
  [ "$output" = '{"event":"issue","issue":null,"link":null}' ]
  run --separate-stderr bridge issue
  [ "$status" -eq 0 ]
  [ "$output" = '{"event":"issue","issue":null,"link":null}' ]
}

@test "issue takes --issue, and says when it isn't a key" {
  run --separate-stderr bridge issue --issue eng-7 'Fix ENG-812'
  jq -e '.issue == "ENG-7"' <<<"$output"
  run --separate-stderr bridge issue --issue nope 'Fix ENG-812'
  [ "$status" -eq 2 ]
  jq -e '.event == "error" and .error.code == "usage"' <<<"$output"
}

# ---------------------------------------------------------------------------------------------
# name

@test "name asks haiku for the prompt's slug, told the project's name" {
  cd "$ROOT/elsewhere"
  run --separate-stderr piped 'Rework the score panel (ENG-812)' name --project aviato-web
  [ "$status" -eq 0 ]
  [ "$output" = '{"event":"name","slug":"weissman-score-panel"}' ]
  jq -e '.[11] | contains("already in the aviato-web project")' "$FAKE_LOG_DIR/claude.log"
  [ -z "$(ls "$TMPDIR")" ]
}

@test "name with --model codex asks luna, not haiku" {
  run --separate-stderr piped 'Rework the score panel (ENG-812)' name --model codex
  [ "$status" -eq 0 ]
  [ "$output" = '{"event":"name","slug":"nucleus-score-panel"}' ]
  jq -e '.[0:3] == ["exec", "--model", "gpt-6-luna"]' "$FAKE_LOG_DIR/codex.log"
  [ ! -s "$FAKE_LOG_DIR/claude.log" ]
}

@test "name leaves out the key haiku put in anyway" {
  FAKE_CLAUDE_SLUG=eng-812-weissman-score run --separate-stderr piped 'Fix ENG-812' name
  [ "$output" = '{"event":"name","slug":"weissman-score"}' ]
}

@test "name leaves out the --issue key, not the prompt's" {
  FAKE_CLAUDE_SLUG=eng-812-weissman-score run --separate-stderr piped 'Fix it, see ENG-900' \
    name --issue ENG-812
  [ "$output" = '{"event":"name","slug":"weissman-score"}' ]
}

@test "name without a prompt, or with haiku failing, is an error" {
  run --separate-stderr bridge name
  [ "$status" -eq 2 ]
  jq -e '.error.code == "usage"' <<<"$output"
  FAKE_CLAUDE_FAIL=1 run --separate-stderr piped 'Fix it' name
  [ "$status" -eq 2 ]
  jq -e '.error.code == "naming_failed"' <<<"$output"
}

@test "a TERM signal stops name and haiku with it" {
  printf 'Fix it' | FAKE_CLAUDE_SLEEP=20 "${ORCATREE_TEST_BASH:-bash}" "$BRIDGE_BIN" name \
    >"$ROOT/out" 2>/dev/null 3>&- &
  local pid=$! tries=0 status=0
  until [ -s "$FAKE_LOG_DIR/claude.pid" ]; do
    sleep 0.1
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || return 1
  done
  kill -TERM "$pid"
  wait "$pid" || status=$?
  [ "$status" -eq 2 ]
  jq -e '.error.code == "stopped"' "$ROOT/out"
  run ! kill -0 "$(cat "$FAKE_LOG_DIR/claude.pid")"
}

# ---------------------------------------------------------------------------------------------
# plan

@test "plan reports each step, then the plan a dry run prints" {
  both_configs
  run --separate-stderr bridge plan --proto 'Rework the score panel (ENG-812)'
  [ "$status" -eq 0 ]
  [ "$(jq -r 'select(.event == "step") | .step' <<<"$output" | tr '\n' ' ')" = \
    'dependencies project mode issue names ' ]
  jq -e --arg root "$ROOT" '.event == "plan" and .dryRun == true and .project == "pied-piper"
    and .mode == "proto" and .skill == "prototype" and .issue == "ENG-812"
    and .branch == "eng-812-weissman-score-panel" and .session == "proto-eng-812"
    and .worktree == null and .repo == $root + "/repos/pied-piper"
    and .link == {flag: "--linear-issue", value: "ENG-812"}
    and (.commands | length) == 2' <<<"$(last_event)"
  [ -z "$(orca_calls 'worktree create')" ]
}

@test "the plan matches the command line's --dry-run --json" {
  both_configs
  run --separate-stderr bridge plan --grill --bg --base main 'Rework the score panel (ENG-812)'
  local plan
  plan=$(last_event | jq -S 'del(.event, .repo, .link)')
  run --separate-stderr "${ORCATREE_TEST_BASH:-bash}" "$ORCATREE_BIN" --dry-run --json --grill --bg \
    --base main 'Rework the score panel (ENG-812)'
  [ "$plan" = "$(jq -S . <<<"$output")" ]
}

@test "each step carries what the run has worked out so far" {
  both_configs
  run --separate-stderr bridge plan --proto 'Rework the score panel (ENG-812)'
  jq -e 'has("state") | not' <<<"$(events step | sed -n 1p)"
  jq -e '.step == "mode" and .state.project == "pied-piper" and .state.mode == null' \
    <<<"$(events step | sed -n 3p)"
  jq -e '.step == "issue" and .state.mode == "proto" and .state.skill == "prototype"
    and .state.issue == null' <<<"$(events step | sed -n 4p)"
  jq -e '.step == "names" and .state.issue == "ENG-812" and .state.branch == null' \
    <<<"$(events step | sed -n 5p)"
}

@test "a plan with --slug uses it and doesn't ask haiku" {
  run --separate-stderr bridge plan --slug middle-out-compression 'Rework it (ENG-812)'
  [ "$status" -eq 0 ]
  jq -e '.branch == "eng-812-middle-out-compression"' <<<"$(last_event)"
  [ ! -s "$FAKE_LOG_DIR/claude.log" ]
}

@test "a Codex plan with --slug uses it and doesn't ask luna" {
  run --separate-stderr bridge plan --slug middle-out-compression --model codex 'Rework it (ENG-812)'
  [ "$status" -eq 0 ]
  jq -e '.branch == "eng-812-middle-out-compression"' <<<"$(last_event)"
  [ ! -s "$FAKE_LOG_DIR/codex.log" ]
}

@test "a --slug that isn't a slug is ignored, and haiku is asked" {
  run --separate-stderr bridge plan --slug 'Not A Slug' 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.branch == "weissman-score-panel"' <<<"$(last_event)"
  [ -s "$FAKE_LOG_DIR/claude.log" ]
}

@test "a plan takes the prompt from stdin" {
  run --separate-stderr piped 'Rework the score panel (ENG-812)' plan
  [ "$status" -eq 0 ]
  jq -e '.issue == "ENG-812" and .session == "lead-eng-812"' <<<"$(last_event)"
}

@test "a failed check is the last event, with the step it failed in" {
  run --separate-stderr bridge plan --base nonesuch 'Fix it'
  [ "$status" -eq 2 ]
  jq -e '.event == "error" and .error.code == "base_not_found" and .step == "mode" and .exit == 2
    and (has("worktree") | not)' <<<"$(last_event)"
  [ -z "$stderr" ]
}

@test "a missing dependency is reported without jq" {
  without jq
  run --separate-stderr bridge plan 'Fix it'
  [ "$status" -eq 2 ]
  [ "$output" = '{"event":"step","step":"dependencies"}
{"event":"error","error":{"code":"missing_dependency","message":"jq isn'"'"'t on PATH"},"exit":2,"step":"dependencies"}' ]
}

@test "a warning is an event, not a line on stderr" {
  both_configs
  run --separate-stderr bridge plan --grill 'Fix it'
  [ "$status" -eq 0 ]
  jq -e '.message | test("replaces the one in")' <<<"$(events warning)"
  [ -z "$stderr" ]
}

@test "--child nests the worktree under the worktree of the folder the bridge runs in" {
  mkdir -p "$ROOT/workspaces/feature-x"
  cd "$ROOT/workspaces/feature-x"
  run --separate-stderr bridge plan --project aviato-web --child 'Fix it'
  [ "$status" -eq 0 ]
  jq -e --arg root "$ROOT" '.project == "aviato-web"
    and (.commands[0] | index("--parent-worktree") as $i
      | .[$i + 1] == "id:r-pied-piper::" + $root + "/workspaces/feature-x")' <<<"$(last_event)"
}

# ---------------------------------------------------------------------------------------------
# run

@test "run reports all eight steps, then the result" {
  both_configs
  run --separate-stderr bridge run --proto 'Rework the score panel (ENG-812)'
  [ "$status" -eq 0 ]
  [ "$(jq -r 'select(.event == "step") | .step' <<<"$output" | tr '\n' ' ')" = \
    'dependencies project mode issue names worktree setup launch ' ]
  jq -e --arg root "$ROOT" --arg state "$XDG_STATE_HOME" '.event == "result"
    and .session == "proto-eng-812" and .branch == "eng-812-weissman-score-panel"
    and .worktree.path == $root + "/workspaces/eng-812-weissman-score-panel"
    and .terminal == "term_fake-1" and (has("dryRun") | not)
    and .promptFile == $state + "/orcatree/prompts/proto-eng-812.md"' <<<"$(last_event)"
  [ "$(cat "$XDG_STATE_HOME/orcatree/prompts/proto-eng-812.md")" = \
    '/prototype Rework the score panel (ENG-812)' ]
}

@test "the worktree is in the state as soon as it exists" {
  run --separate-stderr bridge run 'Fix it'
  jq -e '.state.worktree == null and .state.session == "lead-weissman-score-panel"' \
    <<<"$(events step | jq -c 'select(.step == "worktree")')"
  jq -e --arg root "$ROOT" '.state.worktree.path == $root + "/workspaces/weissman-score-panel"' \
    <<<"$(events step | jq -c 'select(.step == "setup")')"
}

@test "a failure after the worktree exists exits 1 and names the worktree" {
  FAKE_ORCA_FAIL='terminal create' run --separate-stderr bridge run 'Fix it'
  [ "$status" -eq 1 ]
  jq -e --arg root "$ROOT" '.event == "error" and .error.code == "launch_failed" and .step == "launch"
    and .exit == 1 and .worktree.path == $root + "/workspaces/weissman-score-panel"' <<<"$(last_event)"
}

@test "a failure after the worktree exists carries the command that starts Claude by hand" {
  FAKE_ORCA_FAIL='terminal create' run --separate-stderr bridge run --model opus 'Fix it'
  local file=$XDG_STATE_HOME/orcatree/prompts/lead-weissman-score-panel.md
  jq -e --arg command "cd $ROOT/workspaces/weissman-score-panel && claude --name lead-weissman-score-panel --model opus -- \"\$(cat $file)\"" \
    '.command == $command' <<<"$(last_event)"

  # Before the worktree exists there's nothing to start Claude in.
  run --separate-stderr bridge run --base nonesuch 'Fix it'
  jq -e 'has("command") | not' <<<"$(last_event)"
  FAKE_ORCA_FAIL='worktree create' run --separate-stderr bridge run 'Fix it'
  jq -e '.exit == 1 and (has("command") | not)' <<<"$(last_event)"
}

# unread_run <shell code to run first>: a run whose reader, head, exits after the first event,
# which closes the pipe the bridge is writing to.
unread_run() {
  bash -c "$1"' "$0" "$1" run "Fix it" </dev/null 2>/dev/null | head -n 1' \
    "${ORCATREE_TEST_BASH:-bash}" "$BRIDGE_BIN"
}

# ran_to_the_end: the run created the worktree, started Claude and left its prompt file.
ran_to_the_end() {
  [ -n "$(orca_calls 'worktree create')" ] && [ -n "$(orca_calls 'terminal create')" ] &&
    [ -f "$XDG_STATE_HOME/orcatree/prompts/lead-weissman-score-panel.md" ]
}

@test "a run finishes when nobody reads its events any more" {
  run unread_run ''
  [ "$output" = '{"event":"step","step":"dependencies"}' ]
  ran_to_the_end
}

@test "a run finishes unread when the PIPE signal was already ignored at the start" {
  # A shell passes an ignored signal on to what it starts, and bash can't trap one it got that
  # way. GitHub's macOS runners start the tests like this.
  run unread_run 'trap "" PIPE;'
  [ "$output" = '{"event":"step","step":"dependencies"}' ]
  ran_to_the_end
}

@test "a TERM signal stops a plan while haiku is naming the branch, and stops haiku too" {
  FAKE_CLAUDE_SLEEP=20 "${ORCATREE_TEST_BASH:-bash}" "$BRIDGE_BIN" plan 'Fix it' \
    </dev/null >"$ROOT/out" 2>/dev/null 3>&- &
  local pid=$! tries=0 status=0
  until grep -q '"step":"names"' "$ROOT/out" 2>/dev/null; do
    sleep 0.1
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || return 1
  done
  until [ -s "$FAKE_LOG_DIR/claude.log" ]; do sleep 0.1; done
  kill -TERM "$pid"
  wait "$pid" || status=$?
  [ "$status" -eq 2 ]
  jq -e '.event == "error" and .error.code == "stopped" and .step == "names"
    and (.error.message | test("before anything was created"))' <<<"$(tail -n 1 "$ROOT/out")"
  # The exit trap removed the run's temp dir and stopped haiku.
  [ -z "$(ls "$TMPDIR")" ]
  run ! kill -0 "$(cat "$FAKE_LOG_DIR/claude.pid")"
}

@test "a TERM signal after the worktree exists exits 1 and says where it is" {
  includes .mcp.json
  FAKE_ORCA_COPY=never ORCATREE_SETUP_TIMEOUT=30 "${ORCATREE_TEST_BASH:-bash}" "$BRIDGE_BIN" run \
    'Fix it' </dev/null >"$ROOT/out" 2>/dev/null 3>&- &
  local pid=$! tries=0 status=0
  until grep -q 'waiting for Orca to copy' "$ROOT/out" 2>/dev/null; do
    sleep 0.1
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || return 1
  done
  kill -TERM "$pid"
  wait "$pid" || status=$?
  [ "$status" -eq 1 ]
  jq -e --arg root "$ROOT" '.error.code == "stopped" and .step == "setup"
    and .worktree.path == $root + "/workspaces/weissman-score-panel"
    and (.error.message | test("To start Claude there yourself: cd "))' <<<"$(tail -n 1 "$ROOT/out")"
  [ -z "$(orca_calls 'terminal create')" ]
}
