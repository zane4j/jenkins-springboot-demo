#!/bin/bash
set -euo pipefail

APP=jenkins-springboot-demo
PROJECT=jenkins-springboot-demo-dev
CONTAINER=jenkins-springboot-demo-dev
COMPOSE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/compose.dev.yml"

if [[ $# -ne 1 || ! "$1" =~ ^(0\.0\.[0-9]+|[0-9]{8}-[0-9]{6})$ ]]; then
    echo "Usage: $0 YYYYMMDD-HHMMSS (or legacy 0.0.BUILD_NUMBER)" >&2
    exit 2
fi
new="$APP:$1"
docker compose version
docker image inspect "$new" >/dev/null

compose() {
    local ref="$1"
    shift
    IMAGE_REF="$ref" docker compose --project-name "$PROJECT" --file "$COMPOSE_FILE" "$@"
}

old=""
if docker container inspect "$CONTAINER" >/dev/null 2>&1; then
    owner="$(docker container inspect --format '{{index .Config.Labels "com.docker.compose.project"}}' "$CONTAINER")"
    if [[ "$owner" != "$PROJECT" ]]; then
        echo "Container name already belongs to another project; aborting without changes" >&2
        exit 1
    fi
    old="$(docker container inspect --format '{{.Config.Image}}' "$CONTAINER")"
    old_id="$(docker container inspect --format '{{.Image}}' "$CONTAINER")"
    if [[ "$(docker image inspect --format '{{.Id}}' "$old")" != "$old_id" ]]; then
        echo "Previous image reference no longer matches the running image; aborting" >&2
        exit 1
    fi
fi

echo "DEV deploy: ${old:-first deployment} -> $new"
if compose "$new" up -d --no-build --pull never --wait --wait-timeout 90 app; then
    echo "DEV DEPLOY SUCCESS: $new"
    exit 0
fi

echo "DEV deployment failed" >&2
compose "$new" logs --tail 60 app || true
if [[ -n "$old" ]]; then
    if compose "$old" up -d --no-build --pull never --wait --wait-timeout 90 app; then
        echo "DEV ROLLBACK SUCCESS: $old" >&2
    else
        echo "DEV ROLLBACK FAILED: manual intervention required" >&2
    fi
else
    compose "$new" rm -sf app || true
    echo "First deployment failed; failed DEV container removed if created" >&2
fi
exit 1
