---
name: commit-style
description: Format git commit messages using Conventional Commits with a DCO sign-off. Use when drafting, writing, or amending git commits.
---

# Commit style

- Header: `type(scope): subject` (scope optional, lowercase, naming the affected module or package).
- Allowed types: `feat`, `fix`, `docs`, `refactor`, `perf`, `test`, `chore`, `build`, `ci`, `revert`.
- Subject: imperative mood, no trailing period, ≤ 72 chars.
- Breaking changes: append `!` after `type(scope)` and include a `BREAKING CHANGE:` footer.
- Body: wrap at 72 chars; explain *why*, not *what* (the diff shows what).
- Sign-off: end every commit with `Signed-off-by: Name <email>` (`git commit -s`).
- Never use vague subjects like "WIP", "misc", or "updates" — state what actually changed.
