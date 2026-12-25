#!/usr/bin/env bash
# One-time setup for a repo made from this template. GitHub does not copy
# rulesets, secrets or settings from a template, so this applies them.
#
#   ./setup.sh kevin-the-llm/NEW-REPO
#
# Needs the gh CLI, signed in as an admin of the repo. Safe to run again.
set -euo pipefail

repo="${1:?usage: ./setup.sh OWNER/REPO}"
template_directory="$(cd "$(dirname "$0")" && pwd)"

# Squash merges use the PR title, which release-please reads.
apply_repo_settings() {
  echo "== Repo settings: auto-merge, squash merges, delete merged branches"
  gh api -X PATCH "repos/$repo" \
    -F allow_auto_merge=true \
    -F allow_squash_merge=true \
    -f squash_merge_commit_title=PR_TITLE \
    -f squash_merge_commit_message=COMMIT_MESSAGES \
    -F delete_branch_on_merge=true > /dev/null
}

# Creates the ruleset from its file, or updates the one with the same name.
apply_ruleset() {
  local ruleset_name="$1"
  local ruleset_file="$template_directory/.github/rulesets/$ruleset_name.json"
  local existing_id
  existing_id=$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$ruleset_name\") | .id")
  if [ -n "$existing_id" ]; then
    gh api -X PUT "repos/$repo/rulesets/$existing_id" --input "$ruleset_file" > /dev/null
    echo "== Ruleset $ruleset_name: updated"
  else
    gh api -X POST "repos/$repo/rulesets" --input "$ruleset_file" > /dev/null
    echo "== Ruleset $ruleset_name: created"
  fi
}

# A secret can be set on the repo or shared by the organization.
list_missing_secrets() {
  echo "== Secrets"
  local repo_secrets organization_secrets known_secrets secret_name
  repo_secrets=$(gh api "repos/$repo/actions/secrets?per_page=100" --jq '.secrets[].name')
  organization_secrets=$(gh api "repos/$repo/actions/organization-secrets?per_page=100" --jq '.secrets[].name')
  known_secrets="$repo_secrets"$'\n'"$organization_secrets"
  for secret_name in \
    CLAUDE_CODE_OAUTH_TOKEN \
    MERGE_BOT_CLIENT_ID MERGE_BOT_PRIVATE_KEY \
    SECURITY_BOT_CLIENT_ID SECURITY_BOT_PRIVATE_KEY \
    RELEASE_BOT_CLIENT_ID RELEASE_BOT_PRIVATE_KEY \
    ANDROID_SIGNING_KEYSTORE_BASE64 ANDROID_SIGNING_STORE_PASSWORD \
    ANDROID_SIGNING_KEY_ALIAS ANDROID_SIGNING_KEY_PASSWORD; do
    if grep -qx "$secret_name" <<< "$known_secrets"; then
      echo "   ok      $secret_name"
    else
      echo "   MISSING $secret_name"
    fi
  done
  echo "   Add a missing one with: gh secret set NAME -R $repo"
}

main() {
  apply_repo_settings
  apply_ruleset protect-main
  apply_ruleset ci-checks
  apply_ruleset protect-release-branches
  list_missing_secrets
  echo "== By hand: install the merge, security and release bots on $repo."
}

main
