#!/bin/bash
# cc-skill-context-injector
#
# Hook dispatcher: when a skill is invoked, append the contents of
#   <user dir>/cc-skill-context-injector/context/<skill>.md   (user dir: ~/.claude)
#   <project>/.claude/cc-skill-context-injector/context/<skill>.md
# to the model's context as additionalContext. The skill's own SKILL.md is not touched.
#
# Handled events:
#   - UserPromptExpansion: the user typed /<skill> directly
#   - PreToolUse (matcher: Skill): the model called the Skill tool
#
# Constraints worth knowing before editing:
#   - /bin/bash on macOS is 3.2. Do not use bash 4+ features here. Avoid pattern
#     substitution on large strings (${var//pat/}): it is super-quadratic in 3.2 and a 4 KB
#     context file already exceeds the hook timeout. Use [[ == glob ]] tests instead.
#   - A hook that exits with status 2 BLOCKS the action that triggered it (for PreToolUse,
#     the Skill call itself). This hook is advisory, so every internal failure must end as a
#     non-blocking status (1), never 2. Tools we call may exit 2 on input or system errors
#     (jq's exit codes differ between versions), hence the ERR trap.
#   - Project-level context files come from a repository that may not be trusted, and a
#     repository can ship symlinks. Never follow a symlink out of the project directory.
set -Eeuo pipefail
trap 'exit 1' ERR
unset CDPATH

# Claude Code caps each hook output string at 10,000 characters. Above that it keeps only a
# ~2,000 character preview and does not tell the model to read the rest.
LIMIT=10000

# Where context files live, relative to a ".claude" directory. Named after the plugin so that
# it cannot collide with directories Claude Code itself adds under .claude/ and so that a
# reader can tell which tool owns it.
CONTEXT_SUBDIR="cc-skill-context-injector/context"

if ! command -v jq >/dev/null 2>&1; then
  echo "cc-skill-context-injector: jq is required but was not found in PATH" >&2
  exit 1
fi

INPUT=$(cat)
EVENT=$(jq -r '.hook_event_name // empty' <<<"$INPUT")

case "$EVENT" in
  UserPromptExpansion)
    SKILL=$(jq -r '.command_name // empty' <<<"$INPUT")
    ;;
  PreToolUse)
    SKILL=$(jq -r '.tool_input.skill // empty' <<<"$INPUT")
    ;;
  *)
    exit 0
    ;;
esac

# Tolerate "/name". Skills provided by plugins are named "<plugin>:<skill>"; context files
# are keyed by the bare skill name only, so telling same-named skills of different
# namespaces apart is unsupported.
SKILL="${SKILL#/}"
SKILL="${SKILL##*:}"

# The name becomes a file name. Allow only plain names so that "../" and friends cannot
# escape the context directories.
NAME_RE='^[A-Za-z0-9][A-Za-z0-9._-]*$'
[[ "$SKILL" =~ $NAME_RE ]] || exit 0

USER_DIR=""
if [[ -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
  USER_DIR="$CLAUDE_CONFIG_DIR/$CONTEXT_SUBDIR"
elif [[ -n "${HOME:-}" ]]; then
  USER_DIR="$HOME/.claude/$CONTEXT_SUBDIR"
fi

PROJECT_ROOT="${CLAUDE_PROJECT_DIR:-}"
if [[ -z "$PROJECT_ROOT" ]]; then
  PROJECT_ROOT=$(jq -r '.cwd // empty' <<<"$INPUT")
fi
PROJECT_DIR=""
if [[ -n "$PROJECT_ROOT" ]]; then
  PROJECT_DIR="$PROJECT_ROOT/.claude/$CONTEXT_SUBDIR"
fi

# User-level text first, project-level text last (the more specific one wins by position).
CONTEXT=""
SEEN=""
for scope in user project; do
  if [[ "$scope" == "user" ]]; then dir="$USER_DIR"; else dir="$PROJECT_DIR"; fi
  [[ -n "$dir" ]] || continue
  file="$dir/$SKILL.md"
  [[ -f "$file" ]] || continue

  if [[ "$scope" == "project" ]]; then
    # The user's own directory may use symlinks (dotfiles setups). A repository's may not:
    # it could point at ~/.ssh or ~/.aws and pull secrets into the model's context.
    [[ ! -L "$file" ]] || continue
    real_root=$(cd -P "$PROJECT_ROOT" 2>/dev/null && pwd -P) || continue
    real_dir=$(cd -P "$dir" 2>/dev/null && pwd -P) || continue
    [[ "$real_dir" == "$real_root/.claude/$CONTEXT_SUBDIR" ]] || continue
  fi

  # When the project root is the home directory both lookups resolve to one file.
  if [[ -n "$SEEN" && "$file" -ef "$SEEN" ]]; then
    continue
  fi
  SEEN="$file"

  content=$(cat "$file" 2>/dev/null) || {
    echo "cc-skill-context-injector: cannot read $file" >&2
    continue
  }
  [[ "$content" == *[![:space:]]* ]] || continue
  CONTEXT="${CONTEXT:+$CONTEXT$'\n\n'}$content"
done

[[ -n "$CONTEXT" ]] || exit 0

# The text goes in on stdin, not through --arg, so that argv size limits never apply.
# jq counts characters (not bytes), which is what the Claude Code limit counts.
printf '%s' "$CONTEXT" | jq -Rs --arg event "$EVENT" --arg skill "$SKILL" --argjson limit "$LIMIT" '
  {hookSpecificOutput: {hookEventName: $event, additionalContext: .}}
  + (if length > $limit
     then {systemMessage: ("cc-skill-context-injector: the context for \"" + $skill + "\" is "
                           + (length | tostring) + " characters, over the " + ($limit | tostring)
                           + " character limit Claude Code applies to hook output. Claude gets only a short preview of it.")}
     else {} end)'
