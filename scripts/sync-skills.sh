#!/usr/bin/env bash
#
# sync-skills.sh — Sync skills from claude-skills repo into life-os plugin
#
# Each skill in SKILLS (and _shared-refs/) is mirrored recursively with
# rsync --delete: subfolders are copied and files removed at the source are
# removed here. Deletion is limited to those folders; other plugin skills
# are never touched.
#
# Usage: ./scripts/sync-skills.sh [path-to-claude-skills]
#
# Default source: ../claude-skills (sibling directory)

set -euo pipefail

# Dev-only material that must not ship in the plugin. grid-stop-hook is a
# personal Stop hook wired in ~/.claude/settings.json, not a plugin hook.
MIRROR_EXCLUDES=(
  --exclude='.git'
  --exclude='.DS_Store'
  --exclude='/tests/'
  --exclude='/bin/grid-stop-hook'
)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCE="${1:-$PLUGIN_DIR/../claude-skills}"

# Resolve to absolute path
SOURCE="$(cd "$SOURCE" 2>/dev/null && pwd)" || {
  echo "Error: claude-skills directory not found at: ${1:-$PLUGIN_DIR/../claude-skills}"
  echo "Usage: $0 [path-to-claude-skills]"
  exit 1
}

SKILLS=(
  "planning-review-system"
  "time-energy-manager"
  "weekly-planner"
)

# True when rsync, with the same excludes, would copy at least one non-directory
# entry from $1. rsync itself answers, so symlinks and excludes are judged
# exactly as the real sync judges them.
has_syncable_content() {
  local empty listing
  empty="$(mktemp -d)"
  listing="$(rsync -an --out-format='%n' "${MIRROR_EXCLUDES[@]}" "$1/" "$empty/")" || {
    rmdir "$empty"
    echo "Error: rsync dry run failed on $1" >&2
    exit 1
  }
  rmdir "$empty"
  # No pipe: under pipefail an early grep -q exit could fail the writer.
  grep -q '[^/]$' <<< "$listing"
}

echo "Source: $SOURCE"
echo "Target: $PLUGIN_DIR/skills/"
echo ""

for skill in "${SKILLS[@]}"; do
  src="$SOURCE/$skill"
  dst="$PLUGIN_DIR/skills/$skill"

  if [ ! -d "$src" ]; then
    echo "Warning: $src not found, skipping"
    continue
  fi

  # A source without SKILL.md (empty folder, git mv in progress) would make
  # rsync --delete wipe the plugin copy: require it. A source that has
  # SKILL.md but lacks other files still mirrors as is.
  if [ ! -f "$src/SKILL.md" ]; then
    echo "Warning: $src has no SKILL.md, skipping"
    continue
  fi

  # Recursive mirror of the whole skill folder. --delete is scoped to $dst:
  # it removes files dropped at the source, never other plugin skills.
  # A symlinked destination is owned elsewhere: never write through it.
  if [ -L "$dst" ]; then
    echo "Warning: $dst is a symlink, left untouched"
    continue
  fi
  mkdir -p "$dst"
  rsync -a --checksum --delete --delete-excluded "${MIRROR_EXCLUDES[@]}" "$src/" "$dst/"
  echo "  $skill/"
done

# Sync _shared-refs/ (cited by multiple skills — must land at skills/_shared-refs/
# so that a skill at skills/<name>/ resolves ../_shared-refs/ correctly)
if [ -L "$PLUGIN_DIR/skills/_shared-refs" ]; then
  echo "Warning: skills/_shared-refs is a symlink, left untouched"
elif [ -d "$SOURCE/_shared-refs" ] && ! has_syncable_content "$SOURCE/_shared-refs"; then
  # A source with nothing to copy (empty, or only .DS_Store/excluded files)
  # must not let --delete wipe the plugin copy.
  echo "Warning: $SOURCE/_shared-refs has nothing to sync, skipping"
elif [ -d "$SOURCE/_shared-refs" ]; then
  mkdir -p "$PLUGIN_DIR/skills/_shared-refs"
  rsync -a --checksum --delete --delete-excluded "${MIRROR_EXCLUDES[@]}" "$SOURCE/_shared-refs/" "$PLUGIN_DIR/skills/_shared-refs/"
  echo "  _shared-refs/"
fi

echo ""
echo "Sync complete. Changes:"
cd "$PLUGIN_DIR" && git status --short skills/ 2>/dev/null || echo "(not a git repo or no changes)"
