#!/usr/bin/env bash
# publish-release.sh — publish the current version of the book to the public
# repository (https://github.com/intro-stats-rguroo/intro-stats-rguroo.github.io).
#
# Before running:
#   1. Render the whole book:   quarto render
#   2. Commit everything, including Final_output, and push to the private
#      repository as usual.
#
# Run from anywhere inside the project:
#   bash scripts/publish-release.sh                    # message: "Release: <Month Year>"
#   bash scripts/publish-release.sh "Release: Spring 2027"
#
# What it does:
#   - Public "main" branch: one new commit holding the current source files
#     (everything except Final_output). Day-to-day history stays private.
#   - Public "gh-pages" branch: one new commit holding the built website
#     (the contents of Final_output), which GitHub Pages serves at
#     https://intro-stats-rguroo.github.io/
# Nothing in your working folder is changed and no branch is switched.

set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

REMOTE=public
MSG="${1:-Release: $(LC_ALL=C date '+%B %Y')}"

if ! git diff --quiet || ! git diff --cached --quiet; then
  echo "You have uncommitted changes. Commit them (and push to the private repository) first." >&2
  exit 1
fi

git fetch -q "$REMOTE" || true

# Commit a tree on top of the given public branch, unless nothing changed.
publish() {  # publish <tree> <branch> <message>
  local tree="$1" branch="$2" msg="$3" parent
  parent=$(git rev-parse -q --verify "refs/remotes/$REMOTE/$branch" || true)
  if [ -n "$parent" ] && [ "$(git rev-parse "$parent^{tree}")" = "$tree" ]; then
    echo "  $branch: unchanged since the last release, nothing to publish."
    return
  fi
  local commit
  if [ -n "$parent" ]; then
    commit=$(git commit-tree "$tree" -p "$parent" -m "$msg")
  else
    commit=$(git commit-tree "$tree" -m "$msg")
  fi
  git push -q "$REMOTE" "$commit:refs/heads/$branch"
  echo "  $branch: published ($msg)"
}

echo "Publishing to $REMOTE ..."

# 1. Source files, without the built website folder.
src_tree=$(git ls-tree -z HEAD | grep -zv $'\tFinal_output$' | git mktree -z)
publish "$src_tree" main "$MSG"

# 2. The built website, plus the .nojekyll marker GitHub Pages needs.
site=$(git rev-parse HEAD:Final_output)
empty=$(git hash-object -w --stdin </dev/null)
site_tree=$( { git ls-tree -z "$site" | grep -zv $'\t\\.nojekyll$'; printf '100644 blob %s\t.nojekyll\0' "$empty"; } | git mktree -z)
publish "$site_tree" gh-pages "Website for $MSG"

echo "Done. The site updates at https://intro-stats-rguroo.github.io/ within a minute or two."
