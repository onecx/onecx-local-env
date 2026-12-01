#!/usr/bin/env bash
#
# Integrating local running Microfrontends/Web Apps into this environment
#
# For macOS Bash compatibility:
#   * Use printf instead of echo -e
#   * Replaced @(...) with Regex =~ ^(...)

set -euo pipefail

# shellcheck source=constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"

printf '%b\n' "${CYAN}Integrate Local Microfrontends into ${ENV_NAME_LONG}${NC}"

#################################################################
## Script directory detection, change to it to ensure relative path works
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"


#################################################################
## Defaults
ANGULAR_DEFAULT_PORT="4200"
TRAEFIK_ACTIVE_DIR="./init-data/traefik/active"
TRAEFIK_LOCAL_DIR="./init-data/traefik/inactive"
MFE_TEMPLATE_NAME="_mfe_template.yml"
MFE_TEMPLATE_PATH="$TRAEFIK_LOCAL_DIR/$MFE_TEMPLATE_NAME"
MFE_NO_PATH_STRIPPING_TEMPLATE_NAME="_mfe_np-strip_template.yml"
MFE_COUNT=0
MFES=()
MODE=""
NO_PATH_STRIPPING=false
LINE_PREFIX="   * "

# Known products
onecx_products="announcement|bookmark|chat|data|document|iam|help|notification|parameter|permission|product-store|tenant|theme|search-config|shell|user-profile|welcome|workspace"
extra_products="bookstore"
all_products="$onecx_products|$extra_products"

# Predefined ports for the products
declare -A onecx_product_ports=(
  ["data"]="5010" ["notification"]="5011"
  ["announcement"]="5024" ["bookmark"]="5031" ["chat"]="5032" ["document"]="5033"
  ["help"]="5023" ["iam"]="5029"
  ["parameter"]="5030" ["permission"]="5026" ["product-store"]="5021"
  ["search-config"]="5034" ["shell"]="5000" ["tenant"]="5022" ["theme"]="5020"
  ["user-profile"]="5027" ["welcome"]="5028" ["workspace"]="5025"
)
declare -A extra_product_ports=(
  ["bookstore"]="6023"
)

# Combine port arrays
declare -A predefined_product_ports=()
for key in "${!onecx_product_ports[@]}"; do
  predefined_product_ports["$key"]="${onecx_product_ports[$key]}"
done
for key in "${!extra_product_ports[@]}"; do
  predefined_product_ports["$key"]="${extra_product_ports[$key]}"
done

#################################################################
## Usage
usage () {
  local exit_code=${1:-0}
  printf '  %b\n' \
  "Usage: $0  [-chlp]  [-a <mfe1:port1:path1> [<mfe2:port2:path2> ...]] [-n]  [-d <mfe1:port1> [<mfe2:port2> ...]]
        ${CYAN}All options may only be used separately, except -n which may be combined with -a!${NC}
    -a  Activate one or more local Microfrontends, port is optional, default is 4200
        If the mfe is one of the known products and no port is specified then predefined ports are used.
    -c  Cleanup, remove all, restore original state
    -d  Deactivate one or more local Microfrontends
    -h  Display this help and exit
    -l  List of currently integrated local microfrontends
    -n  Prevent the path stripping in Traefik (react app integration) - Only usable together with -a
    -p  Display the known products and predefined ports
  Examples:
    $0  -a workspace  user-profile:12345   => Integrate workspace on standard port and user-profile with port 12345
    $0  -a my-app::/my-app-path            => Integrate my-app with port 4200 and path /my-app-path
    $0  -a my-app:4567:/my-app-path        => Integrate my-app with port 4567 and path /my-app-path
    $0  -a my-app -n                       => Integrate my-app using the no-path-stripping template
    $0  -l                                 => List all local microfrontends that are integrated
    $0  -p                                 => List known products and ports
    $0  -c                                 => Remove all local microfrontends that are integrated
"
  exit "$exit_code"
}


#################################################################
## List the Traefik configuration files of the activated Microfrontends, optionally filtered by a name pattern
## Files starting with '_' (templates) are not Microfrontends
mfe_files() {
  local pattern="${1:-*}" f
  for f in "$TRAEFIK_ACTIVE_DIR"/$pattern.yml; do
    if [[ -f "$f" && "$(basename "$f")" != _* ]]; then
      printf '%s\n' "$f"
    fi
  done
}

