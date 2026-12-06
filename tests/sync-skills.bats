#!/usr/bin/env bats
#
# Tests for scripts/sync-skills.sh — mirror semantics per synced skill.

REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

setup() {
  TMP="$(mktemp -d)"
  SRC="$TMP/claude-skills"
  PLUGIN="$TMP/life-os"

  mkdir -p "$PLUGIN/scripts"
  cp "$REPO_ROOT/scripts/sync-skills.sh" "$PLUGIN/scripts/sync-skills.sh"

  # Source: one synced skill with references, plus shared refs
  mkdir -p "$SRC/weekly-planner/references" "$SRC/_shared-refs"
  echo "skill v2" > "$SRC/weekly-planner/SKILL.md"
  echo "new name" > "$SRC/weekly-planner/references/diary-adapter.md"
  echo "shared" > "$SRC/_shared-refs/language.md"

  # Target: stale copy of the synced skill + a plugin-only skill
  mkdir -p "$PLUGIN/skills/weekly-planner/references" "$PLUGIN/skills/_shared-refs" \
           "$PLUGIN/skills/plugin-only"
  echo "skill v1" > "$PLUGIN/skills/weekly-planner/SKILL.md"
  echo "old name" > "$PLUGIN/skills/weekly-planner/references/diario.md"
  echo "stale shared" > "$PLUGIN/skills/_shared-refs/removed.md"
  echo "keep me" > "$PLUGIN/skills/plugin-only/SKILL.md"
}

teardown() {
  chmod -R u+rwx "$TMP" 2>/dev/null || true
  rm -rf "$TMP"
}

run_sync() {
  run "$PLUGIN/scripts/sync-skills.sh" "$SRC"
}

@test "renamed reference: new file copied, old file removed" {
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/weekly-planner/references/diary-adapter.md")" = "new name" ]
  [ ! -e "$PLUGIN/skills/weekly-planner/references/diario.md" ]
  [ "$(cat "$PLUGIN/skills/weekly-planner/SKILL.md")" = "skill v2" ]
}

@test "subfolder inside references/ is mirrored" {
  mkdir -p "$SRC/weekly-planner/references/adapters"
  echo "vault" > "$SRC/weekly-planner/references/adapters/vault.md"
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/weekly-planner/references/adapters/vault.md")" = "vault" ]
}

@test "plugin skill outside the sync list is left intact" {
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/plugin-only/SKILL.md")" = "keep me" ]
}

@test "_shared-refs/ is mirrored with deletions" {
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/_shared-refs/language.md")" = "shared" ]
  [ ! -e "$PLUGIN/skills/_shared-refs/removed.md" ]
}

@test "synced skill missing at source is skipped, not deleted" {
  mkdir -p "$PLUGIN/skills/time-energy-manager"
  echo "local" > "$PLUGIN/skills/time-energy-manager/SKILL.md"
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/time-energy-manager/SKILL.md")" = "local" ]
}

@test "copy errors are not hidden" {
  [ "$(id -u)" -ne 0 ] || skip "root ignores file permissions"
  echo "secret" > "$SRC/weekly-planner/references/unreadable.md"
  chmod 000 "$SRC/weekly-planner/references/unreadable.md"
  run_sync
  [ "$status" -ne 0 ]
}

@test "symlinked destination skill is left untouched, nothing deleted behind the link" {
  mkdir -p "$TMP/outside"
  echo "keep" > "$TMP/outside/keep.md"
  rm -rf "$PLUGIN/skills/weekly-planner"
  ln -s "$TMP/outside" "$PLUGIN/skills/weekly-planner"
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/outside/keep.md")" = "keep" ]
  [ ! -e "$TMP/outside/SKILL.md" ]
}

@test "symlinked _shared-refs destination is left untouched" {
  mkdir -p "$TMP/outside"
  echo "keep" > "$TMP/outside/keep.md"
  rm -rf "$PLUGIN/skills/_shared-refs"
  ln -s "$TMP/outside" "$PLUGIN/skills/_shared-refs"
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/outside/keep.md")" = "keep" ]
  [ ! -e "$TMP/outside/language.md" ]
}

