#!/usr/bin/env bash
#
# Import AI Data (Provider, Model, Tool, Agent) from files
#
# $1 => tenant
# $2 => verbose   (true|false)
#

# shellcheck source=../../constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../constants.sh"

readonly SUB_PREFIX="    - "

params=(--write-out '%{http_code}' --silent -X POST)
ai_config_file="../../ai-config"
api_key_file="../../api-key"

#################################################################
# files which have tenant as prefix
provider_file="${1}_provider.json"
model_file="${1}_model.json"
tool_file="${1}_tool.json"
agent_file="${1}_agent.json"

SKIP_MSG=""
if [[ ! -f "$provider_file" ]]; then
  SKIP_MSG="==> ${RED} skipping${NC}: Provider file not found for tenant ${GREEN}${1}${NC}"
fi
if [[ ! -f "$model_file" ]]; then
  SKIP_MSG="==> ${RED} skipping${NC}: Model file not found for tenant ${GREEN}${1}${NC}"
fi
if [[ ! -f "$tool_file" ]]; then
  SKIP_MSG="==> ${RED} skipping${NC}: Tool file not found for tenant ${GREEN}${1}${NC}"
fi
if [[ ! -f "$agent_file" ]]; then
  SKIP_MSG="==> ${RED} skipping${NC}: Agent file not found for tenant ${GREEN}${1}${NC}"
fi


#################################################################
# Read config from ai-config file or fall back to legacy api-key file
CONFIG_SOURCE=""
apiKey=""
llmUrl=""
providerType=""
modelIdentifier=""

if [[ -z "$SKIP_MSG" ]]; then
  if [[ -f "$ai_config_file" ]]; then
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
      # Strip leading/trailing whitespace and skip comments/empty lines
      key=$(echo "$key" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
      value=$(echo "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
      [[ -z "$key" || "$key" == \#* ]] && continue
      case "$key" in
        apiKey)           apiKey="$value" ;;
        llmUrl)           llmUrl="$value" ;;
        type)             providerType="$value" ;;
        modelIdentifier)  modelIdentifier="$value" ;;
      esac
    done < "$ai_config_file"
    CONFIG_SOURCE="ai-config file"
  elif [[ -f "$api_key_file" ]]; then
    # Legacy: read API key from api-key file
    apiKey=$(sed 's/^[[:space:]]*//;s/[[:space:]]*$//' "$api_key_file")
    if [[ -n "$apiKey" ]]; then
      CONFIG_SOURCE="api-key file (legacy)"
    else
      printf '%b\n' "${YELLOW}  API Key file is empty${NC}"
    fi
  fi
fi

#################################################################
# Check and go ahead or skip
printf '%b\t%b\n' "${CYAN}  * Importing AI data${NC}" "${SKIP_MSG}"

if [[ -n "$SKIP_MSG" ]]; then
  exit 0
fi

#################################################################
# Prompt user for missing values

# Provider Type
if [[ -z "$providerType" ]]; then
  printf "    Select the AI Provider type by entering a number between 1-3:\n"
  printf "      1) ANTHROPIC\n"
  printf "      2) OPENAI\n"
  printf "      3) OLLAMA\n"
  read -r -p "    > " type_choice
  case "$type_choice" in
    1) providerType="ANTHROPIC" ;;
    2) providerType="OPENAI" ;;
    3) providerType="OLLAMA" ;;
    *) printf '%b\n' "${RED}${SUB_PREFIX}Invalid selection. Skipping import.${NC}"; exit 0 ;;
  esac
  CONFIG_SOURCE="${CONFIG_SOURCE:+${CONFIG_SOURCE}, }user input"
fi

# LLM URL
if [[ -z "$llmUrl" ]]; then
  printf "    Enter the LLM URL for the AI Provider (or leave empty to skip the import):\n"
  read -r -p "    > " llmUrl
  CONFIG_SOURCE="${CONFIG_SOURCE:+${CONFIG_SOURCE}, }user input"
fi

if [[ -z "$llmUrl" ]]; then
  printf '%b\n' "${YELLOW}${SUB_PREFIX}Skipping import ==> no LLM URL provided${NC}"
  exit 0
fi

# Model Identifier
if [[ -z "$modelIdentifier" ]]; then
  printf "    Enter the Model Identifier (or leave empty to skip the import):\n"
  read -r -p "    > " modelIdentifier
  CONFIG_SOURCE="${CONFIG_SOURCE:+${CONFIG_SOURCE}, }user input"
fi

if [[ -z "$modelIdentifier" ]]; then
  printf '%b\n' "${YELLOW}${SUB_PREFIX}Skipping import ==> no Model Identifier provided${NC}"
  exit 0
fi

# API Key
if [[ -z "$apiKey" ]]; then
  printf "    Enter the API Key for the AI Provider (or leave empty to skip the import):\n"
  read -r -p "    > " apiKey
  CONFIG_SOURCE="${CONFIG_SOURCE:+${CONFIG_SOURCE}, }user input"
fi

if [[ -z "$apiKey" ]]; then
  printf '%b\n' "${YELLOW}${SUB_PREFIX}Skipping import ==> no API Key provided${NC}"
  exit 0
fi

printf '%b\n' "${CYAN}${SUB_PREFIX}Config read from: ${GREEN}${CONFIG_SOURCE}${NC}"


#################################################################
# Step 1: Import Provider and capture its response
printf '%b\n' "${CYAN}${SUB_PREFIX}Importing Provider${NC}"
url="http://onecx-ai-provider-svc/internal/providers"
response_output=$(mktemp)
status_output=$(mktemp)

