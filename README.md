# directory digest

This repository features scripts to summarise a directory into a single text
file. The scripts record relative paths, file sizes, SHA-256 hashes, MIME data,
and the full contents of included text files without truncation. Hidden paths
and common generated directories are excluded by default.\

## `directory_digest.sh`

This creates a broad snapshot of a directory. It lists the visible directory
tree, includes every detected text file, and records metadata for binary files
while omitting their contents.

## `source_directory_digest.sh`

This creates a smaller, allowlist-based digest intended for source and
documentation review. It includes common programming languages, build files,
configuration files, plaintext files, LaTeX, and Markdown. Images, archives,
ROOT files, and other formats are excluded.

## options

Both scripts accept configuration through environment variables:

```bash
SUMMARY_OUT=digest.txt ./directory_digest.sh project_directory

EXCLUDE_HIDDEN_FILES=0 ./source_directory_digest.sh project_directory

EXCLUDE=.git:build:vendor ./directory_digest.sh project_directory

SOURCE_EXTENSIONS=py:md:tex:txt \
SOURCE_FILENAMES=makefile:dockerfile \
./source_directory_digest.sh project_directory
```
