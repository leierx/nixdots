---
description: Read every file in the repo and list obvious mistakes
argument-hint: "[path or focus]"
---
Read every file in this repository and report obvious mistakes: defects a careful reader spots on sight, without deep reasoning, running code, or guessing the author's intent. Scope: ${@:-the whole repository}.

## Rules
- First read `AGENTS.md`, `CLAUDE.md`, and `CONTRIBUTING.md` if present, and follow them. If they reference sibling repositories or checkouts that belong to this project, cover those too.
- Enumerate files with `git ls-files` plus untracked, non-ignored files. Skip lockfiles, vendored code, generated files, minified assets, binaries, and images.
- Read each file in full — do not skim, sample, or grep instead of reading. If the repository is too large for one pass, partition by directory, delegate batches to `general-purpose` subagents with these same rules, and merge their findings.
- Report only; change nothing.
- Report only high-confidence defects. No style preferences, refactors, "consider" suggestions, design opinions, or speculative bugs. When unsure, omit it.

## What to look for
- Typos and misspellings in identifiers, strings, docs, comments, config keys, and filenames
- Wrong or stale references: paths, filenames, links, anchors, URLs, symbols, or flags that do not exist
- Copy-paste errors: duplicated blocks, leftover names/values from a copied block, wrong labels in parallel lists
- Contradictions: docs vs code, comment vs code, README vs layout, two files disagreeing on the same value (port, version, name, path)
- Inconsistent naming across parallel items
- Duplicate keys, entries, or list items; broken indentation or nesting in YAML, JSON, or TOML
- Plainly swapped or off-by-one values (min > max, wrong unit, mismatched ports)
- Leftovers: debug output, commented-out code, resolved TODO/FIXMEs, dead references to removed files
- Broken Markdown: unclosed code fences, malformed tables, broken heading hierarchy, dead relative links
- Plain grammar errors and truncated sentences

## Output
Group findings by file, one line per finding: `path:line — what is wrong — the fix`. Omit clean files. End with the total finding count and the list of skipped files with reasons.
