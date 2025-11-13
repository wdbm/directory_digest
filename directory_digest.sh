#!/bin/bash
set -euo pipefail

################################################################################
#                                                                              #
# indigest_download                                                            #
#                                                                              #
################################################################################
#                                                                              #
# LICENCE INFORMATION                                                          #
#                                                                              #
# This program summarises a directory into a single text file. It records only #
# relative paths (relative to where this script is invoked). It includes the   #
# contents of text files in full with truncation disabled while omitting the   #
# contents of binary files (images etc.). It writes the output file at the     #
# working directory of the caller. There are optional user overrides to        #
# exclude hidden files and directories. By default, weight file directories of #
# HHARD are excluded by hardcoding.
#                                                                              #
# copyright (C) 2025 Will Breaden Madden, wbm@protonmail.ch                    #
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

version="2025-11-13T1506Z"

# Exclude hidden files and directories (dotfiles) by default
# (accept 1/0, yes/no, true/false AND on/off).
: "${EXCLUDE_HIDDEN_FILES:=1}"
case "${EXCLUDE_HIDDEN_FILES,,}" in
    1|yes|true|on) EXCLUDE_HIDDEN_FILES=1 ;;
    0|no|false|off) EXCLUDE_HIDDEN_FILES=0 ;;
    *) EXCLUDE_HIDDEN_FILES=1 ;;
esac

# Exclude a list of directories.
declare -a EXCLUDE_DIRS
EXCLUDE_DIRS=("${EXCLUDE_DIRS[@]-}")
EXCLUDE_DIRS+=(
)

usage(){
    echo "Usage: $0 <absolute or relative path>"
    echo "Creates a single text summary file at the working directory where the script is run."
}

if [[ "${1-}" == "-h" || "${1-}" == "--help" || "${#}" -ne 1 ]]; then
    usage
    if [[ "${#}" -eq 1 && ( "${1-}" == "-h" || "${1-}" == "--help" ) ]]; then
        exit 0
    else
        exit 1
    fi
fi

caller_dir="$(pwd)"
target_dir="${1}"

if [[ ! -d "${target_dir}" ]]; then
    echo "Error: not a directory: ${target_dir}" >&2
    exit 2
fi

_ts(){
    date "+%Y-%m-%dT%H%MZ" --utc
}

_tag(){
    python3 -c "import uuid; print(str(uuid.uuid4())[:8])"
}

_abspath(){
    if command -v realpath >/dev/null 2>&1; then
        realpath "$1"
    else
        python3 - "$1" << 'PY'
import os, sys
print(os.path.abspath(sys.argv[1]))
PY
    fi
}

_relpath(){
    local abs base
    abs="${1}"
    base="${2}"
    if command -v realpath >/dev/null 2>&1; then
        realpath --relative-to="${base}" "${abs}"
    else
        python3 - "$abs" "$base" << 'PY'
import os, sys
print(os.path.relpath(sys.argv[1], start=sys.argv[2]))
PY
    fi
}

_lang_hint(){
    local f="${1##*/}"
    case "${f,,}" in
        *.c|*.h)                     printf "c" ;;
        *.cpp|*.cc|*.cxx|*.hpp|*.hh) printf "cpp" ;;
        *.cs)                        printf "csharp" ;;
        *.css|*.scss)                printf "css" ;;
        *.go)                        printf "go" ;;
        *.html|*.htm)                printf "html" ;;
        *.ini|*.cfg)                 printf "ini" ;;
        *.java)                      printf "java" ;;
        *.js)                        printf "javascript" ;;
        *.json)                      printf "json" ;;
        *.m)                         printf "matlab" ;;
        *.md)                        printf "markdown" ;;
        *.php)                       printf "php" ;;
        *.pl)                        printf "perl" ;;
        *.py)                        printf "python" ;;
        *.r)                         printf "r" ;;
        *.rb)                        printf "ruby" ;;
        *.rs)                        printf "rust" ;;
        *.sh|*.bash)                 printf "bash" ;;
        *.sql)                       printf "sql" ;;
        *.svg|*.xml)                 printf "xml" ;;
        *.tex)                       printf "latex" ;;
        *.toml)                      printf "toml" ;;
        *.ts)                        printf "typescript" ;;
        *.txt|*.log)                 printf "text" ;;
        *.yml|*.yaml)                printf "yaml" ;;
        dockerfile)                  printf "dockerfile" ;;
        makefile)                    printf "makefile" ;;
        *)                           printf "" ;;
    esac
}