@test "tests/, bin/grid-stop-hook, .git and .DS_Store are not mirrored" {
  mkdir -p "$SRC/weekly-planner/tests" "$SRC/weekly-planner/bin" "$SRC/weekly-planner/.git"
  echo t > "$SRC/weekly-planner/tests/a.bats"
  echo h > "$SRC/weekly-planner/bin/grid-stop-hook"
  echo g > "$SRC/weekly-planner/.git/HEAD"
  echo d > "$SRC/weekly-planner/.DS_Store"
  run_sync
  [ "$status" -eq 0 ]
  [ ! -e "$PLUGIN/skills/weekly-planner/tests" ]
  [ ! -e "$PLUGIN/skills/weekly-planner/bin/grid-stop-hook" ]
  [ ! -e "$PLUGIN/skills/weekly-planner/.git" ]
  [ ! -e "$PLUGIN/skills/weekly-planner/.DS_Store" ]
}

@test "excluded files already in the plugin are removed" {
  mkdir -p "$PLUGIN/skills/weekly-planner/tests" "$PLUGIN/skills/weekly-planner/bin"
  echo old > "$PLUGIN/skills/weekly-planner/tests/old.bats"
  echo h > "$PLUGIN/skills/weekly-planner/bin/grid-stop-hook"
  run_sync
  [ "$status" -eq 0 ]
  [ ! -e "$PLUGIN/skills/weekly-planner/tests" ]
  [ ! -e "$PLUGIN/skills/weekly-planner/bin/grid-stop-hook" ]
}

@test "source skill without SKILL.md is skipped, plugin copy kept" {
  rm -f "$SRC/weekly-planner/SKILL.md"
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/weekly-planner/SKILL.md")" = "skill v1" ]
  [ "$(cat "$PLUGIN/skills/weekly-planner/references/diario.md")" = "old name" ]
}

@test "empty source _shared-refs/ is skipped, plugin copy kept" {
  rm -f "$SRC/_shared-refs/language.md"
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/_shared-refs/removed.md")" = "stale shared" ]
}

@test "source _shared-refs/ with only .DS_Store counts as empty, plugin copy kept" {
  rm -f "$SRC/_shared-refs/language.md"
  echo d > "$SRC/_shared-refs/.DS_Store"
  run_sync
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to sync"* ]]
  [ "$(cat "$PLUGIN/skills/_shared-refs/removed.md")" = "stale shared" ]
}

@test "source _shared-refs/ with only excluded content counts as empty, plugin copy kept" {
  rm -f "$SRC/_shared-refs/language.md"
  mkdir -p "$SRC/_shared-refs/tests"
  echo t > "$SRC/_shared-refs/tests/a.bats"
  echo "gitdir: elsewhere" > "$SRC/_shared-refs/.git"
  run_sync
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to sync"* ]]
  [ "$(cat "$PLUGIN/skills/_shared-refs/removed.md")" = "stale shared" ]
}

@test "symlinked source _shared-refs/ is synced" {
  mv "$SRC/_shared-refs" "$TMP/real-shared"
  ln -s "$TMP/real-shared" "$SRC/_shared-refs"
  run_sync
  [ "$status" -eq 0 ]
  [ "$(cat "$PLUGIN/skills/_shared-refs/language.md")" = "shared" ]
  [ ! -e "$PLUGIN/skills/_shared-refs/removed.md" ]
}

@test "source _shared-refs/ holding only file symlinks is synced" {
  mv "$SRC/_shared-refs/language.md" "$TMP/language.md"
  ln -s "$TMP/language.md" "$SRC/_shared-refs/language.md"
  run_sync
  [ "$status" -eq 0 ]
  [ -L "$PLUGIN/skills/_shared-refs/language.md" ]
  [ ! -e "$PLUGIN/skills/_shared-refs/removed.md" ]
}
