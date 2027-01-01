#!/bin/bash
# Report a dispatched run on the pull requests it builds, as a commit status
# on each one's head: GitHub shows a dispatched run on no pull request, not
# even one of this repository whose head it built.  Those are the module
# pull requests in REPOS, and this repository's own when the run is on the
# branch of an open one.
#
#   pr-status.sh pending|success|failure|error
#
# Takes from the environment:
#   REPOS      the workflow's repos input; each module=URL#refs/pull/N/merge
#              word whose URL is on github.com gets a status
#   REPO, BRANCH, SHA
#              this repository, the branch the run is on and the commit it
#              built: SHA gets a status when BRANCH has an open pull request
#   HEADS      for the final state: the heads that pending wrote to
#              $GITHUB_OUTPUT, so the result lands on the commits marked
#              pending even if a pull request moved on during the run
#   BUILD_RUNNER  the dispatch's runner label, for separate host checks
#   MAKE_ARGS  the run's make arguments, for separate target checks
#   RUN_URL    the link the status points to
#   GH_TOKEN   a token that may write commit statuses in the module repos;
#              without one the script only says so
#
# A status that cannot be written is a warning, never a failed run.
set -euo pipefail
state=$1

[ -n "$GH_TOKEN" ] || { echo "::notice::no PR_STATUS_TOKEN: not reporting on the module pull requests"; exit 0; }

# Keep the existing default Linux check. Put other runner labels before
# the make arguments so they survive GitHub's 100-character limit.
context=toolchain
if [ "${BUILD_RUNNER:-ubuntu-24.04}" != ubuntu-24.04 ]; then
	context="$context [$BUILD_RUNNER]"
fi
context=$(printf '%.100s' "$context${MAKE_ARGS:+ (make $MAKE_ARGS)}")
case $state in
pending) description="running" ;;
success) description="passed" ;;
failure) description="failed" ;;
*) description="did not finish" ;;
esac

# repo#pr=sha for each pull request in REPOS
heads() {
	for spec in ${REPOS-}; do
		ref=${spec#*=}
		url=${ref%%#*}
		want=${ref##*#}
		case "$url#$want" in
		https://github.com/*/*#refs/pull/*/merge) ;;
		*) continue ;;
		esac
		repo=${url#https://github.com/}
		repo=${repo%.git}
		pr=${want#refs/pull/}
		pr=${pr%/merge}
		sha=$(gh api "repos/$repo/pulls/$pr" --jq .head.sha) || { echo "::warning::$repo#$pr: cannot read its head" >&2; continue; }
		echo "$repo#$pr=$sha"
	done

	# this repository's own pull request for the run's branch: the commit
	# the run built, not the head now, which a later push may have moved
	[ -n "${REPO-}" ] && [ -n "${BRANCH-}" ] && [ -n "${SHA-}" ] || return 0
	pr=$(gh api "repos/$REPO/pulls?state=open&head=${REPO%%/*}:$BRANCH" --jq '.[0].number // empty') ||
		{ echo "::warning::$REPO: cannot look up a pull request for $BRANCH" >&2; return 0; }
	[ -z "$pr" ] || echo "$REPO#$pr=$SHA"
}

if [ "$state" = pending ]; then
	HEADS=$(heads | tr '\n' ' ')
	echo "heads=$HEADS" >> "${GITHUB_OUTPUT:-/dev/null}"
fi

for head in ${HEADS-}; do
	sha=${head#*=}
	repo=${head%%#*}
	gh api -X POST "repos/$repo/statuses/$sha" -f state="$state" -f context="$context" \
		-f description="$description" -f target_url="$RUN_URL" > /dev/null &&
		echo "${head%%=*} ($sha): $state" ||
		echo "::warning::${head%%=*}: cannot write its status"
done
exit 0
