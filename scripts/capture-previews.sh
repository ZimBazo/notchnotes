#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

export CLANG_MODULE_CACHE_PATH="$PROJECT_ROOT/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PROJECT_ROOT/.build/module-cache"
export NOTCHNOTES_SNAPSHOT_DIR="$PROJECT_ROOT/.build/previews"
SWIFT_FLAGS=(--cache-path "$PROJECT_ROOT/.build/cache" --filter 'EditorSnapshotTests|ToolbarTests|NotesCollectionTests|NoteQuickPreviewTests|PanelNavigationTests|PanelLifecycleTests|PanelInteractionTests|PanelLargeWindowTests')
if [[ "${NOTCHNOTES_DISABLE_SWIFT_SANDBOX:-0}" == "1" ]]; then
    SWIFT_FLAGS+=(--disable-sandbox)
fi

swift test "${SWIFT_FLAGS[@]}"
echo "Offscreen previews: $NOTCHNOTES_SNAPSHOT_DIR"
