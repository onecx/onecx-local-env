#!/usr/bin/env bash
#
# Starting the OneCX Local Environment with options
#
# For macOS Bash compatibility:
#   * Use printf instead of echo -e
#   * Replaced @(...) with Regex =~ ^(...)

set -euo pipefail

# shellcheck source=constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"

printf '%b\n' "${CYAN}Starting ${ENV_NAME_LONG}${NC}"

#################################################################
## Script directory detection, change to it to ensure relative path works
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"


#################################################################
## Usage
usage () {
  local exit_code=${1:-0}
  printf '  %b\n' \
  "Usage: $0  [-hsx] [-e <edition>] [-p <profile>]
    -e  Edition, one of [ 'v1', 'v2' ], default: '$DEFAULT_EDITION'
    -h  Display this help and exit
    -p  Profile, one of [ 'all', 'base', 'ht' ], default: '$DEFAULT_PROFILE'
    -s  Secure authentication enabled, default: not enabled
    -x  Skip imports
  Examples:
    $0              => Standard $PROJECT_NAME setup is started and initialized
    $0  -s          => Standard $PROJECT_NAME setup is started with security
    $0  -p all      => Complete $PROJECT_NAME setup is started and initialized
    $0  -p all -x   => Complete $PROJECT_NAME setup is started without data imports
  "
  exit "$exit_code"
}

#################################################################
## Enable secure authentication
enable_security () {
  SECURITY=true
  SECURITY_AUTH_USED=yes
  SECURITY_TENANT_ID_ENABLED=true
}

#################################################################
## Defaults
IMPORT=yes
EDITION="$DEFAULT_EDITION"
PROFILE="$DEFAULT_PROFILE"
IMPORT_DATA_TYPE="$DEFAULT_PROFILE"
SECURITY=false
SECURITY_AUTH_USED=no
SECURITY_TENANT_ID_ENABLED=false


#################################################################
## Check options and parameter
if [[ "${1:-}" == "--help" ]]; then
  usage 0
fi
while getopts ":he:p:sx" opt; do
  case "$opt" in
    : ) printf '  %b\n' "${RED}Missing parameter for option -${OPTARG}${NC}"
        usage 1
        ;;
    e ) if [[ "$OPTARG" == -* ]]; then
          printf '  %b\n' "${RED}Missing parameter for option -e${NC}"
          usage 1
        elif [[ "$OPTARG" != "v1" && "$OPTARG" != "v2" ]]; then
          printf '  %b\n' "${RED}Unacceptable Edition, should be one of [ 'v1', 'v2' ]${NC}"
          usage 1
        else
          EDITION=$OPTARG
        fi
        ;;
    p ) if [[ "$OPTARG" == -* ]]; then
          printf '  %b\n' "${RED}Missing parameter for option -p${NC}"
          usage 1
        elif [[ "$OPTARG" != "all" && "$OPTARG" != "base" && "$OPTARG" != "ht" ]]; then
          printf '  %b\n' "${RED}Unacceptable Docker profile, should be one of [ 'all', 'base', 'ht' ]${NC}"
          usage 1
        else
          PROFILE=$OPTARG
        fi
        ;;
    s ) enable_security
        ;;
    x ) IMPORT=no
        ;;
    h ) usage 0
        ;;
   \? ) printf '  %b\n' "${RED}Unknown shorthand option: ${GREEN}-${OPTARG}${NC}" >&2
        usage 1
        ;;
  esac
done
shift $((OPTIND - 1))


#################################################################
## Check Docker availability and version
if ! command -v docker &> /dev/null; then
  printf '  %b\n' "${RED}Docker is not installed or not in PATH${NC}"
  exit 1
elif ! docker info &> /dev/null; then
  printf '  %b\n' "${RED}Docker daemon is not running or user has no permission to access it${NC}"
  exit 1
fi
if ! docker compose version &> /dev/null; then
  printf '  %b\n' "${RED}Docker Compose v2 is required${NC}"
  exit 1
fi

## File availability
ENV_FILE="versions/$EDITION/.env"
if [[ ! -f "$ENV_FILE" ]]; then
  printf '  %b\n' "${RED}Error: $ENV_FILE not found${NC}"
  exit 1
fi
if [[ ! -f "versions/$EDITION/compose.yaml" ]]; then
  printf '  %b\n' "${RED}No compose.yaml found for edition $EDITION${NC}"
  exit 1
fi

# Local settings like images, see compose.override.yaml
COMPOSE_FILES=(-f "versions/$EDITION/compose.yaml")
if [[ -f "compose.override.yaml" ]]; then
  COMPOSE_FILES+=(-f "compose.override.yaml")
fi


#################################################################
## Secure Authentication enabled?
if [[ "$SECURITY" == "false" ]]; then
  # read preset in env file
  if [[ -f "$ENV_FILE" ]]; then
    if grep -q "^ONECX_SECURITY_AUTH_ENABLED=true" "$ENV_FILE" 2>/dev/null; then
      enable_security
    fi
  fi
fi
# Visible for subsequent scripts
export OLE_SECURITY_AUTH_ENABLED=$SECURITY


#################################################################
#################################################################
## Start profile services
printf '  %b\n' "edition: ${GREEN}$EDITION${NC}, profile: ${GREEN}$PROFILE${NC}, import: ${GREEN}$IMPORT${NC}, secure authentication: ${GREEN}$SECURITY_AUTH_USED${NC}"


# Using 'docker compose' (v2). If using older docker, change to 'docker-compose'
if ! ONECX_SECURITY_AUTH_ENABLED=${SECURITY} ONECX_RS_CONTEXT_TENANT_ID_ENABLED=${SECURITY_TENANT_ID_ENABLED} \
    docker compose "${COMPOSE_FILES[@]}" --profile "$PROFILE" up -d; then
  printf '  %b\n' "${RED}Failed to start all Docker compose services${NC}"
  exit 1
fi

# Check running shell bff
shell_is_healthy=$(docker inspect --format='{{.State.Health.Status}}' onecx-shell-bff 2>/dev/null || echo "not_found")


#################################################################
## Import profile data
if [[ "$PROFILE" == "ht" ]]; then
  IMPORT_DATA_TYPE="all"
else
  IMPORT_DATA_TYPE="$PROFILE"
fi

if [[ "$shell_is_healthy" == "healthy" && "$IMPORT" == "yes" ]]; then
  # Ensure script is executable
  if [[ -f "./import-onecx.sh" ]]; then
    if ! ./import-onecx.sh -d "$IMPORT_DATA_TYPE"; then
      printf '  %b\n' "${YELLOW}Warning: Import failed${NC}"
    fi
  else
    printf '  %b\n' "${RED}Error: import-onecx.sh not found.${NC}"
  fi
elif [[ "$IMPORT" == "yes" ]]; then
  printf '  %b\n' "${YELLOW}Warning: onecx-shell-bff not healthy (status: $shell_is_healthy), skipping import${NC}"
fi

#################################################################
## remove profile helper service, ignoring any error message
docker compose "${COMPOSE_FILES[@]}" down waiting-on-profile-"$PROFILE" > /dev/null 2>&1 || true


#################################################################
## End of starting
printf '  %b\n' "To use $PROJECT_NAME, navigate to http://onecx.localhost/onecx-shell/admin/"

printf '\n'
