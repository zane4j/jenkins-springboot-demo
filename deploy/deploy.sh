#!/bin/bash
# Deploy the same image on each selected node. Managed config is passed on stdin.
set -euo pipefail
umask 077
APP=jenkins-springboot-demo
REGISTRY=registry.zane4j.com

fail() { echo "$*" >&2; exit 1; }

if [[ $# == 1 && $1 == --check ]]; then
    [[ $EUID == 0 ]] || fail 'Production helper must run as root.'
    set -- prod --check
fi
[[ $# == 2 ]] || fail 'Usage: deploy.sh dev|prod IMAGE_TAG < managed.env'
profile=$1
tag=$2

case "$profile" in
    dev)
        [[ $EUID != 0 ]] || fail 'DEV deployment must use the Jenkins Docker user.'
        base="$(cd "$(dirname "$0")" && pwd)/compose.dev.yml"
        overlay="$(dirname "$base")/compose.yml"
        project="$APP-dev"
        container="$APP-dev"
        ;;
    prod)
        [[ $EUID == 0 ]] || fail 'Production deployment requires the installed root-owned helper.'
        export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
        export HOME=/root DOCKER_CONFIG=/root/.docker
        unset DOCKER_HOST DOCKER_CONTEXT COMPOSE_FILE COMPOSE_PROJECT_NAME COMPOSE_ENV_FILES
        app_dir="/opt/$APP"
        cd "$app_dir"
        candidates=()
        for f in compose.yaml compose.yml docker-compose.yaml docker-compose.yml; do
            [[ ! -f $app_dir/$f ]] || candidates+=("$app_dir/$f")
        done
        [[ ${#candidates[@]} == 1 ]] || fail 'Expected exactly one existing production Compose file.'
        base="${candidates[0]}"
        overlay="$app_dir/agent-deploy/compose.yml"
        project="$APP"
        container="$APP"
        [[ -f .env && ! -L .env ]] || fail 'Expected existing production release .env.'
        for path in "$app_dir" "$app_dir/.env" "$base" "$app_dir/agent-deploy" "$overlay"; do
            [[ -e "$path" && ! -L "$path" ]] || fail 'Production configuration must be a real root-owned path.'
            [[ $(stat -c '%u' "$path") == 0 ]] || fail 'Production configuration must be root-owned.'
            mode=$(stat -c '%a' "$path")
            (( (8#$mode & 022) == 0 )) || fail 'Production configuration must not be group/world writable.'
        done
        ;;
    *) fail 'Invalid deployment environment.' ;;
esac
[[ -f $base && -f $overlay ]] || fail 'Deployment Compose files are missing.'
docker compose version
docker info >/dev/null
if [[ $tag == --check && $profile == prod ]]; then
    docker compose -p "$project" -f "$base" config --services | grep -Fxq app
    echo 'Production helper is ready.'
    exit 0
fi
[[ $tag =~ ^[0-9]{8}-[0-9]{6}$ ]] || fail 'Invalid release tag.'

# Only non-secret, explicitly supported variables are accepted.
app_profile=''
app_tz=''
lines=0
while IFS= read -r line || [[ -n $line ]]; do
    lines=$((lines+1))
    [[ $lines -le 32 && ${#line} -le 256 ]] || fail 'Managed configuration is too large.'
    line="${line%$'\r'}"
    case "$line" in
        ''|\#*) ;;
        SPRING_PROFILES_ACTIVE=*)
            [[ -z $app_profile ]] || fail 'Duplicate profile configuration.'
            app_profile="${line#*=}" ;;
        TZ=*)
            [[ -z $app_tz ]] || fail 'Duplicate timezone configuration.'
            app_tz="${line#*=}" ;;
        *) fail 'Unsupported managed configuration key.' ;;
    esac
done
[[ "$app_profile" == "$profile" ]] || fail 'Managed profile does not match the selected environment.'
[[ "$app_tz" == Asia/Shanghai || "$app_tz" == UTC ]] || fail 'Unsupported timezone.'
if [[ $profile == prod ]]; then
    exec 9>/run/lock/deploy-jenkins-demo.lock
    flock -n 9 || fail 'Another deployment is running.'
    [[ $(grep -c '^IMAGE_TAG=' .env || true) == 1 ]] || fail 'Expected one IMAGE_TAG in .env.'
    recorded_tag="$(sed -n 's/^IMAGE_TAG=//p' .env)"
    [[ "$recorded_tag" =~ ^([0-9]{8}-[0-9]{6}|0\.0\.[0-9]+)$ ]] || fail 'Invalid recorded IMAGE_TAG.'
fi

new="$REGISTRY/$APP:$tag"
old=''
old_profile=''
old_tz=''
old_tag=''
if docker container inspect "$container" >/dev/null 2>&1; then
    owner="$(docker container inspect --format '{{index .Config.Labels "com.docker.compose.project"}}' "$container")"
    service="$(docker container inspect --format '{{index .Config.Labels "com.docker.compose.service"}}' "$container")"
    [[ $owner == "$project" && $service == app ]] || fail 'Existing container belongs to another Compose project/service.'
    old="$(docker container inspect --format '{{.Config.Image}}' "$container")"
    old_id="$(docker container inspect --format '{{.Image}}' "$container")"
    [[ "$(docker image inspect --format '{{.Id}}' "$old")" == "$old_id" ]] || fail 'Rollback image is unavailable or changed.'
    old_tag="${old##*:}"
    [[ "$old_tag" =~ ^([0-9]{8}-[0-9]{6}|0\.0\.[0-9]+)$ ]] || fail 'Invalid previous image tag.'
    if [[ $profile == prod ]]; then
        [[ "$old" == "$REGISTRY/$APP:$recorded_tag" ]] || fail 'Running production image differs from .env record.'
    fi
    old_profile="$(docker container inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$container" | sed -n 's/^SPRING_PROFILES_ACTIVE=//p')"
    old_tz="$(docker container inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$container" | sed -n 's/^TZ=//p')"
fi

compose() {
    local ref="$1" version="$2" active="$3" tz="$4"
    shift 4
    IMAGE_REF="$ref" IMAGE_TAG="$version" APP_PROFILE="$active" APP_TZ="$tz" \
        docker compose -p "$project" -f "$base" -f "$overlay" "$@"
}
base_compose() {
    local ref="$1" version="$2"
    shift 2
    IMAGE_REF="$ref" IMAGE_TAG="$version" docker compose -p "$project" -f "$base" "$@"
}

wait_health() {
    local i
    for ((i=1; i<=30; i++)); do
        if timeout 5 docker exec "$container" bash -ec '
            exec 3<>/dev/tcp/127.0.0.1/8080
            printf "GET /actuator/health HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n" >&3
            IFS= read -r line <&3
            [[ "$line" == "HTTP/1.1 200 "* ]]
        ' >/dev/null 2>&1; then
            return 0
        fi
        sleep 3
    done
    return 1
}

# DEV can reuse the local image; another node pulls only if necessary.
if [[ $profile == prod ]]; then
    docker pull --platform linux/amd64 "$new"
else
    docker image inspect "$new" >/dev/null || fail 'DEV image must be available locally before deploying.'
fi
compose "$new" "$tag" "$app_profile" "$app_tz" config --quiet
tmp=''
if [[ $profile == prod ]]; then
    tmp="$(mktemp .env.agent.XXXXXX)"
    trap '[[ -z $tmp ]] || rm -f -- "$tmp"' EXIT
    sed "s/^IMAGE_TAG=.*/IMAGE_TAG=$tag/" .env > "$tmp"
fi
echo "Deploying $project: ${old:-first deployment} -> $new"
if compose "$new" "$tag" "$app_profile" "$app_tz" up -d --no-build --pull never app && wait_health; then
    if [[ $profile == dev ]] || mv -f -- "$tmp" .env; then
        echo "DEPLOY SUCCESS: $new"
        exit 0
    fi
fi

echo 'Deployment failed; restoring previous release.' >&2
if [[ -n $old ]]; then
    if [[ -n $old_profile && -n $old_tz ]]; then
        if compose "$old" "$old_tag" "$old_profile" "$old_tz" up -d --no-build --pull never app && wait_health; then
            echo "ROLLBACK SUCCESS: $old" >&2
        else
            echo 'ROLLBACK FAILED: manual intervention required.' >&2
        fi
    else
        if base_compose "$old" "$old_tag" up -d --no-build --pull never app && wait_health; then
            echo "ROLLBACK SUCCESS: $old" >&2
        else
            echo 'ROLLBACK FAILED: manual intervention required.' >&2
        fi
    fi
else
    compose "$new" "$tag" "$app_profile" "$app_tz" rm -sf app || true
fi
exit 1
