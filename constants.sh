# Project-wide constants, to be sourced by the scripts of this repository:
#   source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
#

# shellcheck shell=bash
# shellcheck disable=SC2034
[[ "${BASH_SOURCE[0]}" == "${0}" ]] && echo "Error: Please source this file, do not execute it." >&2 && exit 1


# Project settings and defaults
readonly PROJECT_NAME='OneCX'
readonly REPO_NAME='onecx-local-env'
readonly ENV_NAME_LONG="${PROJECT_NAME} Local Environment"

readonly DEFAULT_EDITION='v2'
readonly DEFAULT_PROFILE='base'
readonly OLE_LINE_PREFIX="  * "
readonly OLE_HEADER_CT_JSON="Content-Type: application/json"

# Colors
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly CYAN='\033[0;36m'
readonly YELLOW='\033[0;33m'
readonly NC='\033[0m' # No Color
