# OneCX Local Environment

This repository contains the source code and documentation for the OneCX Local Environment used as base for local development.

`onecx-local-env` uses Docker and Docker Compose to enable developers to quickly run local instances of OneCX Services.

For more information on `onecx-local-env`, please refer to the [documentation](https://onecx.github.io/docs/documentation/current/onecx-local-env/index.html).

## Quick Start

1. Clone the repository:
   ```bash
   git clone <repo-url>
   cd <repo-dir>
   ```
2. Configure your local `hosts` file as described in the [OneCX Local Environment Setup](https://onecx.github.io/docs/documentation/current/onecx-local-env/setup.html).
3. Start the environment (e.g., with profile `base` or `all`):
   ```bash
   ./start-onecx.sh -p base
   ```

   If the import failed (some services need more time) then start the import again:
   ```bash
   ./import-onecx.sh -x
   ```
4. Open OneCX in your browser: `http://onecx.localhost/onecx-shell/admin/`.

   User: onecx / onecx
5. Stop the environment (add `-c` to also remove the volumes):
   ```bash
   ./stop-onecx.sh -p base
   ```

## Use Scripts

All scripts support `-h` to display their usage.

| Script | Purpose |
|--------|---------|
| `start-onecx.sh` | Start the environment (profile `-p base`, `-p all` or `-p ht`) and import the data, `-x` skips the import |
| `stop-onecx.sh` | Stop the environment (profile `-p base`, `-p all` or `-p ht`), `-c` also removes the volumes |
| `import-onecx.sh` | Import data (all or a selected data type) into the running environment |
| `toggle-mfes.sh` | Integrate locally running Microfrontends via Traefik (`-a`, `-d`, `-l`, `-c`), `-n` prevents the path stripping, `-p` shows the known products and ports |
| `update-images.sh`, `check-images.sh`, `list-containers.sh` | Update and list Docker images and containers |
| `setup-truststore.sh` | Set up the Java truststore with custom certificates |
| `start-docker.sh` | Start the Docker service on Linux/WSL (local helper, ignored by git) |
| `constants.sh` | Project-wide constants, sourced by the scripts |

## Use Local Docker Images (override)

To use locally built images, e.g. `onecx-theme-bff:latest`, instead of the registry images:

1. Copy `compose.override.ex.yaml` to `compose.override.yaml`.
2. Set the `image` of the required services in `compose.override.yaml`.

`compose.override.yaml` is ignored by git, so the local settings are never committed.
`start-onecx.sh` and `stop-onecx.sh` apply it automatically if the file exists.

## Development

This section is intended for contributors maintaining the scripts and the Docker Compose setup.

### Check Shell Scripts

Validate all scripts with [ShellCheck](https://shellcheck.net) before committing (run from the repository root):

Root directory:
```bash
shellcheck *.sh
```

Recursive:
```bash
find . -type f -name "*.sh" -exec shellcheck {} +
```

No output means no findings. The settings are stored in `.shellcheckrc`, which allows ShellCheck to follow `source constants.sh`.

### Validate Docker Compose Configuration

To inspect the resolved Docker Compose configuration across all included files, profiles, and overrides:

```bash
# Validate and print the full resolved configuration
docker compose --profile "*" config

# List all resolved Docker images sorted alphabetically
docker compose --profile "*" config --images | sort -u
```
