---
name: nixos-release-upgrade
description: Upgrade a NixOS configuration repo by exactly one stable release (e.g. 26.05 -> 26.11), including Home Manager and other release-coupled inputs. Reads the release notes from source, maps every breaking change to the repo, builds every host, gets an independent subagent review, then offers to push to main and rebuild. Use when asked to upgrade, bump or migrate NixOS to the next or latest stable release.
---

# NixOS release upgrade

Upgrade this repo by **one** stable release: YY.05 goes to YY.11, and YY.11 goes to (YY+1).05. Correctness matters more than speed or tokens. Make your own decisions where these rules say nothing.

## Rules

- **One jump per run.** If the repo is further behind, do the next release only and say so at the end. If it tracks unstable, stop.
- **Check the target is released, not just branched.** The channel must exist and the release must be announced. If it's only a beta, ask first.
- **Never change `system.stateVersion` or `home.stateVersion`.** Don't adopt defaults that depend on stateVersion (such as database major versions) unless the user asks, and then include the data migration.
- **Work on a branch.** Don't push or rebuild until the user answers the final question. Never force-push.
- **Migrate properly.** When the notes give a migration, apply it instead of hiding the warning.

## Workflow

Keep a todo list. Ask questions only for real decisions, such as adopting a new default or handling an input that has no release branch. Make routine calls yourself and list them in the report.

1. **Understand the repo.** Use the README, notes and other docs to learn how it's built and deployed. That includes flake or channels, hosts, Home Manager (as a NixOS module or standalone), darwin or remote hosts, and how deploys happen. Find every release-coupled input: anything pinned to the current version, and anything that has `follows` set to nixpkgs. Check that each one has a branch for the target release.

2. **Baseline.** On the current lock, evaluate and build every host and every Home Manager config. Save the toplevel store paths and the evaluation warnings, so failures that already exist aren't blamed on the upgrade.

3. **Read the notes in full, from source.** Fetch the target branch, for example with `nix flake prefetch github:NixOS/nixpkgs/nixos-YY.MM`. In that tree, find the NixOS and Nixpkgs release notes by pattern (`find "$src" -path '*release-notes*' -iname '*YYMM*'`). Do the same for Home Manager and every other release-coupled input, in their own source trees. Then diff `nixos/modules/rename.nix` and `pkgs/top-level/aliases.nix` between the old and new branch: removals often show up there and not in the prose. Use the web manual only as a fallback.

4. **Impact table.** Go through every backward incompatibility and notable change. For each, record whether it affects the repo, with evidence (file:line or an evaluated option) and the action to take. "Not affected" needs evidence too. Check the *evaluated* config, including defaults this repo relies on without setting them. For large repos or long notes, split the analysis across subagents.

5. **Implement.**
   - Bump the release-coupled inputs and update only their locks. Leave other inputs alone unless they break, and note why if you update one.
   - Make small commits that name the release-note item they address.
   - Repeat until every host and Home Manager config builds. A host you can't build here (another architecture) must at least evaluate.
   - New evaluation warnings compared with the baseline must reach zero, or each remaining one needs a stated reason.
   - Read the closure diffs (`nix store diff-closures` or `nvd`). Look for removals, major version jumps of stateful services, and kernel, systemd or bootloader changes.

6. **Independent review.** Spawn a reviewer subagent with fresh context. Give it the release notes, the branch diff, the impact table, the warnings and the closure diffs, but not your reasoning. Tell it the work probably missed things, to check coverage of the notes as well as correctness of the diff, and to stay read-only. Check each finding yourself, fix what's real, and rebuild. If the fixes were substantial, review once more.

7. **Report and ask.** Report the following:
   - the jump, the hosts built and the inputs bumped
   - the changes grouped by area
   - the decisions you made on your own
   - the review findings and what you did about each
   - risks and manual steps after the rebuild (data migrations, reboots, secrets)
   - whether another jump is still needed

   Then ask what to do, with **push to main and rebuild** as the default (first) option. The alternatives are: push without a rebuild, push the branch or open a PR, or keep it all local.

   When rebuilding:
   - Use the deploy method the repo documents. Fast-forward main, and if main has moved, rebase and rebuild-check first.
   - Use `boot` plus a reboot when the kernel, systemd, the bootloader or container networking changed. Otherwise use `switch`.
   - If sudo or remote access needs the user, give the exact commands.
   - After the rebuild, check `systemctl --failed` and `journalctl -b -p err`, and report what you find.
