#!/usr/bin/env bash
set -euo pipefail

################################################################################
#                                                                              #
# source_directory_digest                                                      #
#                                                                              #
################################################################################
#                                                                              #
# LICENCE INFORMATION                                                          #
#                                                                              #
# This program summarises the source code, configuration files and text        #
# documents of a directory into a single text file. It records only relative   #
# paths (relative to where this script is invoked). It includes the contents   #
# of files in full with truncation disabled while omitting the contents of any #
# allowlisted file detected as binary. It writes the output file at the        #
# working directory of the caller. There are optional user overrides to        #
# exclude hidden files and directories and to customise the source allowlist.  #
#                                                                              #
# copyright (C) 2026 Will Breaden Madden, wbm@protonmail.ch                    #
#                                                                              #
# This software is released under the terms of the GNU General Public License  #
# version 3 (GPLv3).                                                           #
#                                                                              #
# This program is free software: you can redistribute it and/or modify it      #
# under the terms of the GNU General Public License as published by the Free   #
# Software Foundation, either version 3 of the License, or (at your option)    #
# any later version.                                                           #
#                                                                              #
# This program is distributed in the hope that it will be useful, but WITHOUT  #
# ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or        #
# FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for     #
# more details.                                                                #
#                                                                              #
# For a copy of the GNU General Public License, see                            #
# <http://www.gnu.org/licenses>.                                               #
#                                                                              #
################################################################################

version="2026-09-08T2011Z"

usage() {
    cat <<EOF
Usage: $0 <directory>

Create a digest at the current working directory. Included by default are
Python, C/C++, JSON, shell, common programming languages, configuration files,
build files, plain text, LaTeX, and Markdown. Files such as .root, images, and
archives are excluded.

Environment overrides:
    SUMMARY_OUT             Output path (default: timestamped file in cwd)
    EXCLUDE                 Colon-separated directory basenames to prune
    EXCLUDE_HIDDEN_FILES    1/yes/true/on (default) or 0/no/false/off
    SOURCE_EXTENSIONS       Colon-separated extension allowlist, without dots
    SOURCE_FILENAMES        Colon-separated filename allowlist

The .root extension is always excluded, including when SOURCE_EXTENSIONS is
overridden.
EOF
}

if [[ "${1-}" == "-h" || "${1-}" == "--help" ]]; then
    usage
    exit 0
fi

if [[ "$#" -ne 1 ]]; then
    usage >&2
    exit 1
fi

target_dir="$1"
caller_dir="$(pwd)"

if [[ ! -d "$target_dir" ]]; then
    printf 'Error: not a directory: %s\n' "$target_dir" >&2
    exit 2
fi

_abspath() {
    if command -v realpath >/dev/null 2>&1; then
        realpath -- "$1"
    else
        python3 - "$1" <<'PY'
import os
import sys
print(os.path.abspath(sys.argv[1]))
PY
    fi
}

_relpath() {
    if command -v realpath >/dev/null 2>&1; then
        realpath --relative-to="$2" -- "$1"
    else
        python3 - "$1" "$2" <<'PY'
import os
import sys
print(os.path.relpath(sys.argv[1], start=sys.argv[2]))
PY
    fi
}

_normalise_bool() {
    case "${1,,}" in
        1|yes|true|on) printf '1' ;;
        0|no|false|off) printf '0' ;;
        *) return 1 ;;
    esac
}

if ! exclude_hidden="$(_normalise_bool "${EXCLUDE_HIDDEN_FILES:-1}")"; then
    printf 'Error: EXCLUDE_HIDDEN_FILES must be a boolean value.\n' >&2
    exit 3
fi

# This is intentionally an allowlist. Keep unrelated data and analysis-output
# formats out unless they are explicitly opted in through SOURCE_EXTENSIONS.
default_extensions="py:pyi:pyw:pyx:pxd:c:h:cc:cpp:cxx:hh:hpp:hxx:ipp:tpp:json:jsonc:json5:sh:bash:zsh:fish:js:mjs:cjs:jsx:ts:mts:cts:tsx:java:cs:go:rs:rb:php:pl:pm:r:scala:kt:kts:swift:sql:proto:graphql:gql:xml:yaml:yml:toml:ini:cfg:conf:cmake:txt:tex:md:markdown:mdown:mkd"
default_filenames="makefile:gnumakefile:cmakelists.txt:dockerfile:meson.build:configure:jenkinsfile:vagrantfile"

