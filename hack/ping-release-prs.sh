#!/usr/bin/env bash
# Copyright 2026 The cert-manager Authors.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# ping-release-prs.sh
#
# For each PR in the release, checks whether a ping referencing the specified
# release has already been posted. If not, posts one. Also follows
# closing-issue links and pings those reporters where not yet done.
#
# By default the PRs are the ones listed in the GitHub release description.
# Pass PR numbers to ping a different set.
#
# Cherry-pick PRs ("cherry-pick of #N" in the body) are resolved to the
# original PR. A patch release lists its release-branch PRs, and the pings
# land on the original PR and its issues.
#
# Self-reported issues (where the issue reporter is the same as the PR author)
# are skipped, because the reporter is already mentioned on the PR.
# Maintainers are pinged like everyone else: we all need to test pre-releases.
#
# For a pre-release, the comment includes the Helm install command. Pass
# --feedback-url to ask people to report their results in one place.
#
# Idempotent: safe to run multiple times; already-pinged PRs and issues are
# skipped.
#
# Usage:
#   ping-release-prs.sh --release v1.21.0-beta.0 --dry-run
#   ping-release-prs.sh --release v1.21.0-beta.0
#   ping-release-prs.sh --release v1.21.0-beta.0 PR1 PR2 ...
#   ping-release-prs.sh --release v1.21.0-beta.0 --repo cert-manager/cert-manager PR1 PR2 ...
#   ping-release-prs.sh --release v1.21.0-beta.0 --dry-run PR1 PR2 ...
#   ping-release-prs.sh --release v1.21.0-beta.0 --feedback-url https://github.com/cert-manager/cert-manager/issues/NNNN PR1 PR2 ...
#   ping-release-prs.sh --release v1.21.0-beta.0 --skip-authors user1,user2 PR1 PR2 ...
#
# Requirements: gh (GitHub CLI), jq

set -euo pipefail

RELEASE=""
REPO="cert-manager/cert-manager"
DRY_RUN=false
SKIP_AUTHORS=""
FEEDBACK_URL=""

usage() {
  cat <<EOF
Usage: $0 --release VERSION [--repo OWNER/REPO] [--dry-run] [--feedback-url URL] [--skip-authors USER,...] [PR...]

  PR...               PR numbers to ping; default: the PRs in the GitHub release description

  --release VERSION   Release tag to reference (e.g. v1.21.0-beta.0)
  --repo OWNER/REPO   GitHub repository (default: cert-manager/cert-manager)
  --dry-run           Print what would be posted without posting anything
  --feedback-url URL  Ask people to report their results at URL (e.g. the release tracking issue)
  --skip-authors LIST Comma-separated GitHub logins whose PRs are not pinged
  --help              Show this help
EOF
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --release)  RELEASE="$2";  shift 2 ;;
    --repo)     REPO="$2";     shift 2 ;;
    --dry-run)  DRY_RUN=true;  shift   ;;
    --skip-authors) SKIP_AUTHORS=",$2,"; shift 2 ;;
    --feedback-url) FEEDBACK_URL="$2"; shift 2 ;;
    --help|-h)  usage ;;
    *)          break ;;
  esac
done

if [[ -z "$RELEASE" ]]; then
  echo "Error: --release is required" >&2
  usage
fi

RELEASE_URL="https://github.com/${REPO}/releases/tag/${RELEASE}"
ORG="${REPO%%/*}"

# Fail early if the release does not exist, and pick the wording to match.
release_json=$(gh release view "$RELEASE" --repo "$REPO" --json isPrerelease,body)
if [[ "$(jq -r .isPrerelease <<<"$release_json")" == "true" ]]; then
  RELEASE_KIND="pre-release"
else
  RELEASE_KIND="release"
fi

