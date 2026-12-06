#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
checker="$script_dir/check-git-identity.sh"

allowed_name="vlmoon99"
allowed_email="vlmoon@proton.me"
bad_name="Bad Bot"
bad_email="bot@example.com"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.name "$allowed_name"
git -C "$repo" config user.email "$allowed_email"
git -C "$repo" config commit.gpgsign false

commit_in() {
  local dir="$1" message="$2" name="${3:-$allowed_name}" email="${4:-$allowed_email}"
  GIT_AUTHOR_NAME="$name" GIT_AUTHOR_EMAIL="$email" \
    GIT_COMMITTER_NAME="$name" GIT_COMMITTER_EMAIL="$email" \
    git -C "$dir" commit -q --allow-empty -m "$message"
}

merge_in() {
  local dir="$1" rev="$2" message="$3" name="${4:-$allowed_name}" email="${5:-$allowed_email}"
  GIT_AUTHOR_NAME="$name" GIT_AUTHOR_EMAIL="$email" \
    GIT_COMMITTER_NAME="$name" GIT_COMMITTER_EMAIL="$email" \
    git -C "$dir" merge -q --no-ff "$rev" -m "$message"
}

run_check() {
  local base="$1" head="$2"
  ( cd "$repo" && bash "$checker" "$base" "$head" 2>&1 )
}

commit_in "$repo" "c0 good root"
git -C "$repo" branch a
git -C "$repo" branch b

git -C "$repo" checkout -q a
commit_in "$repo" "a1 shared, bad identity" "$bad_name" "$bad_email"
a1="$(git -C "$repo" rev-parse HEAD)"

git -C "$repo" checkout -q b
commit_in "$repo" "b1 base-only, bad identity" "$bad_name" "$bad_email"
b1="$(git -C "$repo" rev-parse HEAD)"

git -C "$repo" checkout -q a
merge_in "$repo" b "merge b1 into a (good identity)"
ma="$(git -C "$repo" rev-parse HEAD)"

git -C "$repo" checkout -q b
merge_in "$repo" "$a1" "merge a1 into b (good identity)"
mb="$(git -C "$repo" rev-parse HEAD)"

git -C "$repo" checkout -q a
commit_in "$repo" "pr good commit"
head="$(git -C "$repo" rev-parse HEAD)"

mb_count="$(git -C "$repo" merge-base --all "$mb" "$head" | wc -l | tr -d ' ')"
if [ "$mb_count" -lt 2 ]; then
  fail "fixture expected multiple merge bases, got ${mb_count}"
fi

echo "ok: fixture has ${mb_count} merge bases and bad a1/b1 in base ancestry"

if ! out="$(run_check "$mb" "$head")"; then
  fail "expected pass when bad commits are only in base ancestry: ${out}"
fi
case "$out" in
  *"passed:"*) ;;
  *) fail "expected pass message: ${out}" ;;
esac
echo "ok: base-only and shared bad commits are excluded (multiple merge bases)"

commit_in "$repo" "pr bad commit" "$bad_name" "$bad_email"
bad_head="$(git -C "$repo" rev-parse HEAD)"
set +e
out="$(run_check "$mb" "$bad_head")"
rc=$?
set -e
if [ "$rc" -eq 0 ]; then
  fail "expected nonzero exit for bad PR commit: ${out}"
fi
case "$out" in
  *"pr bad commit"*) ;;
  *) fail "offending PR commit not printed: ${out}" ;;
esac
echo "ok: bad PR commit fails and is printed"

git -C "$repo" checkout -q a
git -C "$repo" reset -q --hard "$head"
git -C "$repo" checkout -q -b side "$head"
commit_in "$repo" "side good commit"
git -C "$repo" checkout -q a
merge_in "$repo" side "merge side (bad merge identity)" "$bad_name" "$bad_email"
merge_head="$(git -C "$repo" rev-parse HEAD)"
set +e
out="$(run_check "$mb" "$merge_head")"
rc=$?
set -e
if [ "$rc" -eq 0 ]; then
  fail "expected nonzero exit for bad merge commit: ${out}"
fi
case "$out" in
  *"merge commit"*) ;;
  *) fail "bad merge commit not labelled: ${out}" ;;
esac
echo "ok: bad merge commit fails and is labelled"

git -C "$repo" checkout -q a
git -C "$repo" reset -q --hard "$head"

real_git="$(command -v git)"
shim_dir="$tmp/shim"
mkdir -p "$shim_dir"
cat > "$shim_dir/git" <<SHIM
#!/usr/bin/env bash
for arg in "\$@"; do
  if [ "\$arg" = "rev-list" ]; then
    echo "shim: simulated rev-list failure" >&2
    exit 128
  fi
done
exec "$real_git" "\$@"
SHIM
chmod +x "$shim_dir/git"

set +e
out="$( cd "$repo" && PATH="$shim_dir:$PATH" bash "$checker" "$mb" "$head" 2>&1 )"
rc=$?
set -e
if [ "$rc" -eq 0 ]; then
  fail "expected nonzero exit when git rev-list fails: ${out}"
fi
case "$out" in
  *"failed to enumerate"*) ;;
  *) fail "expected enumeration error message: ${out}" ;;
esac
echo "ok: rev-list enumeration failure exits nonzero"

echo "all check-git-identity tests passed"