source_extensions="${SOURCE_EXTENSIONS:-$default_extensions}"
source_filenames="${SOURCE_FILENAMES:-$default_filenames}"

declare -A allowed_extensions=()
declare -A allowed_filenames=()
declare -A forbidden_extensions=(
    [root]=1
)

IFS=':' read -r -a extension_items <<< "$source_extensions"
for extension in "${extension_items[@]}"; do
    extension="${extension#.}"
    extension="${extension,,}"
    [[ -z "$extension" ]] && continue
    [[ -n "${forbidden_extensions[$extension]:-}" ]] && continue
    allowed_extensions["$extension"]=1
done

IFS=':' read -r -a filename_items <<< "$source_filenames"
for filename in "${filename_items[@]}"; do
    filename="${filename,,}"
    [[ -n "$filename" ]] && allowed_filenames["$filename"]=1
done

_is_included_file() {
    local basename extension
    basename="${1##*/}"
    basename="${basename,,}"

    if [[ "$basename" == *.* ]]; then
        extension="${basename##*.}"
        [[ -z "${forbidden_extensions[$extension]:-}" ]] || return 1
    fi

    if [[ -n "${allowed_filenames[$basename]:-}" ]]; then
        return 0
    fi

    [[ "$basename" == *.* ]] || return 1
    [[ -n "${allowed_extensions[$extension]:-}" ]]
}

_language_hint() {
    local basename extension
    basename="${1##*/}"
    basename="${basename,,}"
    extension="${basename##*.}"

    case "$basename" in
        makefile|gnumakefile) printf 'makefile'; return ;;
        cmakelists.txt)       printf 'cmake'; return ;;
        dockerfile)           printf 'dockerfile'; return ;;
    esac

    case "$extension" in
        py|pyi|pyw|pyx|pxd)       printf 'python' ;;
        c|h)                       printf 'c' ;;
        cc|cpp|cxx|hh|hpp|hxx|ipp|tpp) printf 'cpp' ;;
        json|jsonc|json5)          printf 'json' ;;
        sh|bash|zsh|fish)          printf 'bash' ;;
        js|mjs|cjs|jsx)            printf 'javascript' ;;
        ts|mts|cts|tsx)            printf 'typescript' ;;
        cs)                        printf 'csharp' ;;
        rb)                        printf 'ruby' ;;
        pl|pm)                     printf 'perl' ;;
        rs)                        printf 'rust' ;;
        kt|kts)                    printf 'kotlin' ;;
        gql|graphql)               printf 'graphql' ;;
        yml|yaml)                  printf 'yaml' ;;
        ini|cfg|conf)              printf 'ini' ;;
        xml)                       printf 'xml' ;;
        txt)                       printf 'text' ;;
        tex)                       printf 'latex' ;;
        md|markdown|mdown|mkd)     printf 'markdown' ;;
        *)                         printf '%s' "$extension" ;;
    esac
}

