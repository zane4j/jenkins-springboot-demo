#!/bin/bash
# Install as root-owned /usr/local/sbin/deploy-jenkins-demo after review.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root
export DOCKER_CONFIG=/root/.docker
unset DOCKER_HOST DOCKER_CONTEXT

APP_DIR=/opt/jenkins-springboot-demo
REPO=registry.zane4j.com/jenkins-springboot-demo
HEALTH_URL=http://127.0.0.1:18081/actuator/health

if [[ $# -ne 1 || ! "$1" =~ ^(0\.0\.[0-9]+|[0-9]{8}-[0-9]{6})$ ]]; then
    echo "Usage: $0 YYYYMMDD-HHMMSS (or legacy 0.0.BUILD_NUMBER)" >&2
    exit 2
fi
new="$1"
umask 077
exec 9>/run/lock/deploy-jenkins-demo.lock
flock -n 9 || { echo "Another deployment is running" >&2; exit 1; }

cd "$APP_DIR"
old="$(sed -n 's/^IMAGE_TAG=//p' .env)"
if [[ ! "$old" =~ ^(0\.0\.[0-9]+|[0-9]{8}-[0-9]{6})$ ]]; then
    echo "Invalid current IMAGE_TAG in .env; aborting" >&2
    exit 1
fi

wait_health() {
    local i response
    for ((i=1; i<=30; i++)); do
        if response="$(curl -fsS --max-time 3 "$HEALTH_URL" 2>/dev/null)" &&
           grep -Eq '"status"[[:space:]]*:[[:space:]]*"UP"' <<< "$response"; then
            return 0
        fi
        sleep 3
    done
    return 1
}

if [[ "$old" == "$new" ]]; then
    echo "Version $new already recorded; checking health only"
    wait_health
    exit
fi

# Confirm rollback image is available before touching the current container.
docker image inspect "$REPO:$old" >/dev/null
echo "Deploying $old -> $new"
IMAGE_TAG="$new" docker compose pull app

# Prepare the new version file but commit it only after health checks pass.
tmp="$(mktemp .env.XXXXXX)"
trap 'rm -f -- "$tmp"' EXIT
printf 'IMAGE_TAG=%s\n' "$new" > "$tmp"

if IMAGE_TAG="$new" docker compose up -d --no-build --pull never app &&
   wait_health &&
   mv -f -- "$tmp" .env; then
    echo "DEPLOY SUCCESS: $new"
    exit 0
fi

echo "Deployment failed; restoring $old" >&2
if IMAGE_TAG="$old" docker compose up -d --no-build --pull never app &&
   wait_health; then
    echo "ROLLBACK SUCCESS: $old" >&2
else
    echo "ROLLBACK FAILED: manual intervention required" >&2
fi
# A failed release must be reported as a failed Jenkins build even after rollback.
exit 1
