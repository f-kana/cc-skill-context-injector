English | [日本語](README.ja.md)

# cc-skill-context-injector

A plugin that lets you append instructions (Context) for the AI to an agent SKILL without modifying its SKILL.md (Inject).

The Japanese README ([README.ja.md](README.ja.md)) is the source of truth, and this English version is a translation of it. If the two differ, follow the Japanese one.

## The problem this plugin solves

There are many situations in which you want to tweak a SKILL.md that you obtained and installed from elsewhere.
(For example, Anthropic's official Skill Creator does not say how SKILLs should be named, and you want to add that.)
But once the original SKILL.md is updated, your local edit and the upstream change diverge, and following upstream while keeping your edit becomes hard.

Also, if you manage external SKILLs with a tool such as Agent Package Manager (APM), once you edit an APM-installed SKILL locally, pulling in upstream updates through APM fails from then on.

On the other hand, forking a whole Git repository just for a small tweak is a hassle, too.

## What this plugin provides

`cc-skill-context-injector` appends extra prompt text (Context) to a SKILL without modifying the externally sourced SKILL.md.
For example, for Skill Creator, create `.claude/cc-skill-context-injector/context/skill-creator.md`, and the contents of `skill-creator.md` are appended every time Skill Creator is triggered.

This lets you append any instruction to an externally sourced SKILL without touching its SKILL.md, so you keep both the customization and the maintainability of the SKILL.

## Requirements

- Supported OS: macOS
  - Linux and Windows (Command Prompt, PowerShell, WSL) are untested.
- Dependency: jq
  - Recent macOS releases ship `/usr/bin/jq` by default. If yours does not, install it separately.
- Tested with Claude Code: 2.1.347

## Install

```sh
claude plugin marketplace add f-kana/cc-skill-context-injector
claude plugin install cc-skill-context-injector@cc-skill-context-injector
```

## Usage

Create `.claude/cc-skill-context-injector/context/<skill>.md`, and its contents are appended to the Context every time that SKILL is invoked (this file is called a Context file below).

- Put Context that applies to every project in `~/.claude/cc-skill-context-injector/context/` (under `$CLAUDE_CONFIG_DIR` if you set it).
  When both exist, the user-level text is appended first and the project-level text last.
- Project-level files are looked up under the `.claude/` of the directory where you started Claude Code.
  If you start Claude Code in a subdirectory, files in the repository root are not read.
- SKILLs provided by a plugin (`plugin-name:skill-name`) are also looked up by the bare name, `skill-name.md`.
  SKILLs with the same name get the same Context even when their plugins differ.

An example for trying it out is bundled at `examples/.claude/cc-skill-context-injector/context/skill-creator.md`. Copy it to your project or your home directory, and Skill Creator gets naming rules and an explanation of Claude Code's own extensions (such as arguments) appended.

Keep the text appended to one SKILL within 10,000 characters, user-level and project-level combined.
Beyond that limit, Claude receives only the beginning and is not told to read the whole text.
The plugin shows a warning when the limit is exceeded.

## Notes

- The plugin can only append prompt text (Context) to SKILL.md. It cannot remove what the original SKILL.md says, so if SKILL.md and the injected Context say opposite things, the AI may ignore either one, probabilistically.
- The appended Context has no enforcement power.
- A repository you clone may already contain `.claude/cc-skill-context-injector/`, and the Context files in it are appended every time the SKILL is invoked. Their contents are instructions to the AI, so in a repository you do not trust, check this directory just as you would check CLAUDE.md.

## Other details

- Symbolic links are ignored for project-level installs.
  - This keeps files outside the repository (such as `~/.ssh`) from being read into the Context.
  - Symbolic links are supported for installs in the user's home directory.

## Development

Tests are in `tests/run.sh` (they need only bash and jq).
To try the plugin without installing it, use `claude --plugin-dir .`.

Bump `version` in `plugin.json` for every release and tag the release with `claude plugin tag --push`.
An installed copy is not updated unless `version` changes.
