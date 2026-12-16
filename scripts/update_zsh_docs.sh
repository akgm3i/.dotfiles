#!/usr/bin/env bash
# This script automatically updates the Zsh configuration in README.md

set -euo pipefail

TEMP_FILES=()
cleanup_temp_files() {
  local f
  for f in "${TEMP_FILES[@]+"${TEMP_FILES[@]}"}"; do
    [ -n "$f" ] && rm -f "$f"
  done
}
trap cleanup_temp_files EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  cat >&2 <<EOF
Usage:
  $0 <plugins.toml> <aliases_file> <README.md>
  $0 --check [<plugins.toml> <aliases_file> <README.md>]
  $0 --plugins-only <plugins.toml>
  $0 --aliases-only <aliases_file>
EOF
}

generate_plugins_markdown() {
  local toml_file="$1"
  if [ ! -r "$toml_file" ]; then
    echo "Error: Cannot read plugins file: $toml_file" >&2
    return 1
  fi
  # Use awk to parse plugins.toml, capturing the comment above the github line.
  # Then, sort the output alphabetically.
  awk '
    {
      if (/^[[:space:]]*#[[:space:]]*.*/) {
        comment = $0;
        sub(/^[[:space:]]*#[[:space:]]*/, "", comment);
        next;
      }
      if (/github =/) {
        repo = $0;
        gsub(/.*github = '\''/, "", repo);
        gsub(/'\''/, "", repo);
        printf "%s\t- [%s](https://github.com/%s): %s\n", repo, repo, repo, comment;
        comment = ""; # Reset comment AFTER using it.
        next;
      }
    }
  ' "$toml_file" | sort -t $'\t' -k 1 | cut -f 2-
}

generate_aliases_markdown() {
  local aliases_file="$1"
  if [ ! -r "$aliases_file" ]; then
    echo "Error: Cannot read aliases file: $aliases_file" >&2
    return 1
  fi
  awk '
    # Match lines that are headers, e.g., "#- Header" or "##- Sub-header"
    /^[[:space:]]*#+-/ {
      # If the previous category had aliases, print a newline for separation.
      if (header_printed) {
        print ""
      }
      header_printed = 0 # reset for the new category

      header_line = $0

      # Calculate header level
      temp_line = header_line
      gsub(/^[ \t]*/, "", temp_line)
      match(temp_line, /^#+/)
      level = RLENGTH

      gsub(/^[ \t]*#+-[ \t]*/, "", header_line)

      # Generate markdown hashes
      # The base header level is 3 (###) because the docs are inserted
      # under "## Zsh設定" -> "### Aliases". A level-1 comment (`#-`) should become `####`.
      markdown_hashes = sprintf("%*s", level + 3, "")
      gsub(/ /, "#", markdown_hashes)

      # Print the header immediately
      print markdown_hashes " " header_line
      next
    }

    /^[[:space:]]*alias / {
      # If this is the first alias in this category, print the table header.
      if (!header_printed) {
        print ""
        print "| Alias | Command | Description |"
        print "| :--- | :--- | :--- |"
        header_printed = 1
      }

      alias_name = $2; gsub(/=.*/, "", alias_name)
      command_str = $0; match(command_str, /'\''(.*)'\''/); command = substr(command_str, RSTART + 1, RLENGTH - 2)
      description = $0
      if (match(description, /#[[:space:]]+(.*)/)) {
        description = substr(description, RSTART + 1); gsub(/^[[:space:]]+/, "", description)
      } else { description = "" }
      printf "| `%s` | `%s` | %s |\n", alias_name, command, description
    }
  ' "$aliases_file"
}

render_readme() {
  local plugins_file="$1"
  local aliases_file="$2"
  local readme_file="$3"
  local output_file="$4"

  if [ ! -r "$readme_file" ]; then
    echo "Error: Cannot read README file: $readme_file" >&2
    return 1
  fi

  local plugins_docs
  plugins_docs=$(generate_plugins_markdown "$plugins_file") || return 1

  local aliases_docs
  aliases_docs=$(generate_aliases_markdown "$aliases_file") || return 1

  local full_docs
  full_docs=$(cat <<EOF
### Plugins
$plugins_docs

### Aliases
$aliases_docs

EOF
)

  # Use awk to replace the content in README.md and verify heading count
  ZSH_DOCS_CONTENT="$full_docs" awk '
    BEGIN { in_section = 0; section_count = 0 }
    /^## Zsh設定[[:space:]]*$/ {
      print;
      print ENVIRON["ZSH_DOCS_CONTENT"];
      print "";
      in_section = 1;
      section_count++;
      next;
    }
    /^## / {
      in_section = 0;
    }
    !in_section { print }
    END {
      if (section_count != 1) {
        printf "Error: Expected exactly one \"## Zsh設定\" heading, found %d\n", section_count > "/dev/stderr";
        exit 1;
      }
    }
  ' "$readme_file" > "$output_file" || return 1
}

resolve_target_file() {
  local path="$1"
  local depth=0
  local link_target
  while [ -L "$path" ]; do
    depth=$((depth + 1))
    if [ "$depth" -gt 40 ]; then
      echo "Error: Too many levels of symbolic links: $1" >&2
      return 1
    fi
    link_target=$(readlink "$path") || return 1
    case "$link_target" in
      /*) path="$link_target" ;;
      *) path="$(dirname "$path")/$link_target" ;;
    esac
  done
  printf '%s\n' "$path"
}

get_file_mode() {
  local file="$1"
  local mode=""
  if mode=$(stat -c '%a' "$file" 2>/dev/null) && [[ "$mode" =~ ^[0-7]{3,4}$ ]]; then
    printf '%s\n' "$mode"
    return 0
  fi
  if mode=$(stat -f '%Lp' "$file" 2>/dev/null) && [[ "$mode" =~ ^[0-7]{3,4}$ ]]; then
    printf '%s\n' "$mode"
    return 0
  fi
  echo "Error: Could not determine file permissions for: $file" >&2
  return 1
}

update_readme() {
  local plugins_file="$1"
  local aliases_file="$2"
  local readme_file="$3"

  if [ ! -e "$readme_file" ] || [ ! -r "$readme_file" ]; then
    echo "Error: Cannot read README file: $readme_file" >&2
    return 1
  fi

  local target_file
  target_file=$(resolve_target_file "$readme_file") || return 1

  if [ ! -f "$target_file" ] || [ ! -w "$target_file" ]; then
    echo "Error: Target README file is not a writable regular file: $target_file" >&2
    return 1
  fi

  local orig_mode
  orig_mode=$(get_file_mode "$target_file") || return 1

  local target_dir temp_readme
  target_dir="$(dirname "$target_file")"
  temp_readme=$(mktemp "$target_dir/.$(basename "$target_file").tmp.XXXXXX") || {
    echo "Error: Cannot create temporary file in: $target_dir" >&2
    return 1
  }
  TEMP_FILES+=("$temp_readme")

  if ! render_readme "$plugins_file" "$aliases_file" "$target_file" "$temp_readme"; then
    rm -f "$temp_readme"
    return 1
  fi

  if ! chmod "$orig_mode" "$temp_readme"; then
    rm -f "$temp_readme"
    return 1
  fi

  if ! mv -f "$temp_readme" "$target_file"; then
    rm -f "$temp_readme"
    return 1
  fi
}

check_readme() {
  local plugins_file="$1"
  local aliases_file="$2"
  local readme_file="$3"

  local temp_readme
  temp_readme=$(mktemp)
  TEMP_FILES+=("$temp_readme")

  if ! render_readme "$plugins_file" "$aliases_file" "$readme_file" "$temp_readme"; then
    rm -f "$temp_readme"
    return 1
  fi

  if diff -u "$readme_file" "$temp_readme" >&2; then
    rm -f "$temp_readme"
    return 0
  else
    local rc=$?
    rm -f "$temp_readme"
    return "$rc"
  fi
}

# --- Main Logic ---
case "${1:-}" in
  --plugins-only)
    if [ "$#" -ne 2 ] || [ -z "${2:-}" ]; then
      echo "Error: Missing input file for --plugins-only" >&2
      usage
      exit 1
    fi
    generate_plugins_markdown "$2"
    ;;
  --aliases-only)
    if [ "$#" -ne 2 ] || [ -z "${2:-}" ]; then
      echo "Error: Missing input file for --aliases-only" >&2
      usage
      exit 1
    fi
    generate_aliases_markdown "$2"
    ;;
  --check)
    if [ "$#" -eq 1 ]; then
      repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
      check_readme "$repo_root/sheldon/plugins.toml" "$repo_root/shell/aliases.sh" "$repo_root/README.md"
    elif [ "$#" -eq 4 ]; then
      check_readme "$2" "$3" "$4"
    else
      usage
      exit 1
    fi
    ;;
  "")
    usage
    exit 1
    ;;
  *)
    if [ "$#" -ne 3 ]; then
      usage
      exit 1
    fi
    update_readme "$1" "$2" "$3"
    ;;
esac
