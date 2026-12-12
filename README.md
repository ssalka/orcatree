# orcatree

`orcatree` takes one prompt and turns it into a new [Orca](https://github.com/stablyai/orca)
worktree with a Claude Code or Codex session already working on it. From there you carry on in Orca.

https://github.com/user-attachments/assets/e1e8f962-d1bd-44ab-9a53-69c20014dbba

```sh
orcatree --grill "Rework the Weissman score panel on the upload page (ENG-812)"
# → worktree + branch eng-812-weissman-score-panel in the project you're in
# → Claude session grill-eng-812, started with "/grill-me Rework the Weissman score panel …"
```

It finds the issue key in the prompt, links the worktree to it, and names the branch. When you
pick a mode, the session starts with that mode's skill. The CLI runs on the Bash 3.2 that ships
with macOS. You can also launch a session from the [macOS app](#the-app).

`orcatree` is unofficial and not affiliated with Stably, the makers of Orca.

## Install

You need Orca, Git, `jq`, [mikefarah's `yq`](https://github.com/mikefarah/yq) v4, and the CLI
for the agent you pick. Use `claude` for Anthropic or `codex` for OpenAI.

```sh
brew install jq yq
git clone https://github.com/ssalka/orcatree
orcatree/install.sh
```

`install.sh` symlinks `bin/orcatree` into `~/.local/bin`, and warns you when that folder isn't on
your PATH or a dependency is missing. If you move the clone, run `install.sh` again, because the
link points into it. A short alias helps too:

```sh
alias ot=orcatree
```

Tested with Orca 1.4.272 and Claude Code 2.1.332 on macOS.

## Usage

```
orcatree [options] "<prompt>"
<command> | orcatree [options]
orcatree [options] --issue <key>

  --project <name>   Orca project, matched exactly or by unique prefix
  --<mode>           a mode from your config or the repo's .orcatree.yaml (e.g. --grill)
  --skill <name>     start with a skill without defining a mode
  --issue <key>      use this issue key instead of the one found in the prompt. On its own,
                     it stands in for the prompt
  --branch <name>    use this branch name instead of naming it from the prompt
  --base <ref>       base ref for the worktree (Orca's repo default otherwise)
  --model <name>     fable, opus or sonnet for Claude (default opus). Use codex for Codex's
                     configured default, or codex:<model> to pick its model
  --effort <level>   effort for the session
  --image <file>     a PNG, JPEG, GIF or WebP image for the agent to see with the prompt. Repeat it
                     for more than one
  --bg               don't switch Orca to the new worktree
  --child            nest the worktree under the one you're in (top level otherwise)
  --dry-run          work out the project, mode, branch and session name, create nothing
  --json             print the result (or the error) as JSON
  -h, --help         usage, plus the modes available in the project you're in
  --version          print the version
```

When there's no prompt argument and stdin isn't a terminal, the prompt is read from stdin, so
`pbpaste | orcatree --grill` works. An argument always wins over stdin. Words after `--` are part
of the prompt even when they look like options. When you pass `--issue` without a prompt, the agent
is told "You have been assigned issue ENG-812", and the branch is named after the issue alone.

The run copies each image next to the session's prompt file. Codex receives those copies as
attachments. Claude receives their paths in the prompt and opens them with its Read tool, which
may ask before reading files outside the worktree.

```sh
orcatree --model codex "Rework the score panel (ENG-812)"
orcatree --model codex:gpt-6.2-sol --effort high "Rework the score panel (ENG-812)"
```

With the modes from [`examples/config.yaml`](examples/config.yaml):

```sh
# Interview yourself about a change before building it: /grill-me …, session grill-eng-812
orcatree --grill "Rework the Weissman score panel on the upload page (ENG-812)"

# Build a throwaway prototype: /prototype …, session proto-drag-to-reorder-nodes
orcatree --proto "Try drag-to-reorder for PiperNet's node list"

# Design work: /impeccable …, session impeccable-eng-901
orcatree --impeccable "Polish the empty states in the Pied Piper file browser (https://linear.app/pied-piper/issue/ENG-901/file-browser-empty-states)"

# No mode: the prompt goes in as it is, session lead-<key or slug>
orcatree --project aviato-web "Add a dark mode toggle to settings"

# A skill you haven't made a mode for
orcatree --skill brainstorming "Ways to cut the onboarding flow to one screen"

# See what would happen, without creating anything
orcatree --dry-run --grill "Rework the Weissman score panel (ENG-812)"
```

`orcatree` never asks for input, so an Orca plugin or another agent can call it.

## The app

`Orcatree.app` is the same tool in a window, for when you'd rather pick the options than type
them.

![The Orcatree window after a dry run](app/screenshot.png)

```sh
app/build.sh --open      # builds app/build/Orcatree.app, then opens it
```

You need Xcode or its command line tools to build it, and macOS 14 or later to run it. To keep
the app, move `app/build/Orcatree.app` to `/Applications`. It carries its own copy of the library,
so it keeps working when the clone moves. For the same reason, it has to be built again before it
picks up a change to the library.

**The left side is the request.** There's one control for each option of the command line, and
its tooltip names the flag.

| Control                            | On the command line                                         |
| ---------------------------------- | ----------------------------------------------------------- |
| project                            | `--project`. The window opens on the project you used last, then on `ORCATREE_DEFAULT_PROJECT` |
| mode keys                          | `--<mode>`, and `other` is `--skill`, for a skill you haven't made a mode for. A second click turns a key off, and with no key on, the prompt goes in as it is |
| prompt                             | The prompt. `paste` replaces it with the clipboard, like `pbpaste \| orcatree`, and `save draft` keeps it to run later (see [drafts](#drafts)). It can stay empty when the issue field names an issue. Images dropped or pasted on it are `--image` (see [images](#images)) |
| model, effort                      | The flags of the same names. Pick Claude under **Anthropic** or Codex under **OpenAI** |
| parent                             | `--child`, nested under the worktree you pick               |
| issue, branch, base                | The flags of the same names                                 |
| run in background                  | `--bg`                                                      |

**The right side is a screen with four pages.**

- **plan** shows the project, mode, issue, branch and session name. Each of the four things a run
  names has a colour, and the control that sets it carries the same colour. The issue is found
  while you type. Once the prompt has three words, the branch is named whenever you pause for a
  second: by haiku when Claude is picked, and by luna when Codex is. The empty branch field shows
  that name too. A dry run or run then uses that name instead of asking again. During a run, the
  names fill in as each step reports, and the eight lamps at the bottom are the eight steps of
  [a run](#what-a-run-does).
- **json** is what `--json` prints for the last dry run or run.
- **cli** is the same request as an `orcatree` command. After a dry run it also lists the `orca`
  calls a run would make.
- **prompts** lists your [drafts](#drafts), and under them the prompt files that earlier runs
  left behind. When you pick an earlier run, its prompt, its mode and its images go back in the
  editor, and each of those rows can copy the command that restarts its session. When no mode
  starts the prompt's skill, `other` takes it.

`dry run` (⌘D) is `--dry-run`, and `run` (⌘↩) creates the worktree and starts the selected agent. While
either is going, `stop` (⌘.) ends it between two steps, and the screen then says whether a
worktree already exists. When a run fails, the screen shows the error, and the control the error
is about gets a red outline. When it fails after the worktree was created, the screen also offers
the command that starts the agent there by hand. Quitting the app doesn't stop a run that's going:
it finishes on its own.

Once a run has started the agent, the controls start over for the next prompt, and only the project
stays. The screen keeps the run's result until you change something.

Settings (⌘,) has the [environment variables](#environment), where each tool was found, and the
modes of the selected project with the file each one comes from, which is what `--help` lists.

An app opened from Finder doesn't get your shell's PATH. So when it starts, the app asks your
login shell for its environment. That's how it finds Orca, the agent CLI, and the other tools. It's
why a variable you export in your shell profile applies in the app as well. A value set in
Settings wins over the shell's.

### Images

To attach a screenshot or another image, drop it on the prompt or paste it into the text.
The images sit in a row along the bottom of the prompt, and a run passes each one as `--image`.
Dragging or pasting anything else, such as text, works the way it did before. When the prompt
runs long enough to reach the row, the text fades out above it, which says there's more to
scroll to. The `×` that shows when the pointer is over an image takes it off the prompt.

As each image goes in, the app copies it to `~/.local/state/orcatree/images`, converting a HEIC
photo or a TIFF to PNG on the way. That's because some images don't last: a screenshot's
thumbnail is a file that's deleted once you've dragged it. The run then makes copies of its own,
next to its prompt file, and the app deletes the ones it made. An image is also deleted when you
take it off the prompt or `clear` it, unless a draft still has it.

### Drafts

When a prompt isn't ready to run, `save draft` (⌘S) keeps it on the prompts page with every
option you set for it, and the controls start over as they would after a run. When you pick the
draft later, the prompt and all of those options come back, and the editor is marked `draft`.
Saving it again then updates that draft rather than adding another, and `clear` lets go of it
without changing it.

Once a run from a draft has started Claude, the draft is deleted, because the run's prompt file
has the prompt now. A dry run or a failed run keeps it. To delete one yourself, use the `delete`
key that shows when the pointer is over it, and the draft goes to the Trash. Each draft is a JSON
file in `~/.local/state/orcatree/drafts`. Its images aren't in the file, so they don't go to the
Trash with it. They stay in the app's image folder for 30 days instead, which is how long Finder
keeps a file in the Trash when it empties the Trash on its own. If you put the draft back within
that time, it still has its images. After that, they show as missing, and a run would stop on
them until you take them off.

## What a run does

Everything that can be checked is checked before anything is created. So when a run fails one of
those checks, it leaves nothing behind.

1. **Dependencies and Orca.** When `orca status` says the runtime isn't reachable, `orca open`
   starts Orca and waits for it. If the `orca` command itself fails to run, the run stops and
   shows orca's error instead, since starting Orca wouldn't fix it.
2. **Project.** `--project` comes first. After that it's the folder you're in: an Orca worktree,
   or a project's main checkout. When you're outside every registered repo,
   `ORCATREE_DEFAULT_PROJECT` applies. Otherwise the run stops and lists the projects.
3. **Mode.** Modes come from your config and from the project's `.orcatree.yaml` (see
   [Config](#config)). Only one mode can start a run, counting `--skill`. For Claude, the mode
   becomes a slash command and the skill has to exist in
   `~/.claude/skills`, `~/.claude/commands`, the repo's `.claude/skills` or `.claude/commands`, or
   in an installed plugin for a `plugin:skill` name. For Codex, the mode becomes a `$skill`
   mention, which Codex resolves using its own skill configuration.
4. **Issue.** The first issue reference in the prompt is linked to the worktree, unless `--issue`
   gives one:
   - A Linear URL or a bare key such as `ENG-812` gives the issue key, and is linked with
     `--linear-issue`. Tokens like `UTF-8`, `ISO-8601`, `SHA-256`, `RFC-…`, `CVE-…` and `GPT-…`
     don't count as keys.
   - A GitHub, GitLab or Jira issue or PR URL is linked with `--reference`, but doesn't name
     anything.
5. **Names.** See [Naming](#naming).
6. **Worktree.** `orca worktree create` makes the worktree. It's top level unless you pass
   `--child`, and Orca switches to it unless you pass `--bg`. The branch is read back from Orca's
   reply, because Orca adds a numeric suffix when the name is taken.
7. **Setup.** Orca copies the files listed in `.worktreeinclude` after the worktree is created,
   and a session that starts before then can miss them. So `orcatree`
   waits until each of those files is in the new worktree. Like Orca, it only counts literal paths
   that exist in the main checkout and are gitignored there, skipping globs and negations. When
   the files still aren't there after 60s, the run stops and prints the command to start the agent
   by hand.
8. **Launch.** The selected agent starts in a new Orca terminal in the worktree. For Claude,
   orcatree sets the session name and defaults to opus.

   ```sh
   claude --name grill-eng-812 --model opus -- "$(cat ~/.local/state/orcatree/prompts/grill-eng-812.md)"
   ```

   The prompt file is `/<skill> <prompt>` with a mode. Because Claude reads the prompt from that
   file, the prompt arrives as one argument however long it is, the slash command always runs,
   and quotes in the prompt need no escaping. With `--image`, the images are copied into a folder
   named after the session, next to its prompt file, and Claude's prompt file lists them after the
   prompt:

   ```
   /grill-me Rework the Weissman score panel on the upload page (ENG-812)

   Attached images:
   /Users/richard/.local/state/orcatree/prompts/grill-eng-812/1.png
   ```

   For Codex, orcatree uses the session name as the Orca terminal title and starts the
   interactive CLI. Codex gets the image copies as `--image` attachments, so its prompt file
   doesn't list them.

   The prompt file, the images and the launch command stay after the run, so you can start the
   session again with the same prompt, model and effort. The launch command is in a file named
   `launch-command` in the session's folder.

Finally it prints the worktree path, branch, session name and terminal handle.

## Naming

**Branches** are the lowercased issue key plus a slug, such as `eng-812-weissman-score-panel`.
A small model names the slug from the prompt: haiku for Claude runs, and luna (`gpt-6-luna`) for
Codex runs. Without a key, the slug is the whole name. The slug has to be 2–5 lowercase words
joined by hyphens and at most 40 characters. When the model's reply isn't one, or the call fails
or takes more than 30s, the run stops rather than repairing the reply. `--branch` skips naming.
So does `--issue` without a prompt, because the model would have nothing to go on, and the branch
is then the lowercased key alone: `eng-812`.

The worktree already shows which project it's in, so the model is told the project's name and
asked to leave it out of the slug. When it includes the project name or the issue key anyway, it's
removed from the slug. The one exception is when removing it would leave fewer than 2 words.

Haiku runs in an empty temp dir with `--setting-sources ''`, `--strict-mcp-config`, no tools, no
slash commands and no session persistence, so it's quick and doesn't touch your setup or session
history. It doesn't use `--bare`, because `--bare` never reads OAuth or the keychain, and so it
would break subscription logins.

Luna runs in the same kind of temp dir through `codex exec`, at low effort and in a read-only
sandbox, with `--ephemeral`, `--ignore-user-config` and `--ignore-rules`. So it's quick, it
doesn't load your MCP servers or the rest of your `config.toml`, and it leaves no session behind.
Codex has no flag for a system prompt, so the naming instructions go in as
`developer_instructions`.

**Sessions** are named `<prefix>-<key>` when there's an issue key and `<prefix>-<slug>` when there
isn't. The prefix comes from the mode, and it's `lead` when there's no mode. With `--skill` it's the
skill's name. Names are cut to 40 characters at a word. When the name is taken, `-2`, `-3` and so
on are tried. A running Claude session takes its name, and so does an earlier run's prompt file
or image folder: that session can still be resumed, and a new run would otherwise replace what it
was given. As a run starts to create things, it creates its prompt file, so a second run started
a moment later doesn't pick the same name. Session files left behind by sessions that have exited
don't count. Claude would otherwise add its own random suffix (`manager-lucky-dragonfly`), and
numbered names are easier to type when one session messages another.

## Config

Your config is `~/.config/orcatree/config.yaml` (it follows `XDG_CONFIG_HOME`). A repo can have a
`.orcatree.yaml` at its root. Both use one schema:

```yaml
modes:
  grill: # the flag: --grill
    skill: grill-me # starts the prompt with /grill-me
    prefix: grill # session name prefix; defaults to the mode name
```

- **Mode names and prefixes** are lowercase letters, digits and hyphens. A mode name can't shadow
  a built-in flag (`project`, `skill`, `branch` and so on).
- **`skill`** is a skill or command name without the slash, or `plugin:skill`.
- **Unknown keys** are an error, so a typo doesn't go unnoticed.
- **There are no built-in modes.** [`examples/config.yaml`](examples/config.yaml) has the author's,
  which make a good start.
- **The repo's file is read from the project's main checkout**, so the mode is known before the
  worktree exists. When both files define a mode, the repo's wins, and a warning names it when you
  use that mode.
- **`.orcatree.yaml` is meant to be committed**, so the people working on a repo share its modes.
  If you want yours to stay local, add it to `.git/info/exclude`.

`orcatree --help` lists the modes available where you are, and where each one comes from.

### Environment

| Variable                      | Effect                                                             |
| ----------------------------- | ------------------------------------------------------------------ |
| `ORCATREE_DEFAULT_PROJECT`    | The project to use when you're outside every registered repo       |
| `ORCATREE_NAMING_MODEL`       | The model that names branches for Claude runs (default `haiku`)    |
| `ORCATREE_CODEX_NAMING_MODEL` | The model that names branches for Codex runs (default `gpt-6-luna`) |
| `ORCATREE_NAMING_TIMEOUT`     | Seconds to wait for the branch name (default 30)                   |
| `ORCATREE_SETUP_TIMEOUT`      | Seconds to wait for the `.worktreeinclude` files (default 60)      |
| `XDG_CONFIG_HOME`             | Where your config lives (default `~/.config`)                      |
| `XDG_STATE_HOME`              | Where prompt files, drafts and the app's images go, under `orcatree` (`~/.local/state`) |
| `CLAUDE_CONFIG_DIR`           | Where your skills, commands, plugins and sessions are (`~/.claude`) |

## `--json` and exit codes

```json
{
  "project": "pied-piper",
  "mode": "grill",
  "skill": "grill-me",
  "model": "opus",
  "issue": "ENG-812",
  "branch": "eng-812-weissman-score-panel",
  "session": "grill-eng-812",
  "worktree": { "id": "<repoId>::<path>", "path": "/…/eng-812-weissman-score-panel" },
  "terminal": "<handle>",
  "promptFile": "/…/orcatree/prompts/grill-eng-812.md",
  "images": ["/…/orcatree/prompts/grill-eng-812/1.png"]
}
```

`images` holds the copies that `--image` made, and it's empty without `--image`.

With `--dry-run`, `worktree` and `terminal` are null, and `dryRun: true` and `commands` (the
`orca` calls it would make, as argument arrays) are added. `--help --json` prints the modes
available where you are.

On failure, `{"error": {"code": "<snake_case>", "message": "…"}}` goes to stdout. When the
failure came after the worktree was created, `worktree` is included too.

- `0`: success, including `--dry-run`.
- `2`: a usage or validation error. Nothing was created.
- `1`: a failure after Orca was asked to create something. The output says what exists.

## Without Orca

If you don't use Orca, [Worktrunk](https://github.com/max-sixty/worktrunk) covers the worktree
and Claude part with an alias: `alias wsc='wt switch --create -x claude'`, then
`wsc weissman-score -- 'Fix ENG-812'`. You name the branch yourself, though, and there's no issue
linking, session naming or modes. `orcatree` is for when Orca manages your worktrees, terminals
and agent status.

## Development

`lib/orcatree.sh` is the library: everything a run does, as functions. Two thin front ends source
it. `bin/orcatree` is the command line, which reads the arguments and prints.
`libexec/orcatree-bridge` takes the same arguments, but it reports as line-delimited JSON, with an
event for each step of a run. It's there for a program to run, and its header lists the commands
and events.

```sh
bats test                                  # the tests, with your default bash
ORCATREE_TEST_BASH=/bin/bash bats test     # under macOS's bash 3.2
shellcheck -x bin/orcatree libexec/orcatree-bridge install.sh app/build.sh test/fakes/* test/helpers.bash test/*.bats
```

The tests put fake `orca`, `claude` and `codex` commands (`test/fakes`) first on PATH. Those answer from
`test/fixtures` and log every call. `HOME`, `XDG_*` and `CLAUDE_CONFIG_DIR` point into a temp dir,
so the tests never touch the real Orca or agents. CI runs ShellCheck, then the tests under bash 5
on Linux and under `/bin/bash` 3.2 on macOS, because ShellCheck can't catch bash 4 features.

The app is a Swift package in `app/`, and it decides nothing about a run itself. `OrcatreeKit`
starts the bridge and decodes its events, and `OrcatreeUI` is the window's state and views.

```sh
swift test --package-path app                  # against the same fakes as the bats tests
swift run --package-path app Snapshots out     # draws each state of the window into out/
```

`Snapshots` draws the window from made-up states, in both appearances, without showing it and
without Orca. That's the quick way to see what a change to a view did, and it's where the
screenshot above comes from.

## Contributing

Issues and PRs are welcome. It's a personal tool, so replies are best-effort.

## License

[MIT](LICENSE)
