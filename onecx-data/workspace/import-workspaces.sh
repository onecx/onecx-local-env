#!/usr/bin/env bash
#
# Import Workspaces from file for Tenant
#
# $1 => tenant
# $2 => verbose   (true|false)
#

set -euo pipefail

# shellcheck source=../../constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../constants.sh"


#################################################################
# files which have tenant as prefix
tenant_files=$(for f in "${1}"_*.json; do
  if [[ -e "$f" && "$f" != *menu* ]]; then printf '%s\n' "$f"; fi
done)
SKIP_MSG=""
if [[ -z "$tenant_files" ]]; then
  SKIP_MSG=" ==>${RED} skipping${NC}: no tenant files found for workspace import"
fi

printf '%b\n' "$OLE_LINE_PREFIX${CYAN}Importing Workspaces via ExIm (operator => remove + create)${NC}\t$SKIP_MSG"


#################################################################
# operate on found files
for entry in $tenant_files
do
  filename=$(basename "$entry")
  filename=$(printf '%s' "$filename" | cut -d '.' -f 1)
  workspace=$(printf '%s' "$filename" | cut -d '_' -f 2)
  
  url="http://onecx-workspace-svc/exim/v1/workspace/operator"
  params=(--write-out '%{http_code}' --silent --output /dev/null -X POST)
  if [[ "$OLE_SECURITY_AUTH_ENABLED" == "true" ]]; then
    status_code=$(curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -H "$OLE_HEADER_AUTH_TOKEN" -H "$OLE_HEADER_APM_TOKEN" -d "@$entry" "$url")
  else
    status_code=$(curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -d "@$entry" "$url")
  fi

  if [[ "$status_code" =~ (200|201)$  ]]; then
    if [[ "${2:-}" == "true" ]]; then
      printf '    %b\n' "status: ${GREEN}$status_code${NC}, workspace: $workspace"
    fi
  else
    printf '    %b\n' "${RED}status: $status_code, workspace: $workspace ${NC}"
  fi
done