_is_text() {
    local mime encoding
    mime="$(file -b --mime-type -- "$1" 2>/dev/null || printf '')"
    encoding="$(file -b --mime-encoding -- "$1" 2>/dev/null || printf '')"

    [[ "$encoding" != "binary" ]] || return 1
    [[ "$mime" == text/* ]] && return 0
    case "$mime" in
        application/json|application/xml|application/javascript|application/x-sh|application/x-yaml)
            return 0 ;;
    esac
    ! LC_ALL=C grep -q $'\x00' -- "$1" 2>/dev/null
}

if command -v sha256sum >/dev/null 2>&1; then
    sha_command=(sha256sum)
elif command -v shasum >/dev/null 2>&1; then
    sha_command=(shasum -a 256)
else
    printf 'Error: neither sha256sum nor shasum is available.\n' >&2
    exit 4
fi

timestamp="$(date '+%Y-%m-%dT%H%MZ' --utc)"
tag="$(python3 -c 'import uuid; print(str(uuid.uuid4())[:8])')"
default_output="${caller_dir}/${timestamp}_${tag}_source_directory_digest.txt"
output="${SUMMARY_OUT:-$default_output}"
output_abs="$(_abspath "$output")"

exclude="${EXCLUDE:-.git:node_modules:dist:build:.venv:venv:__pycache__:.mypy_cache:.pytest_cache:.ruff_cache}"
declare -A seen_exclusions=()
exclude_names=()
IFS=':' read -r -a exclude_items <<< "$exclude"
for name in "${exclude_items[@]}"; do
    [[ -z "$name" || -n "${seen_exclusions[$name]:-}" ]] && continue
    seen_exclusions["$name"]=1
    exclude_names+=("$name")
done

prune_conditions=()
for name in "${exclude_names[@]}"; do
    prune_conditions+=( -name "$name" -o )
done
if (( ${#prune_conditions[@]} )); then
    unset 'prune_conditions[${#prune_conditions[@]}-1]'
fi

file_iter() {
    if (( ${#prune_conditions[@]} )); then
        if (( exclude_hidden )); then
            find "$target_dir" \( -type d \( "${prune_conditions[@]}" \) -prune -o -path '*/.*' -prune \) -o -type f -print0
        else
            find "$target_dir" \( -type d \( "${prune_conditions[@]}" \) -prune \) -o -type f -print0
        fi
    elif (( exclude_hidden )); then
        find "$target_dir" -path '*/.*' -prune -o -type f -print0
    else
        find "$target_dir" -type f -print0
    fi
}

included_file_iter() {
    local file
    while IFS= read -r -d '' file; do
        [[ "$(_abspath "$file")" == "$output_abs" ]] && continue
        _is_included_file "$file" && printf '%s\0' "$file"
    done < <(file_iter)
}

: > "$output"
{
    printf '# Source directory digest\n\n'
    printf 'Run from: %s\n' "$caller_dir"
    printf 'Target (relative to run dir): %s\n' "$(_relpath "$(_abspath "$target_dir")" "$caller_dir")"
    printf 'Timestamp (UTC): %s\n' "$timestamp"
    printf 'Summary ID: %s\n' "$tag"
    printf 'Exclusions (directory basenames, pruned): %s\n' "$(IFS=:; printf '%s' "${exclude_names[*]}")"
    printf 'Hidden files/dirs excluded: %s\n' "$([[ "$exclude_hidden" -eq 1 ]] && printf yes || printf no)"
    printf 'Max bytes per text file: unlimited (no truncation)\n'
    printf 'Selection: allowlisted source, build, configuration, and text files; .root always excluded\n\n'
    printf '## Included file listing (relative paths)\n\n'
} >> "$output"

while IFS= read -r -d '' file; do
    _relpath "$(_abspath "$file")" "$caller_dir" >> "$output"
done < <(included_file_iter | LC_ALL=C sort -z)

{
    printf '\n\n## File inventory and contents (relative paths)\n\n'
    printf '_Note: Allowlisted text files are included in full. A mislabelled binary file is noted; its contents are omitted._\n\n'
} >> "$output"

while IFS= read -r -d '' file; do
    relative="$(_relpath "$(_abspath "$file")" "$caller_dir")"
    size="$(stat -c '%s' -- "$file" 2>/dev/null || wc -c < "$file")"
    sha="$("${sha_command[@]}" "$file" 2>/dev/null | awk '{print $1}')"
    mime="$(file -b --mime -- "$file" 2>/dev/null || printf 'unknown')"
    language="$(_language_hint "$file")"

    {
        printf '%s\n' '---'
        printf 'path: %s\n' "./${relative#./}"
        printf 'size_bytes: %s\n' "$size"
        printf 'sha256: %s\n' "${sha:-unknown}"
        printf 'mime: %s\n' "$mime"
        [[ -n "$language" ]] && printf 'language: %s\n' "$language"

        if _is_text "$file"; then
            printf 'content: full\n'
            printf '%s\n' '---'
            printf '```%s\n' "$language"
            sed 's/\r$//' -- "$file"
            printf '```\n\n'
        else
            printf 'content: omitted (binary data)\n'
            printf '%s\n\n' '---'
        fi
    } >> "$output"
done < <(included_file_iter | LC_ALL=C sort -z)

printf 'Wrote source directory digest at: %s\n' "$output" >&2