#################################################################
## Activate/Integrate a Microfrontend with name and port using template
activate_mfe() {
  local name="$1-ui"
  local port="$2"
  local path="$3"
  local strippath="$4"
  local template="$MFE_TEMPLATE_PATH"
  local dst="${1}_${port}"
  local dstf="$TRAEFIK_ACTIVE_DIR/${dst}.yml"
  local mfe_path="/mfe/${1}" # standard path for products, defined in Helm values.yaml

  if [[ -f "$dstf" ]]; then
    printf '%b\n' "${LINE_PREFIX}$dst  ${YELLOW}already activated${NC}"
    return
  fi
  if [[ ! -f "$template" ]]; then
    printf ' %b\n' "⚠️ ${RED}template '${template}' not found${NC}"
    exit 1
  fi
  # the same port or the same name must not be used by another activation
  local conflict=""
  read -r conflict < <(mfe_files "*_${port}") || true
  if [[ -n "$conflict" ]]; then
    printf '%b\n' "${LINE_PREFIX}$dst  ${RED}port ${port} already used by $(basename "$conflict" .yml)${NC}"
    return
  fi
  read -r conflict < <(mfe_files "${1}_*") || true
  if [[ -n "$conflict" ]]; then
    printf '%b\n' "${LINE_PREFIX}$dst  ${RED}already activated with $(basename "$conflict" .yml)${NC}"
    return
  fi
  if [[ -n "$path" ]]; then
    mfe_path="$path"
  fi
  if [[ -z "$strippath" ]]; then # no strip path = normal case: same path
    strippath="$mfe_path"
  fi
  if [[ ${mfe_path: -1} != "/" ]]; then  # add slash if not already present
    mfe_path="${mfe_path}/"
  fi

  # replace variables and copy to target, don't use '/' as delimiter
  sed \
    -e "s|{{MFE_NAME}}|${name}|g" \
    -e "s|{{MFE_PORT}}|${port}|g" \
    -e "s|{{MFE_PATH}}|${mfe_path}|g" \
    -e "s|{{MFE_STRIPPATH}}|${strippath}|g" \
    "$template" > "$dstf"
  printf '%b\t%-10b%s\n' "${LINE_PREFIX}${GREEN}${dst}${NC}" "✔" "mapping: ${mfe_path} => localhost:${port}"
}

#################################################################
## Deactivate a Microfrontend with name and optional port
deactivate_mfe() {
  local name="$1"
  local port="$2"
  local dst1="$TRAEFIK_ACTIVE_DIR/${name}.yml"
  local dst2="$TRAEFIK_ACTIVE_DIR/${name}_${port}.yml"

  if [[ -f "$dst1" ]]; then
    rm "$dst1"
    printf '%b%-20b %s\n' "${LINE_PREFIX}" "${GREEN}${name}${NC}" "✔"
  elif [[ -f "$dst2" ]]; then
    rm "$dst2"
    printf '%b%-20b %s\n' "${LINE_PREFIX}" "${GREEN}${name}:${port}${NC}" "✔"
  else
    local files specify_port=""
    files=$(mfe_files "${name}_*")
    if [[ -n "$files" ]]; then
      specify_port=" => Integrated with port?"
    fi
    printf '%b%-20b %b\n' "${LINE_PREFIX}" "${name}" "⚠️ ${RED}not integrated${NC} $specify_port"
  fi
}

#################################################################
## Count integrated Microfrontends, returns count
count_mfes() {
  mfe_files | wc -l | tr -d '[:space:]'
}

#################################################################
## Disable all Microfrontends
clean_all() {
  list_all
  if [[ "$MFE_COUNT" -eq 0 ]]; then
    printf '     %b\n' "${YELLOW}Nothing to clean${NC}"
    return 0
  fi
  printf '  %b\n' "🧹 Cleaning ${GREEN}$MFE_COUNT${NC} local Microfrontend activation(s)"
  while read -r mfe; do
    rm -f "$mfe"
  done < <(mfe_files)
  printf '     %b\n' "${CYAN}All local Microfrontends deactivated${NC}"
}

