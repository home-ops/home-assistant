#!/usr/bin/env bash
# Commits the vulnerability summary to main. Through GitHub's API, so that GitHub signs the commit.
set -euo pipefail

for attempt in 1 2 3; do
  head=$(gh api "repos/${GITHUB_REPOSITORY}/git/ref/heads/main" --jq .object.sha)
  if jq -n --arg repo "$GITHUB_REPOSITORY" --arg head "$head" \
    --arg md "$(base64 -w0 reports/trivy.md)" --arg json "$(base64 -w0 reports/trivy.json)" '{
      query: "mutation($i: CreateCommitOnBranchInput!) { createCommitOnBranch(input: $i) { commit { oid } } }",
      variables: {i: {
        branch: {repositoryNameWithOwner: $repo, branchName: "main"},
        expectedHeadOid: $head,
        message: {headline: "docs: update the vulnerability report"},
        fileChanges: {additions: [
          {path: "reports/trivy.md", contents: $md},
          {path: "reports/trivy.json", contents: $json}
        ]}
      }}}' | gh api graphql --input - --jq .data.createCommitOnBranch.commit.oid; then
    exit 0
  fi
  echo "main moved while committing (attempt $attempt)" >&2
  sleep 2
done
exit 1