# Prepare provider file with API Key, LLM URL, and type
provider_temp=$(mktemp)
if command -v jq &> /dev/null; then
  jq ".apiKey = \"$apiKey\" | .llmUrl = \"$llmUrl\" | .type = \"$providerType\"" "$provider_file" > "$provider_temp"
else
  printf '%b\n' "${RED}${SUB_PREFIX}jq not found, cannot update Provider with config values${NC}"
  exit 1
fi

if [[ $OLE_SECURITY_AUTH_ENABLED == "true" ]]; then
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -H "$OLE_HEADER_AUTH_TOKEN" -H "$OLE_HEADER_APM_TOKEN" -d @"$provider_temp" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
else
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -d @"$provider_temp" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
fi
status_code=$(cat "$status_output")
provider_response=$(cat "$response_output")
providerId=$(echo "$provider_response" | jq -r '.id // empty')

if [[ "$status_code" =~ (200|201)$ ]]; then
  if [[ $2 == "true" ]]; then
    printf '%b\n' "${GREEN}${SUB_PREFIX}Provider imported, status: ${status_code}, ID: ${providerId}${NC}"
  fi
else
  printf '%b\n' "${RED}${SUB_PREFIX}Failed to import Provider, status: ${status_code}${NC}"
  rm -f "$response_output" "$status_output" "$provider_temp"
  exit 1
fi
rm -f "$provider_temp" "$response_output" "$status_output"


#################################################################
# Step 2: Import Model, linked to the imported Provider
printf '%b\n' "${CYAN}${SUB_PREFIX}Importing Model${NC}"
url="http://onecx-ai-provider-svc/internal/models"
response_output=$(mktemp)
status_output=$(mktemp)

model_temp=$(mktemp)
jq ".provider = $provider_response | .modelIdentifier = \"$modelIdentifier\"" "$model_file" > "$model_temp"

if [[ $OLE_SECURITY_AUTH_ENABLED == "true" ]]; then
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -H "$OLE_HEADER_AUTH_TOKEN" -H "$OLE_HEADER_APM_TOKEN" -d @"$model_temp" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
else
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -d @"$model_temp" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
fi
status_code=$(cat "$status_output")
model_response=$(cat "$response_output")
modelId=$(echo "$model_response" | jq -r '.id // empty')

if [[ "$status_code" =~ (200|201)$ ]]; then
  if [[ $2 == "true" ]]; then
    printf '%b\n' "${GREEN}${SUB_PREFIX}Model imported, status: ${status_code}, ID: ${modelId}${NC}"
  fi
else
  printf '%b\n' "${RED}${SUB_PREFIX}Failed to import Model, status: ${status_code}${NC}"
  rm -f "$response_output" "$status_output" "$model_temp"
  exit 1
fi
rm -f "$model_temp" "$response_output" "$status_output"


#################################################################
# Step 3: Import Tool and capture its response
printf '%b\n' "${CYAN}${SUB_PREFIX}Importing Tool${NC}"
url="http://onecx-ai-provider-svc/internal/tools"
response_output=$(mktemp)
status_output=$(mktemp)

if [[ $OLE_SECURITY_AUTH_ENABLED == "true" ]]; then
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -H "$OLE_HEADER_AUTH_TOKEN" -H "$OLE_HEADER_APM_TOKEN" -d @"$tool_file" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
else
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -d @"$tool_file" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
fi
status_code=$(cat "$status_output")
tool_response=$(cat "$response_output")
toolId=$(echo "$tool_response" | jq -r '.id // empty')

if [[ "$status_code" =~ (200|201)$ ]]; then
  if [[ $2 == "true" ]]; then
    printf '%b\n' "${GREEN}${SUB_PREFIX}Tool imported, status: ${status_code}, ID: ${toolId}${NC}"
  fi
else
  printf '%b\n' "${RED}${SUB_PREFIX}Failed to import Tool, status: ${status_code}${NC}"
  rm -f "$response_output" "$status_output"
  exit 1
fi
rm -f "$response_output" "$status_output"


#################################################################
# Step 4: Import Agent, linked to the imported Model and Tool
printf '%b\n' "${CYAN}${SUB_PREFIX}Importing Agent${NC}"
url="http://onecx-ai-provider-svc/internal/agents"
response_output=$(mktemp)
status_output=$(mktemp)

agent_temp=$(mktemp)
jq ".model = $model_response | .tools = [$tool_response]" "$agent_file" > "$agent_temp"

if [[ $OLE_SECURITY_AUTH_ENABLED == "true" ]]; then
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -H "$OLE_HEADER_AUTH_TOKEN" -H "$OLE_HEADER_APM_TOKEN" -d @"$agent_temp" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
else
  curl "${params[@]}" -H "$OLE_HEADER_CT_JSON" -d @"$agent_temp" -w "%{http_code}" -o "$response_output" "$url" > "$status_output" 2>&1
fi
status_code=$(cat "$status_output")
agent_response=$(cat "$response_output")
agentId=$(echo "$agent_response" | jq -r '.id // empty')

if [[ "$status_code" =~ (200|201)$ ]]; then
  if [[ $2 == "true" ]]; then
    printf '%b\n' "${GREEN}${SUB_PREFIX}Agent imported, status: ${status_code}, ID: ${agentId}${NC}"
  fi
else
  printf '%b\n' "${RED}${SUB_PREFIX}Failed to import Agent, status: ${status_code}${NC}"
  rm -f "$response_output" "$status_output" "$agent_temp"
  exit 1
fi
rm -f "$agent_temp" "$response_output" "$status_output"

if [[ $2 == "true" ]]; then
  printf '%b\n' "${GREEN}${SUB_PREFIX}All AI data imported successfully${NC}"
fi