# Text detection: prefer MIME type and encoding from `file`; fall back
# to a NUL-byte check.
_is_text(){
    local mt enc
    mt=$(file -b --mime-type -- "$1" 2>/dev/null || echo "")
    enc=$(file -b --mime-encoding -- "$1" 2>/dev/null || echo "")
    if [[ "${enc}" == "binary" ]]; then
        return 1
    fi
    if [[ "${mt}" == text/* ]]; then
        return 0
    fi
    case "${mt}" in
        application/json|application/xml|application/javascript|application/x-sh|application/x-yaml|application/x-troff-man|application/x-tex|application/x-httpd-php)
            return 0 ;;
    esac
    if LC_ALL=C grep -q $'\x00' -- "$1" 2>/dev/null; then
        return 1
    fi
    return 0
}

# SHA-256 command
if command -v sha256sum >/dev/null 2>&1; then
    sha_cmd="sha256sum"
elif command -v shasum >/dev/null 2>&1; then
    sha_cmd="shasum -a 256"
else
    echo "Error: neither sha256sum nor shasum is available." >&2
    exit 3
fi

# Defaults and options
ts="$(_ts)"
tag="$(_tag)"
default_name="${ts}_${tag}_directory_summary.txt"
out="${SUMMARY_OUT:-${caller_dir}/${default_name}}"
out_abs="$(_abspath "${out}")"

exclude_defaults=".git:node_modules:dist:build:.venv:__pycache__:.mypy_cache:.pytest_cache"

# Start with ${EXCLUDE} if set, else defaults
exclude="${EXCLUDE:-${exclude_defaults}}"

# Append EXCLUDE_DIRS array entries to the colon-separated list
if (( ${#EXCLUDE_DIRS[@]} > 0 )); then
    for d in "${EXCLUDE_DIRS[@]}"; do
        [[ -n "${d}" ]] && exclude="${exclude}:${d}"
    done
fi

# Deduplicate and normalise the colon-separated list
declare -A _seen_ex
_normalised_ex=()
IFS=':' read -r -a _ex_arr_all <<< "${exclude}"
for name in "${_ex_arr_all[@]}"; do
    [[ -z "${name}" ]] && continue
    if [[ -z "${_seen_ex[${name}]:-}" ]]; then
        _seen_ex["${name}"]=1
        _normalised_ex+=("${name}")
    fi
done
exclude="$(IFS=:; printf '%s' "${_normalised_ex[*]}")"

# Build prune expression from the final exclude set
prune_conds=()
IFS=':' read -r -a _ex_arr <<< "${exclude}"
for name in "${_ex_arr[@]}"; do
    [[ -z "${name}" ]] && continue
    prune_conds+=( -name "${name}" -o )
done
if (( ${#prune_conds[@]} >= 1 )); then
    last=$(( ${#prune_conds[@]} - 1 ))
    unset "prune_conds[${last}]"
fi

# Header
: > "${out}"
{
    printf "# Directory digest\n\n"
    printf "Run from: %s\n" "${caller_dir}"
    printf "Target (relative to run dir): %s\n" "$(_relpath "$(_abspath "${target_dir}")" "${caller_dir}")"
    printf "Timestamp (UTC): %s\n" "${ts}"
    printf "Summary ID: %s\n" "${tag}"
    printf "Exclusions (directory basenames, pruned): %s\n" "${exclude}"
    printf "Hidden files/dirs excluded: %s\n" "$([[ "${EXCLUDE_HIDDEN_FILES}" -eq 1 ]] && echo yes || echo no)"
    printf "Max bytes per text file: unlimited (no truncation)\n"
    printf "\n"
} >> "${out}"

# Directory listing (relative)
{
    printf "## Directory listing (relative paths)\n\n"
    if (( ${#prune_conds[@]} )); then
        if [[ "${EXCLUDE_HIDDEN_FILES}" -eq 1 ]]; then
            find "${target_dir}" \( -type d \( "${prune_conds[@]}" \) -prune -o -path '*/.*' -prune \) -o -print \
            | while IFS= read -r p; do _relpath "$(_abspath "${p}")" "${caller_dir}"; done \
            | LC_ALL=C sort
        else
            find "${target_dir}" \( -type d \( "${prune_conds[@]}" \) -prune \) -o -print \
            | while IFS= read -r p; do _relpath "$(_abspath "${p}")" "${caller_dir}"; done \
            | LC_ALL=C sort
        fi
    else
        if [[ "${EXCLUDE_HIDDEN_FILES}" -eq 1 ]]; then
            find "${target_dir}" -path '*/.*' -prune -o -print \
            | while IFS= read -r p; do _relpath "$(_abspath "${p}")" "${caller_dir}"; done \
            | LC_ALL=C sort
        else
            find "${target_dir}" -print \
            | while IFS= read -r p; do _relpath "$(_abspath "${p}")" "${caller_dir}"; done \
            | LC_ALL=C sort
        fi
    fi
    printf "\n\n"
} >> "${out}"

# File inventory and contents
{
    printf "## File inventory and contents (relative paths)\n\n"
    printf "_Note: Image and binary files are noted; their contents are omitted. Text files are included in full._\n\n"
} >> "${out}"

# Enumerate files (skip the output file itself if it is in the target)
file_iter(){
    if (( ${#prune_conds[@]} )); then
        if [[ "${EXCLUDE_HIDDEN_FILES}" -eq 1 ]]; then
            find "${target_dir}" \( -type d \( "${prune_conds[@]}" \) -prune -o -path '*/.*' -prune \) -o -type f -print0
        else
            find "${target_dir}" \( -type d \( "${prune_conds[@]}" \) -prune \) -o -type f -print0
        fi
    else
        if [[ "${EXCLUDE_HIDDEN_FILES}" -eq 1 ]]; then
            find "${target_dir}" -path '*/.*' -prune -o -type f -print0
        else
            find "${target_dir}" -type f -print0
        fi
    fi
}

file_iter | while IFS= read -r -d '' f; do
    if [[ "$(_abspath "${f}")" == "${out_abs}" ]]; then
        continue
    fi

    rel="$(_relpath "$(_abspath "${f}")" "${caller_dir}")"

    # Metadata
    if size=$(stat -c '%s' -- "${f}" 2>/dev/null); then :; else size=$(wc -c < "${f}" 2>/dev/null || echo 0); fi
    sha="$(${sha_cmd} "${f}" 2>/dev/null | awk '{print $1}')"
    mime="$(file -b --mime -- "${f}" 2>/dev/null || echo "unknown")"

    # Determine if text first, then language
    if _is_text "${f}"; then
        lang="$(_lang_hint "${f}")"
        is_text=1
    else
        lang=""
        is_text=0
    fi

    if (( is_text )); then
        {
            printf '%s\n' '---'
            printf 'path: %s\n' "./${rel#./}"
            printf 'size_bytes: %s\n' "${size}"
            printf 'sha256: %s\n' "${sha:-unknown}"
            printf 'mime: %s\n' "${mime}"
            [[ -n "${lang}" ]] && printf 'language: %s\n' "${lang}"
            printf 'content: full\n'
            printf '%s\n' '---'
        } >> "${out}"

        if [[ -n "${lang}" ]]; then
            printf '```%s\n' "${lang}" >> "${out}"
        else
            printf '```\n' >> "${out}"
        fi
        sed 's/\r$//' -- "${f}" >> "${out}"
        printf '```\n\n' >> "${out}"
    else
        {
            printf '%s\n' '---'
            printf 'path: %s\n' "./${rel#./}"
            printf 'size_bytes: %s\n' "${size}"
            printf 'sha256: %s\n' "${sha:-unknown}"
            printf 'mime: %s\n' "${mime}"
            printf 'content: omitted\n'
            printf '%s\n\n' '---'
        } >> "${out}"
    fi
done

echo "Wrote directory summary at: ${out}" >&2
