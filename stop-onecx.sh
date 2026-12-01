#!/usr/bin/env bash
#
# Stopping the OneCX Local Environment with options
#
# For macOS Bash compatibility:
#   * Use printf instead of echo -e
#   * Replaced @(...) with Regex =~ ^(...)

set -euo pipefail

# shellcheck source=constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"

printf '%b\n' "${CYAN}Stopping ${ENV_NAME_LONG}${NC}"

#################################################################
## Script directory detection, change to it to ensure relative path works
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"


#################################################################
## Usage
usage () {
  local exit_code=${1:-0}
  printf '  %b\n' \
  "Usage: $0  [-ch] [-e <edition>] [-p <profile>]
    -c  Cleanup, remove volumes
    -e  Edition, one of [ 'v1', 'v2' ], default: '$DEFAULT_EDITION'
    -h  Display this help and exit
    -p  Profile, one of [ 'all', 'base', 'ht' ], default: '$DEFAULT_PROFILE'
  Examples:
    $0              => Standard $PROJECT_NAME setup is stopped, existing data remains
    $0  -p all -c   => Complete $PROJECT_NAME setup is stopped and all data are removed
  "
  exit "$exit_code"
}

## Count lines in a string, return 0 if the string is empty
count_lines () {
  local input="$1"
  if [[ -z "$input" ]]; then
    printf '%s' "0"
  else
    printf '%s\n' "$input" | wc -l | tr -d '[:space:]'
  fi
}


#################################################################
## Defaults
OLE_DOCKER_COMPOSE_PROJECT="$REPO_NAME"
CLEANUP=false
EDITION="$DEFAULT_EDITION"
PROFILE="$DEFAULT_PROFILE"


#################################################################
## Check options and parameter
if [[ "${1:-}" == "--help" ]]; then
  usage 0
fi
while getopts ":ce:hp:" opt; do
  case "$opt" in
    : ) printf '  %b\n' "${RED}Missing parameter for option -${OPTARG}${NC}"
        usage 1
        ;;
    c ) CLEANUP=true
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
    h ) usage 0
        ;;
   \? ) printf '  %b\n' "${RED}Unknown shorthand option: ${GREEN}-${OPTARG}${NC}"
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
## Execute
printf '  %b\n' "edition: ${GREEN}$EDITION${NC}, profile: ${GREEN}$PROFILE${NC}, cleanup: ${GREEN}$CLEANUP${NC}"


#################################################################
## Check and Downing the profile
number_of_services=$(count_lines "$(docker compose "${COMPOSE_FILES[@]}" ps)")
((number_of_services--)) || true  # Decrement in place
if [[ $number_of_services -eq 0 ]]; then
  printf '  %b\n' "${CYAN}No running $PROJECT_NAME services${NC}"
else
  printf '  %b\n' "${GREEN}$number_of_services ${CYAN}$PROJECT_NAME services running in total${NC}"
  docker compose "${COMPOSE_FILES[@]}" --profile "$PROFILE" down || true
  ## Check project after downing: remaining services?
  number_of_services=$(count_lines "$(docker compose "${COMPOSE_FILES[@]}" ps)")
  ((number_of_services--)) || true  # Decrement in place
  if [[ "$number_of_services" -eq 0 ]]; then
    printf '  %b\n' "${GREEN}$ENV_NAME_LONG stopped successfully${NC}"
  else
    cannot_remove_text=""
    if [[ "$CLEANUP" == "true" ]]; then
      cannot_remove_text=" ...cannot remove $PROJECT_NAME volumes and network - use 'all' profile to remove all services"
    fi
    printf '  %b\n' "${YELLOW}Remaining running $PROJECT_NAME services: $number_of_services${NC}$cannot_remove_text"
    if [[ -f "./list-containers.sh" ]]; then
      ./list-containers.sh -n onecx
    fi
  fi
fi


#################################################################
## Cleanup volumes of the project?
if [[ "$number_of_services" -eq 0 && "$CLEANUP" == "true" ]]; then
  number_of_volumes=$(count_lines "$(docker volume ls --filter "label=${OLE_DOCKER_COMPOSE_PROJECT}.volume")")
  ((number_of_volumes--)) || true  # Decrement in place
  if [[ "$number_of_volumes" -eq 0 ]]; then
    printf '  %b\n' "${CYAN}No $PROJECT_NAME volumes exist${NC}"
  else
    printf '  %b\n' "${CYAN}Remove $PROJECT_NAME volumes and orphans${NC}"
    docker compose "${COMPOSE_FILES[@]}" down --volumes --remove-orphans 2> /dev/null || true
    docker volume rm -f "${OLE_DOCKER_COMPOSE_PROJECT}_postgres" 2> /dev/null || true
    docker volume rm -f "${OLE_DOCKER_COMPOSE_PROJECT}_pgadmin"  2> /dev/null || true
    docker volume rm -f "${OLE_DOCKER_COMPOSE_PROJECT}_traefik"  2> /dev/null || true
    docker volume rm -f "${OLE_DOCKER_COMPOSE_PROJECT}_n8n"  2> /dev/null || true
    number_of_volumes=$(count_lines "$(docker volume ls --filter "label=${OLE_DOCKER_COMPOSE_PROJECT}.volume")")
    ((number_of_volumes--)) || true  # Decrement in place
    if [[ "$number_of_volumes" -eq 0 ]]; then
      printf '  %b\n' "${GREEN}$PROJECT_NAME volumes removed${NC}"
    fi
  fi
fi

printf '\n'
