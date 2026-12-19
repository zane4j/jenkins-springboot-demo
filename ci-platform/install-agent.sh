#!/bin/bash
# Run as root on a trusted production node, from a reviewed repository checkout.
set -euo pipefail
umask 077
[[ $EUID == 0 ]] || { echo 'Run as root.' >&2; exit 1; }
agent_user=${1:-deploy}
[[ "$agent_user" =~ ^[a-z_][a-z0-9_-]*$ ]] && id "$agent_user" >/dev/null
base=$(cd "$(dirname "$0")" && pwd)
[[ -f "$base/jenkins-deploy" ]]
/usr/bin/python3 -I -c 'import sys; assert sys.version_info >= (3,6)'
docker info >/dev/null
docker compose version
[[ -d /var/lib/jenkins-deploy ]] || install -d -o root -g root -m 700 /var/lib/jenkins-deploy
[[ -d /usr/local/sbin ]] || install -d -o root -g root -m 755 /usr/local/sbin
/usr/bin/python3 -I -c 'import os,stat; paths=("/var/lib/jenkins-deploy","/usr/local","/usr/local/sbin","/etc/sudoers.d"); assert all(os.lstat(p).st_uid==0 and not os.lstat(p).st_mode & 0o022 and stat.S_ISDIR(os.lstat(p).st_mode) for p in paths), "Unsafe installer path"'
target=/usr/local/sbin/jenkins-deploy
if [[ -e "$target" || -L "$target" ]]; then
    [[ ! -L "$target" && $(stat -c "%u:%g:%a" "$target") == 0:0:755 ]]
    cmp -s "$base/jenkins-deploy" "$target" || { echo 'Existing different helper; review upgrade separately.' >&2; exit 1; }
else
    install -o root -g root -m 755 "$base/jenkins-deploy" "$target"
fi
rule=/etc/sudoers.d/jenkins-universal-deploy
tmp=$(mktemp /etc/sudoers.d/.jenkins-universal.XXXXXX)
trap 'rm -f -- "$tmp"' EXIT
printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/jenkins-deploy PROD *\n' "$agent_user" > "$tmp"
chmod 0440 "$tmp"
visudo -cf "$tmp"
if [[ -e "$rule" || -L "$rule" ]]; then
    [[ ! -L "$rule" && $(stat -c "%u:%g:%a" "$rule") == 0:0:440 ]]
    cmp -s "$tmp" "$rule" || { echo 'Existing different sudo rule; review manually.' >&2; exit 1; }
else
    install -o root -g root -m 0440 "$tmp" "$rule"
    if ! visudo -c; then rm -f "$rule"; exit 1; fi
fi
echo 'Universal deployment helper installed. Existing services, Nginx and old sudo rules were not changed.'
