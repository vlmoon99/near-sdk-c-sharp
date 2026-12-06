#!/usr/bin/env bash
set -euo pipefail

ALLOWED_NAME="vlmoon99"
ALLOWED_EMAIL="vlmoon@proton.me"

if [ "$#" -ne 2 ]; then
  echo "usage: $(basename "$0") <base-ref> <head-ref>" >&2
  exit 2
fi

base="$1"
head="$2"

range="${base}..${head}"

if ! commits="$(git rev-list --reverse "$range")"; then
  echo "error: failed to enumerate commits in ${range}" >&2
  exit 2
fi

total=0
offenders=0

while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  total=$((total + 1))

  author_name="$(git show -s --format=%an "$sha")"
  author_email="$(git show -s --format=%ae "$sha")"
  committer_name="$(git show -s --format=%cn "$sha")"
  committer_email="$(git show -s --format=%ce "$sha")"
  subject="$(git show -s --format=%s "$sha")"
  parents="$(git show -s --format=%P "$sha")"

  parent_count=0
  for _ in $parents; do
    parent_count=$((parent_count + 1))
  done

  reasons=""
  if [ "$author_name" != "$ALLOWED_NAME" ]; then
    reasons="${reasons} author-name='${author_name}'"
  fi
  if [ "$author_email" != "$ALLOWED_EMAIL" ]; then
    reasons="${reasons} author-email='${author_email}'"
  fi
  if [ "$committer_name" != "$ALLOWED_NAME" ]; then
    reasons="${reasons} committer-name='${committer_name}'"
  fi
  if [ "$committer_email" != "$ALLOWED_EMAIL" ]; then
    reasons="${reasons} committer-email='${committer_email}'"
  fi

  if [ -n "$reasons" ]; then
    offenders=$((offenders + 1))
    kind="commit"
    if [ "$parent_count" -gt 1 ]; then
      kind="merge commit"
    fi
    echo "FAIL ${sha} (${kind}):${reasons}"
    echo "     subject:   ${subject}"
    echo "     author:    ${author_name} <${author_email}>"
    echo "     committer: ${committer_name} <${committer_email}>"
  fi
done <<< "$commits"

if [ "$offenders" -gt 0 ]; then
  echo
  echo "Git identity check failed: ${offenders} of ${total} commit(s) in ${range} are not '${ALLOWED_NAME} <${ALLOWED_EMAIL}>'."
  exit 1
fi

echo "Git identity check passed: ${total} commit(s) in ${range} all use '${ALLOWED_NAME} <${ALLOWED_EMAIL}>'."