#################################################################
## List all Microfrontends
list_all() {
  local name
  MFE_COUNT=$(count_mfes)
  if [[ "$MFE_COUNT" -eq 0 ]]; then
    printf '  %b\n' "❌ No integrated Microfrontends found in ${TRAEFIK_ACTIVE_DIR}"
  else
    printf '  %b\n' "✔  Traefik configurations located in ${TRAEFIK_ACTIVE_DIR}"
    while read -r mfe; do
      name=$(basename "$mfe" .yml)
      printf '%b\n' "${LINE_PREFIX}${GREEN}${name}${NC}"
    done < <(mfe_files)
  fi
}


#################################################################
## List predefined ports of known products, sorted by port number
list_ports() {
  local name
  printf '  %b\n' "Known products"
  printf '    %b\n' "OneCX: ${onecx_products//|/, }"
  printf '    %b\n' "Extra: ${extra_products//|/, }"
  printf '  %b\n' "Predefined ports (sorted by port number)"
  for name in "${!predefined_product_ports[@]}"; do
    printf '%s %s\n' "${predefined_product_ports[$name]}" "$name"
  done | sort -n | while read -r port name; do
    printf '%b%-5s %b\n' "${LINE_PREFIX}" "$port" "${GREEN}${name}${NC}"
  done
}


#################################################################
## Set the mode, only one mode option is allowed
set_mode() {
  if [[ -n "$MODE" ]]; then
    printf '  %b\n' "${RED}Multiple options have been used. Please choose only one.${NC}"
    usage 1
  fi
  MODE="$1"
}


#################################################################
## Check options and parameter
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    -a) set_mode "activate"
        shift
        while [[ "$#" -gt 0 && ! "$1" =~ ^- ]]; do
          MFES+=("$1")
          shift
        done
        ;;
    -c) set_mode "clean"
        shift
        ;;
    -d) set_mode "deactivate"
        shift
        while [[ "$#" -gt 0 && ! "$1" =~ ^- ]]; do
          MFES+=("$1")
          shift
        done
        ;;
    -h|--help)
        usage 0
        ;;
    -l) set_mode "list"
        shift
        ;;
    -n) NO_PATH_STRIPPING=true
        shift
        ;;
    -p) set_mode "ports"
        shift
        ;;
    * ) printf '  %b\n' "${RED}Unknown shorthand option: ${GREEN}$1${NC}"
        usage 1
        ;;
  esac
done

if [[ -z "$MODE" ]]; then
  usage 0
fi

if [[ "$NO_PATH_STRIPPING" == true ]]; then
  if [[ "$MODE" != "activate" ]]; then
    printf '  %b\n' "${RED}-n may only be used together with -a${NC}"
    usage 1
  fi
  MFE_TEMPLATE_PATH="$TRAEFIK_LOCAL_DIR/$MFE_NO_PATH_STRIPPING_TEMPLATE_NAME"
fi

#################################################################
## Execute: activate / deactivate
if [[ "$MODE" == "activate" || "$MODE" == "deactivate" ]]; then
  if [[ ${#MFES[@]} -eq 0 ]]; then
    printf '  %b\n' "${RED}No Microfrontends specified for ${MODE}${NC}"
    usage 1
  fi
  ###
  if [[ "$MODE" == "activate" ]]; then
    printf '  %b\n' "➕ Integrate local Microfrontends"
  else
    printf '  %b\n' "➖ Deactivate local Microfrontends"
    printf '  %b\n' "   ${CYAN}Check Traefik configurations in ${GREEN}${TRAEFIK_ACTIVE_DIR}${NC}"
  fi
  ###
  for mfe in "${MFES[@]}"; do
    IFS=: read -r name port path strippath <<< "$mfe"
    if [[ -z "$port" ]]; then  # no port
      if [[ "$name" =~ ^($all_products)$ ]]; then
        port="${predefined_product_ports[$name]}"  # get predefined port
      fi
      if [[ -z "$port" ]]; then  # no port => use Angular default
        port="${ANGULAR_DEFAULT_PORT}"
      fi
    fi
    if [[ "$MODE" == "activate" ]]; then
      activate_mfe "$name" "$port" "$path" "$strippath"
    else
      deactivate_mfe "$name" "$port"
    fi
  done
  printf '\n  %b\n' "Currently activated:"
  list_all
fi


#################################################################
## Execute specials
case "$MODE" in
  clean) clean_all ;;
  list)  list_all ;;
  ports) list_ports ;;
esac

printf '\n'
