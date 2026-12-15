## Naming rules for the `name` field

These rules apply to the `name` field of the SKILL.md frontmatter only. In the `description` field, concrete tool and service names are welcome.

Constraints on `name` from the Agent Skills documentation (claude.ai and the Skills API enforce them; follow them in Claude Code too, so the skill stays portable):

- At most 64 characters
- Lowercase letters, digits, and hyphens only
- `anthropic` and `claude` are reserved words and must not be used

Naming style: prefer the gerund form, optionally followed by an object. It tells at a glance which activity the skill performs.

Good:

- `processing-pdfs`
- `analyzing-spreadsheets`
- `reviewing-pull-requests`

Acceptable alternatives:

- Noun phrase: `pdf-processing`, `spreadsheet-analysis`
- Verb phrase: `process-pdfs`, `analyze-spreadsheets`

Avoid:

- Vague names: `helper`, `utils`, `tools`
- Over-generic names: `documents`, `data`, `files`
- Mixing styles (gerund, noun phrase, verb phrase) within one collection of skills

House rule (an example of a convention specific to one team): a skill that orchestrates several skills or subagents ends with `-workflow`, for example `deploy-workflow`.

## Claude Code extensions to the SKILL.md format

Claude Code follows the Agent Skills standard and extends it. When the skill targets Claude Code, you may use the extensions below. When it must also work on claude.ai or through the Skills API, stay with the standard frontmatter fields (`name`, `description`, `license`, `compatibility`, `metadata`, `allowed-tools`), because those paths may reject other keys.

Arguments, for a skill invoked as `/skill-name foo bar`:

- `$ARGUMENTS` expands to everything the user passed. `$ARGUMENTS[0]` or `$0` is the first argument, `$1` the second, and so on.
- `arguments` in the frontmatter names the positions (`arguments: [issue, branch]`), so the body can use `$issue` and `$branch`.
- `argument-hint` (for example `[issue-number]`) is shown in autocomplete.
- If arguments are passed but the body has no placeholder, Claude Code appends `ARGUMENTS: <value>` to the end of the skill.

Other frontmatter fields: `when_to_use`, `disable-model-invocation`, `user-invocable`, `disallowed-tools`, `model`, `effort`, `context` (`fork` runs the skill in a subagent) with `agent`, `background`, `hooks`, `paths`, `shell`.

Body features: `${CLAUDE_SKILL_DIR}` (the directory that contains the SKILL.md) and dynamic context injection (shell command output embedded in the prompt).

Details: https://code.claude.com/docs/en/skills
