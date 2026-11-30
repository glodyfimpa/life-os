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

  # Recursive mirror of the whole skill folder. --delete is scoped to $dst:
  # it removes files dropped at the source, never other plugin skills.
  mkdir -p "$dst"
  rsync -a --checksum --delete "$src/" "$dst/"
  echo "  $skill/"
done

# Sync _shared-refs/ (cited by multiple skills — must land at skills/_shared-refs/
# so that a skill at skills/<name>/ resolves ../_shared-refs/ correctly)
if [ -d "$SOURCE/_shared-refs" ]; then
  mkdir -p "$PLUGIN_DIR/skills/_shared-refs"
  rsync -a --checksum --delete "$SOURCE/_shared-refs/" "$PLUGIN_DIR/skills/_shared-refs/"
  echo "  _shared-refs/"
fi

echo ""
echo "Sync complete. Changes:"
cd "$PLUGIN_DIR" && git diff --stat skills/ 2>/dev/null || echo "(not a git repo or no changes)"
