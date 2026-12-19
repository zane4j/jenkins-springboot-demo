# Agent-based deployment

This setup keeps the existing production Compose file and its 384 MiB limit, ports, service name and restart policy. The new `deploy/compose.yml` is a Compose **override**, not a standalone Compose file. The same `deploy/deploy.sh` applies the override on each node. The old scripts are available in Git history; the pipeline uses only deploy/deploy.sh.

## Job UI

Use the existing single Pipeline job. Set **Pipeline script from SCM** branch to `*/main`. Keep Script Path `Jenkinsfile` and GitHub credentials `github-credentials`. Do not submit a production run before the production helper has been installed and checked.

- `CODE_BRANCH`: Git Parameter (Branch), default `main`, filter `origin/(.*)`.
- `ENV_CONFIG`: Choice, `springboot-dev` and `springboot-prod`.
- `TARGET_NODES`: Active Choices Reactive Parameter, checkboxes, referenced parameter `ENV_CONFIG`. Select actual node names, not an arbitrary label expression. The built-in node's normal name is `built-in`.
- Build node label: `mac-build`. The build node needs Docker CLI, Buildx/BuildKit and Docker access, not host Maven. Each selected source branch must include the multi-stage Dockerfile with `artifacts` and `runtime` targets and matching `.dockerignore`. Deployment node labels: `deploy dev` or `deploy prod`. Only label trusted, authorized hosts. 
- Keep existing `private-registry` username/password credential. 
- Managed file IDs: `springboot-dev`, `springboot-prod`. The current supported keys are `SPRING_PROFILES_ACTIVE` (must match dev/prod) and `TZ` (Asia/Shanghai or UTC). Blank lines/comments allowed. Other keys fail closed. No secrets in Managed Files.

Example DEV Managed File:

```properties
SPRING_PROFILES_ACTIVE=dev
TZ=Asia/Shanghai
```

The previous declarative parameter definitions may be removed by Jenkins on the first run after changing the script. Re-add CODE_BRANCH manually if needed, and remove old TARGET_ENV after the first migration run. The new pipeline never reads TARGET_ENV. Validate the form without deploying first.

## DEV verification

Select main, springboot-dev, built-in. The pipeline builds once on mac-build, pushes the timestamp image, executes the managed configuration on the selected node, and checks container health. It rolls back to the prior local tag/configuration on failure. The Mac node must have Docker CLI/Compose and Docker access. A new DEV node downloads the image if not local.

## PROD provisioning (one-time, root on each production node)

Retrieve `deploy/deploy.sh` and `deploy/compose.yml` from the reviewed `main` branch onto the server (for example clone on Mac and SCP). Keep the existing root-owned base `/opt/jenkins-springboot-demo/docker-compose.yml` and `.env` untouched. Install the new helper and override alongside the original:

```bash
install -d -o root -g root -m 755 /opt/jenkins-springboot-demo/agent-deploy
install -o root -g root -m 755 deploy.sh /usr/local/sbin/deploy-jenkins-demo-v2
install -o root -g root -m 644 compose.yml /opt/jenkins-springboot-demo/agent-deploy/compose.yml
```

Using `visudo -f /etc/sudoers.d/jenkins-demo-agent`, grant the deployment user access only to the reviewed helper:

```text
deploy ALL=(root) NOPASSWD: /usr/local/sbin/deploy-jenkins-demo-v2 --check, /usr/local/sbin/deploy-jenkins-demo-v2 prod *
```

The helper validates argument count, release tag, profile and config keys; it never sources the input as shell code. Existing root Registry access must work. Verify using `sudo -u deploy sudo -n /usr/local/sbin/deploy-jenkins-demo-v2 --check`. The new helper and overlay must remain root-owned and non-writable to Agent users. Do not copy arbitrary repository scripts into root locations without review.

Select main, springboot-prod, zane4j after DEV validation. Existing Compose project/service are checked before changing the container; failed health causes rollback and the old .env record remains. The existing base Compose file is intentionally retained to preserve host-specific configuration. The rollout proceeds serially; earlier successful nodes are not globally rolled back if a later node fails.

A future PROD node needs the same root-owned base Compose service app, directory, .env (one IMAGE_TAG line), Registry access and reviewed helper. It does not need Maven. The original server-side helper may be kept as a migration backup; the current pipeline uses only the v2 helper. Both the built-in DEV node and zane4j PROD node have passed deployment validation. Source control documents the current setup, while deployed helper updates must be reviewed and installed on each production node.
