#!/usr/bin/env bash
set -euo pipefail

# First part 1 : Settings
IMAGE_NAME="${1:-g03-placeholder:local}"
CONTAINER_NAME="g03-placeholder"
NETWORK_NAME="g03-net"
BUILD_CONTEXT="placeholder-ci"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Image:     $IMAGE_NAME"
echo "Container: $CONTAINER_NAME"
echo "Network:   $NETWORK_NAME"
echo "Context:   $BUILD_CONTEXT"
echo "ScriptDir: $SCRIPT_DIR"

# Second part  2 : Checks
if ! command -v docker >/dev/null 2>&1; then
    echo "ERROR: Docker is not installed. Install it (Linux : 'sudo apt install docker.io'; Windows/macOS: Docker Desktop) and try again." >&2
    exit 1
fi

if ! docker info >/dev/null 2>&1; then
    echo "ERROR: Cannot reach Docker daemon. Either it is not running, or your user is not in the 'docker' group." >&2
    echo " Start it with 'sudo systemctl start docker' on Linux (or launch Docker Desktop)." >&2
    echo " If it is running, run 'sudo usermod -aG docker \$USER', then log out and back in." >&2
    exit 1
fi

echo "Checks passed. Docker is now ready."

# Thrid part : Build img
echo "Building $IMAGE_NAME from $SCRIPT_DIR/$BUILD_CONTEXT ..."
docker build -t "$IMAGE_NAME" "$SCRIPT_DIR/$BUILD_CONTEXT"
echo "Build complete: $IMAGE_NAME"

# Fouth part : Netwwork(idempotent)
if ! docker network inspect "$NETWORK_NAME" >/dev/null 2>&1; then
    echo "Creating network: $NETWORK_NAME"
    docker network create "$NETWORK_NAME"
else
    echo "Network already exists: $NETWORK_NAME"
fi

if docker container inspect "$CONTAINER_NAME" >/dev/null 2>&1; then
    echo "Removing old container: $CONTAINER_NAME"
    docker rm -f "$CONTAINER_NAME"
fi

echo "Starting new container: $CONTAINER_NAME on $NETWORK_NAME"
docker run -d \
    --name "$CONTAINER_NAME" \
    --network "$NETWORK_NAME" \
    "$IMAGE_NAME"
echo "Container started: $CONTAINER_NAME"

# Fifth part : Verify container acrtually running 
sleep 2
STATUS="$(docker container inspect --format '{{.State.Running}}' "$CONTAINER_NAME")"

if [ "$STATUS" != "true" ]; then
    echo "ERROR: Container is not running. Showing logs:" >&2
    docker logs "$CONTAINER_NAME" >&2
    exit 1
fi

echo "Deploy successful: $CONTAINER_NAME is running on $NETWORK_NAME"
docker ps --filter "name=$CONTAINER_NAME"


