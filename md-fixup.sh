#!/bin/bash
# Apex plugin wrapper for md-fixup
# Reads JSON from stdin, runs md-fixup with replacements file, outputs transformed text

set -euo pipefail

# Check for jq (required for JSON parsing)
if ! command -v jq &>/dev/null; then
	echo "Error: jq is required but not found. Please install jq first." >&2
	echo "  macOS: brew install jq" >&2
	echo "  Linux: apt-get install jq (or equivalent)" >&2
	# Try to extract text without jq as fallback (basic JSON parsing)
	payload=$(cat)
	text=$(echo "$payload" | sed -n 's/.*"text"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | sed 's/\\"/"/g' | sed 's/\\n/\n/g')
else
	# Read JSON payload from stdin
	payload=$(cat)
	text=$(echo "$payload" | jq -r '.text // ""')
fi

# Determine replacements file path
# Default to $APEX_SUPPORT_DIR/md-fixup/replacements.yml
if [ -z "${APEX_SUPPORT_DIR:-}" ]; then
	# Fallback if APEX_SUPPORT_DIR is not set
	support_dir="${XDG_CONFIG_HOME:-$HOME/.config}/apex/support/md-fixup"
else
	support_dir="${APEX_SUPPORT_DIR}/md-fixup"
fi

replacements_file="${support_dir}/replacements.yml"

# Create support directory if it doesn't exist
mkdir -p "$support_dir"

# Check if md-fixup is available
if ! command -v md-fixup &>/dev/null; then
	echo "Error: md-fixup not found in PATH. Please install md-fixup first." >&2
	echo "  Install from: https://github.com/ttscoff/md-fixup" >&2
	echo "$text" # Output original text on error
	exit 1
fi

# If replacements file doesn't exist, create an empty one as a template
if [ ! -f "$replacements_file" ]; then
	cat >"$replacements_file" <<'EOF'
replacements:
  # - name: "example-replacement"
  #   pattern: "foo"
  #   replacement: "bar"
  #   timing: after
  #   in_code_blocks: false
  #   in_frontmatter: false
EOF
	echo "Created template replacements file at: $replacements_file" >&2
fi

# Run md-fixup with replacements file
# Use a temporary file since md-fixup may need to read from a file
temp_input=$(mktemp)
temp_output=$(mktemp)
trap "rm -f '$temp_input' '$temp_output'" EXIT

echo -n "$text" >"$temp_input"

# Try different md-fixup command variations
# md-fixup might support:
#   1. md-fixup --replacements-file FILE INPUT
#   2. md-fixup --replacements-file FILE < INPUT
#   3. md-fixup --replacements-file FILE --input INPUT
#   4. md-fixup --replacements-file FILE --output OUTPUT INPUT

if md-fixup --replacements-file "$replacements_file" "$temp_input" >"$temp_output" 2>&1; then
	cat "$temp_output"
elif md-fixup --replacements-file "$replacements_file" <"$temp_input" >"$temp_output" 2>&1; then
	cat "$temp_output"
else
	# If md-fixup fails, check if it's because --replacements-file doesn't exist
	# In that case, try running md-fixup without it
	if md-fixup --help 2>&1 | grep -q "replacements-file"; then
		echo "Warning: md-fixup --replacements-file failed, trying without replacements file" >&2
		if md-fixup "$temp_input" >"$temp_output" 2>&1; then
			cat "$temp_output"
		else
			echo "Warning: md-fixup failed completely, using original text" >&2
			cat "$temp_input"
		fi
	else
		echo "Warning: md-fixup doesn't appear to support --replacements-file, using original text" >&2
		echo "  Check md-fixup version and documentation" >&2
		cat "$temp_input"
	fi
fi
