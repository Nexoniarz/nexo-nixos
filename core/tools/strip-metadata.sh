# Destructive changes require explicit consent; timestamps are optional.
set -euo pipefail
usage() { echo 'Usage: strip-metadata [--apply] [--reset-times] FILE_OR_DIRECTORY'; }
apply=false; reset=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) apply=true; shift ;;
    --reset-times) reset=true; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    -*) usage >&2; exit 2 ;;
    *) break ;;
  esac
done
[[ $# -eq 1 && -e "$1" && ! -L "$1" ]] || { usage >&2; exit 2; }
[[ $EUID -ne 0 ]] || { echo 'Run as your desktop user, not root.' >&2; exit 1; }
target=$(realpath -e -- "$1")
[[ "$target" != / ]] || { echo 'Refusing to process the root filesystem.' >&2; exit 1; }
if $reset && ! $apply; then echo '--reset-times requires --apply.' >&2; exit 2; fi

# Build the list first, so a traversal error stops before any file is modified.
# The allowlist avoids modifying arbitrary executables, documents or archives.
# Removing all tags may also remove orientation and color profiles.
list=$(mktemp)
trap 'rm -f -- "$list"' EXIT
find -P "$target" -type f \
  \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \
     -o -iname '*.tif' -o -iname '*.tiff' -o -iname '*.heic' -o -iname '*.heif' \
     -o -iname '*.mp4' -o -iname '*.mov' \) -print0 > "$list"
if [[ ! -s $list ]]; then echo 'No supported media files found.'; exit 0; fi
if ! $apply; then
  echo 'Preview only. Candidate media files:'
  while IFS= read -r -d '' file; do printf '  %q\n' "$file"; done < "$list"
  echo 'Use --apply to permanently remove embedded metadata. Back up files first.'
  exit 0
fi
status=0
while IFS= read -r -d '' file; do
  # Recheck the file to avoid intentionally following a symbolic link.
  if [[ ! -f $file || -L $file ]]; then printf 'Skipped changed path: %q\n' "$file" >&2; status=1; continue; fi
  if exiftool -all= -overwrite_original "$file"; then
    if $reset; then touch -h -a -m -d @0 -- "$file" || status=1; fi
  else status=1; fi
done < "$list"
exit "$status"