# With no PR numbers given, take them from the GitHub release description,
# where each changelog entry ends with "(#1234, @author)".
if [[ $# -eq 0 ]]; then
  mapfile -t prs < <(jq -r .body <<<"$release_json" \
    | grep -oE '\(#[0-9]+, @[A-Za-z0-9-]+(\[bot\])?\)' \
    | sed -E 's/^\(#([0-9]+),.*/\1/' | sort -un)
  if [[ ${#prs[@]} -eq 0 ]]; then
    echo "Error: no \"(#1234, @author)\" entries in the ${RELEASE} release description; pass the PR numbers instead" >&2
    exit 1
  fi
  echo "Found ${#prs[@]} PRs in the ${RELEASE} release description."
  set -- "${prs[@]}"
fi

EXTRA=""
if [[ "$RELEASE_KIND" == "pre-release" ]]; then
  EXTRA="

To install it with Helm: \`helm install cert-manager oci://quay.io/jetstack/charts/cert-manager --version ${RELEASE} --namespace cert-manager --create-namespace --set crds.enabled=true\`"
fi
if [[ -n "$FEEDBACK_URL" ]]; then
  EXTRA="${EXTRA}

Please report what you find, whether it works or not, in ${FEEDBACK_URL}."
fi

# has_ping NUMBER
# Returns 0 (true) if any comment on the issue/PR already links to the release.
# Match the closing ")" of the Markdown link too: the v1.22.0 URL is a prefix of
# the v1.22.0-beta.0 URL, so a bare substring match treats beta pings as final ones.
has_ping() {
  local number="$1"
  local count
  count=$(gh api "repos/${REPO}/issues/${number}/comments?per_page=100" \
    --jq "[.[] | select(.body | contains(\"${RELEASE_URL})\"))] | length")
  [[ "$count" -gt 0 ]]
}

# post_comment NUMBER BODY
post_comment() {
  local number="$1"
  local body="$2"
  if "$DRY_RUN"; then
    echo "    [DRY RUN] would post:"
    echo "$body" | sed 's/^/      /'
  else
    local id
    id=$(gh api "repos/${REPO}/issues/${number}/comments" \
      -f body="$body" --jq '.id')
    echo "    posted comment ${id}"
    # Stay well under GitHub's secondary rate limit for content creation.
    sleep 2
  fi
}

for pr in "$@"; do
  # Follow a cherry-pick PR to the PR it was picked from.
  original=$(gh pr view "$pr" --repo "$REPO" --json body \
    --jq '[.body | scan("(?i)cherry-pick of #([0-9]+)")[]] | first // empty')
  if [[ -n "$original" ]]; then
    echo "PR #${pr} is a cherry-pick of #${original}"
    pr="$original"
  fi
  echo "PR #${pr}"

  # Fetch PR author and linked closing issues in one call.
  # GraphQL, because gh < 2.47 does not support --json closingIssuesReferences.
  pr_data=$(gh api graphql -F owner="${ORG}" -F name="${REPO#*/}" -F number="$pr" -f query='
    query($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        pullRequest(number: $number) {
          author { login __typename }
          closingIssuesReferences(first: 20) { nodes { number } }
        }
      }
    }' --jq '.data.repository.pullRequest | {author: .author.login, is_bot: (.author.__typename == "Bot"), issues: [.closingIssuesReferences.nodes[].number]}')

  pr_author=$(echo "$pr_data" | jq -r '.author')
  pr_is_bot=$(echo "$pr_data" | jq -r '.is_bot')

  if [[ "$SKIP_AUTHORS" == *",${pr_author},"* ]]; then
    echo "  authored by @${pr_author}, in --skip-authors — skipping PR ping"
    pr_skipped=true
  else
    pr_skipped=false
  fi

  # Build the @mention for non-bot authors.
  if [[ "$pr_is_bot" == "true" ]] || [[ "$pr_author" == *"[bot]"* ]]; then
    pr_mention=""
  else
    pr_mention="@${pr_author} "
  fi

  # Ping the PR itself.
  if "$pr_skipped"; then
    :
  elif has_ping "$pr"; then
    echo "  already pinged — skipping"
  else
    pr_body="${pr_mention}This change has been included in [${RELEASE}](${RELEASE_URL}), which is now published.

If you are able to install the ${RELEASE_KIND} and verify that the change works as expected in your environment, that would be much appreciated. Thank you for the contribution.${EXTRA}"
    echo "  pinging PR"
    post_comment "$pr" "$pr_body"
  fi

  # Ping linked closing issues.
  mapfile -t issues < <(echo "$pr_data" | jq -r '.issues[]')
  for issue in "${issues[@]+"${issues[@]}"}"; do
    echo "  Issue #${issue}"

    issue_reporter=$(gh issue view "$issue" --repo "$REPO" \
      --json author --jq '.author.login')

    # Skip self-reported issues and issues reported by maintainers.
    if [[ "$issue_reporter" == "$pr_author" ]]; then
      echo "    self-reported by @${issue_reporter} — skipping"
      continue
    fi

    if has_ping "$issue"; then
      echo "    already pinged — skipping"
    else
      issue_body="@${issue_reporter} The fix or feature you requested has been included in [${RELEASE}](${RELEASE_URL}), which is now published.

If you are able to install the ${RELEASE_KIND} and verify that it addresses your use case, that would be much appreciated.${EXTRA}"
      echo "    pinging @${issue_reporter}"
      post_comment "$issue" "$issue_body"
    fi
  done
done

echo "Done."
