# Independent Agent pipeline

This project has its own Jenkins job and Git SCM. It uses the common, preinstalled deployment helper on each node, not a centralized pipeline SCM. The original Jenkinsfile is retained until migration is verified.

## One-time node provisioning

PROD uses the existing root-owned /usr/local/sbin/jenkins-deploy, installed by ci-platform/install-agent.sh in the Spring Boot demo repository (or from a reviewed copy). No new per-project sudo rules. Root Docker Registry login is required.

DEV uses Python 3.6+ and Docker access, with the same reviewed helper installed once at $HOME/.jenkins-deploy-bin/jenkins-deploy on the actual DEV Agent. For the existing Jenkins container on Mac, after installing the helper on zane4j, run on Mac:

```bash
cd ~/Downloads/Docker/jenkins
scp root@zane4j.com:/usr/local/sbin/jenkins-deploy ./jenkins-deploy
docker exec jenkins sh -c 'mkdir -p "$HOME/.jenkins-deploy-bin"'
docker cp ./jenkins-deploy jenkins:/var/jenkins_home/.jenkins-deploy-bin/jenkins-deploy
docker exec jenkins sh -c 'test -r "$HOME/.jenkins-deploy-bin/jenkins-deploy" && python3 --version'
```

The existing Jenkins home mount persists the DEV helper across rebuilds. For another DEV Agent, install the same helper in that Agent user's home instead. Do not fetch or execute arbitrary deployment programs on PROD.

## Configure the existing Jenkins job

- Pipeline script from SCM, repository https://github.com/zane4j/jenkins-springboot-demo.git
- Credentials: github-credentials; branch */main; Script Path: Jenkinsfile.agent
- ACTION (Choice): BUILD_ONLY, DEPLOY_ONLY, BUILD_AND_DEPLOY
- CODE_BRANCH (Git Parameter, Branch, default main, filter origin/(.*))
- TARGET_ENV (Choice): DEV, PROD
- TARGET_NODES (existing Active Choices Reactive Parameter, referenced ACTION,TARGET_ENV)
- IMAGE_TAG (Image Tag Parameter, registry https://registry.zane4j.com, image jenkins-springboot-demo, credential private-registry)
- Managed Files (Custom File IDs): jenkins-springboot-demo-dev and jenkins-springboot-demo-prod; use the corresponding JSON examples from the previously prepared ci-platform/configs directory or the existing Jenkins configuration.
- No APP_NAME, ENV_CONFIG or PUBLISH_JUNIT parameter is needed. The project identity is fixed, and the Dockerfile builds/tests the app.

BUILD_ONLY only checks the branch, builds and pushes. DEPLOY_ONLY reads Managed Files and pulls the selected published image. BUILD_AND_DEPLOY builds once then deploys to selected nodes. Parameters not applicable to an action are ignored. Production requires the node to be labeled deploy prod, DEV deploy dev, and build mac-build.

Test DEV with a known published timestamp tag first. Verify PROD only after the initialization check succeeds. Existing deployments are not modified merely by committing this file.
