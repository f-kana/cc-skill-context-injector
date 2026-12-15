#!/bin/bash
# Test suite for scripts/cc-skill-context-injector.sh.
# Plain bash (3.2 compatible) plus jq. No other dependencies.
# Usage: tests/run.sh
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$ROOT/scripts/cc-skill-context-injector.sh"
T="$(mktemp -d)"
trap 'chmod -R u+rwX "$T" 2>/dev/null; rm -rf "$T"' EXIT

CTXSUB="cc-skill-context-injector/context"
PROJ="$T/proj"
HOMEDIR="$T/home"
PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); printf '  ok   %s\n' "$1"; }
ng() {
  FAIL=$((FAIL + 1))
  printf '  FAIL %s\n' "$1"
  if [[ $# -gt 1 ]]; then printf '       %s\n' "$2"; fi
}

reset() {
  rm -rf "$PROJ" "$HOMEDIR"
  mkdir -p "$PROJ/.claude/$CTXSUB" "$HOMEDIR/.claude/$CTXSUB"
}
put_project() { printf '%s' "$2" >"$PROJ/.claude/$CTXSUB/$1.md"; }
put_user() { printf '%s' "$2" >"$HOMEDIR/.claude/$CTXSUB/$1.md"; }
rep() { head -c "$1" /dev/zero | tr '\0' "$2"; }

# Hook inputs as Claude Code sends them.
pre() { jq -nc --arg s "$1" '{hook_event_name: "PreToolUse", tool_name: "Skill", tool_input: {skill: $s}}'; }
upe() { jq -nc --arg s "$1" '{hook_event_name: "UserPromptExpansion", expansion_type: "slash_command", command_name: $s, command_args: ""}'; }

# run_hook <stdin> [VAR=value ...]  ->  sets OUT, ERR, CODE
run_hook() {
  local input="$1"
  shift
  OUT=$(printf '%s' "$input" | env -u CLAUDE_CONFIG_DIR HOME="$HOMEDIR" CLAUDE_PROJECT_DIR="$PROJ" "$@" "$HOOK" 2>"$T/stderr")
  CODE=$?
  ERR=$(cat "$T/stderr")
}

ctx() { printf '%s' "$OUT" | jq -j '.hookSpecificOutput.additionalContext'; }
evt() { printf '%s' "$OUT" | jq -r '.hookSpecificOutput.hookEventName'; }
ctxlen() { printf '%s' "$OUT" | jq -r '.hookSpecificOutput.additionalContext | length'; }
sysmsg() { printf '%s' "$OUT" | jq -r '.systemMessage // empty'; }

assert_eq() {
  if [[ "$2" == "$3" ]]; then ok "$1"; else ng "$1" "expected [$2] got [$3]"; fi
}
assert_silent() {
  if [[ -z "$OUT" && "$CODE" -eq 0 ]]; then ok "$1"; else ng "$1" "exit=$CODE out=[$OUT] err=[$ERR]"; fi
}

echo "injection"
reset
put_project foo "PROJECT-FOO"
run_hook "$(pre foo)"
assert_eq "PreToolUse: project context is injected" "PROJECT-FOO" "$(ctx)"
assert_eq "PreToolUse: hookEventName is echoed back" "PreToolUse" "$(evt)"
assert_eq "PreToolUse: exit code is 0" "0" "$CODE"

run_hook "$(upe foo)"
assert_eq "UserPromptExpansion: project context is injected" "PROJECT-FOO" "$(ctx)"
assert_eq "UserPromptExpansion: hookEventName is echoed back" "UserPromptExpansion" "$(evt)"

reset
put_user foo "USER-FOO"
run_hook "$(pre foo)"
assert_eq "user-level context is injected" "USER-FOO" "$(ctx)"

reset
put_user foo "USER-TEXT"
put_project foo "PROJECT-TEXT"
run_hook "$(pre foo)"
assert_eq "user text comes first, project text last" $'USER-TEXT\n\nPROJECT-TEXT' "$(ctx)"

reset
put_user foo "ONLY-ONCE"
run_hook "$(pre foo)" CLAUDE_PROJECT_DIR="$HOMEDIR"
assert_eq "same file reached via user and project is injected once" "ONLY-ONCE" "$(ctx)"

reset
mkdir -p "$T/cfg/$CTXSUB"
printf '%s' "FROM-CONFIG-DIR" >"$T/cfg/$CTXSUB/foo.md"
put_user foo "FROM-HOME"
run_hook "$(pre foo)" CLAUDE_CONFIG_DIR="$T/cfg"
assert_eq "CLAUDE_CONFIG_DIR replaces ~/.claude" "FROM-CONFIG-DIR" "$(ctx)"

reset
put_project foo "FROM-CWD"
run_hook "$(jq -nc --arg c "$PROJ" '{hook_event_name: "PreToolUse", cwd: $c, tool_input: {skill: "foo"}}')" CLAUDE_PROJECT_DIR=
assert_eq "falls back to cwd from the hook input" "FROM-CWD" "$(ctx)"

reset
SPECIAL=$'日本語 "quoted" \\backslash $HOME `tick` \t tab\nsecond line'
put_project foo "$SPECIAL"
run_hook "$(pre foo)"
assert_eq "special characters survive the round trip" "$SPECIAL" "$(ctx)"

reset
put_project foo "NO-HOME"
run_hook "$(pre foo)" HOME=
assert_eq "an empty HOME does not stop project context" "NO-HOME" "$(ctx)"

echo "names"
reset
put_project foo "BARE-FOO"
run_hook "$(pre some-plugin:foo)"
assert_eq "plugin:skill is looked up by the bare name (Skill tool)" "BARE-FOO" "$(ctx)"
run_hook "$(upe some-plugin:foo)"
assert_eq "plugin:skill is looked up by the bare name (slash command)" "BARE-FOO" "$(ctx)"
run_hook "$(pre a:b:foo)"
assert_eq "only the last namespace segment is used" "BARE-FOO" "$(ctx)"
run_hook "$(pre /foo)"
assert_eq "a leading slash is tolerated" "BARE-FOO" "$(ctx)"

echo "nothing to inject"
reset
run_hook "$(pre foo)"
assert_silent "no context file"
put_project foo $' \n\t\n'
run_hook "$(pre foo)"
assert_silent "blank context file"
put_project foo "X"
run_hook '{"hook_event_name":"SessionStart"}'
assert_silent "unrelated event"
run_hook "$(pre '')"
assert_silent "empty skill name"
run_hook "$(pre 'foo:')"
assert_silent "namespace with empty skill name"

echo "unsafe names (each case has a real file that a weaker check would read)"
reset
printf '%s' "LEAK" >"$PROJ/secret.md"
run_hook "$(pre '../../secret')"
assert_silent "parent traversal is rejected"
run_hook "$(pre 'ns:../../secret')"
assert_silent "parent traversal after a namespace is rejected"
run_hook "$(pre '/etc/passwd')"
assert_silent "absolute path is rejected"
printf '%s' "DOT" >"$PROJ/.claude/$CTXSUB/.hidden.md"
run_hook "$(pre '.hidden')"
assert_silent "leading dot is rejected"
mkdir -p "$PROJ/.claude/$CTXSUB/sub"
printf '%s' "SUB" >"$PROJ/.claude/$CTXSUB/sub/x.md"
run_hook "$(pre 'sub/x')"
assert_silent "a slash in the name is rejected"
mkdir "$PROJ/.claude/$CTXSUB/dirskill.md"
run_hook "$(pre 'dirskill')"
assert_silent "a directory named <skill>.md is not read"
assert_eq "a directory named <skill>.md is skipped without a complaint" "" "$ERR"

echo "symlinks"
reset
printf '%s' "OUTSIDE-SECRET" >"$T/outside.md"
ln -s "$T/outside.md" "$PROJ/.claude/$CTXSUB/foo.md"
run_hook "$(pre foo)"
assert_silent "project: a symlinked context file is ignored"

reset
mkdir -p "$T/elsewhere"
printf '%s' "OUTSIDE-DIR" >"$T/elsewhere/foo.md"
rm -rf "$PROJ/.claude/$CTXSUB"
ln -s "$T/elsewhere" "$PROJ/.claude/$CTXSUB"
run_hook "$(pre foo)"
assert_silent "project: a symlinked context directory is ignored"

reset
mkdir -p "$T/pluginns/context"
printf '%s' "OUTSIDE-PLUGINNS" >"$T/pluginns/context/foo.md"
rm -rf "$PROJ/.claude/cc-skill-context-injector"
ln -s "$T/pluginns" "$PROJ/.claude/cc-skill-context-injector"
run_hook "$(pre foo)"
assert_silent "project: a symlinked cc-skill-context-injector directory is ignored"

reset
mkdir -p "$T/dotclaude/$CTXSUB"
printf '%s' "OUTSIDE-DOTCLAUDE" >"$T/dotclaude/$CTXSUB/foo.md"
rm -rf "$PROJ/.claude"
ln -s "$T/dotclaude" "$PROJ/.claude"
run_hook "$(pre foo)"
assert_silent "project: a symlinked .claude directory is ignored"

reset
mkdir -p "$T/dotfiles"
printf '%s' "FROM-DOTFILES" >"$T/dotfiles/foo.md"
ln -s "$T/dotfiles/foo.md" "$HOMEDIR/.claude/$CTXSUB/foo.md"
run_hook "$(pre foo)"
assert_eq "user: a symlinked context file is followed (dotfiles setups)" "FROM-DOTFILES" "$(ctx)"

echo "size"
reset
put_project foo "$(rep 9000 a)"
start=$SECONDS
run_hook "$(pre foo)"
elapsed=$((SECONDS - start))
assert_eq "9000-char context is injected intact" "9000" "$(ctxlen)"
if [[ "$elapsed" -lt 5 ]]; then ok "9000-char context is handled quickly (${elapsed}s)"; else ng "9000-char context took ${elapsed}s; the hook timeout is 10s"; fi
assert_eq "no warning at or below the limit" "" "$(sysmsg)"

reset
put_project foo "$(rep 20000 a)"
start=$SECONDS
run_hook "$(pre foo)"
elapsed=$((SECONDS - start))
assert_eq "20000-char context is still passed through unchanged" "20000" "$(ctxlen)"
if [[ "$elapsed" -lt 5 ]]; then ok "20000-char context is handled quickly (${elapsed}s)"; else ng "20000-char context took ${elapsed}s"; fi
if [[ "$(sysmsg)" == *20000* && "$(sysmsg)" == *10000* ]]; then ok "over the limit: the user is warned with both numbers"; else ng "over the limit: the user is warned" "systemMessage=[$(sysmsg)]"; fi

reset
JA=$(printf 'あ%.0s' $(seq 1 4000))
put_project foo "$JA"
run_hook "$(pre foo)"
assert_eq "the limit counts characters, not bytes (4000 chars, 12000 bytes)" "" "$(sysmsg)"
assert_eq "multibyte context is injected intact" "$JA" "$(ctx)"

reset
put_user foo "$(rep 6000 u)"
put_project foo "$(rep 6000 p)"
run_hook "$(pre foo)"
if [[ "$(sysmsg)" == *12002* ]]; then ok "the limit applies to the combined user+project text"; else ng "combined text over the limit" "systemMessage=[$(sysmsg)]"; fi

echo "unreadable files"
reset
if [[ "$(id -u)" -eq 0 ]]; then
  ok "skipped (running as root, chmod 000 does not restrict root)"
else
  put_user foo "USER-UNREADABLE"
  put_project foo "PROJECT-OK"
  chmod 000 "$HOMEDIR/.claude/$CTXSUB/foo.md"
  run_hook "$(pre foo)"
  assert_eq "an unreadable user file does not block the project file" "PROJECT-OK" "$(ctx)"
  chmod 644 "$HOMEDIR/.claude/$CTXSUB/foo.md"
fi

echo "failure handling"
reset
run_hook 'this is not json'
assert_eq "malformed JSON is a non-blocking error (exit 1)" "1" "$CODE"
run_hook ''
assert_silent "empty stdin"

# A hook exiting 2 blocks the Skill call. Whatever status a tool fails with, we must end at 1.
mkdir -p "$T/fakebin"
printf '#!/bin/bash\nexit 2\n' >"$T/fakebin/jq"
chmod +x "$T/fakebin/jq"
run_hook "$(pre foo)" PATH="$T/fakebin:$PATH"
assert_eq "a tool failing with status 2 is reported as 1, never 2" "1" "$CODE"

# jq missing while the rest of the system is present.
mkdir -p "$T/nojq"
ln -sf "$(command -v cat)" "$T/nojq/cat"
OUT=$(printf '{}' | env -i PATH="$T/nojq" "$HOOK" 2>"$T/stderr")
CODE=$?
ERR=$(cat "$T/stderr")
assert_eq "missing jq exits 1 (non-blocking)" "1" "$CODE"
if [[ "$ERR" == *jq* ]]; then ok "missing jq is explained on stderr"; else ng "missing jq is explained on stderr" "stderr=[$ERR]"; fi

echo "repository files"
jq -e . "$ROOT/hooks/hooks.json" >/dev/null 2>&1 && ok "hooks/hooks.json is valid JSON" || ng "hooks/hooks.json is valid JSON"
for event in PreToolUse UserPromptExpansion; do
  cmd=$(jq -r --arg e "$event" '.hooks[$e][0].hooks[0].command' "$ROOT/hooks/hooks.json")
  resolved=$(printf '%s' "$cmd" | sed "s|\${CLAUDE_PLUGIN_ROOT}|$ROOT|")
  if [[ -x "$resolved" ]]; then ok "$event hook points at an executable file"; else ng "$event hook points at an executable file" "command=[$cmd]"; fi
done
if grep -q '(README.ja.md)' "$ROOT/README.md" && [[ -f "$ROOT/README.ja.md" ]]; then ok "README.md links to an existing README.ja.md"; else ng "README.md links to an existing README.ja.md"; fi
if grep -q '(README.md)' "$ROOT/README.ja.md"; then ok "README.ja.md links back to README.md"; else ng "README.ja.md links back to README.md"; fi
plugin_name=$(jq -r '.name' "$ROOT/.claude-plugin/plugin.json")
entry_name=$(jq -r '.plugins[0].name' "$ROOT/.claude-plugin/marketplace.json")
assert_eq "marketplace entry name matches plugin.json name" "$plugin_name" "$entry_name"

echo
echo "passed: $PASS, failed: $FAIL"
[[ "$FAIL" -eq 0 ]]
