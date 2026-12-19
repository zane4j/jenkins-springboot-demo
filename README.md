# Jenkins Spring Boot Demo
A minimal Spring Boot 3.5 / Java 21 application for practicing a single Jenkins CI/CD pipeline.

## Requirements
- Docker with BuildKit/Buildx for image builds and CI (no host Maven or JDK required for compiling the application).
- JDK 21 and Maven 3.9+ only if running the application directly outside Docker.

## Run locally
```bash
mvn clean verify
mvn spring-boot:run
```

Endpoints:
- GET http://localhost:8080/api/hello
- GET http://localhost:8080/actuator/health

## Build a Docker image
```bash
docker buildx build --load -t jenkins-springboot-demo:0.0.1 .
docker run --rm -p 8080:8080 jenkins-springboot-demo:0.0.1
```

## Jenkins CI/CD

Use only the root `Jenkinsfile` for one build-and-deploy Pipeline.

### Jenkins job

- Pipeline script from SCM, Git repository `https://github.com/zane4j/jenkins-springboot-demo.git`.
- Credential: `github-credentials`; branch specifier: `*/main`; Script Path: `Jenkinsfile`.
- Configure parameters in the job UI, **not** in the Jenkinsfile.

| Parameter | Values |
| --- | --- |
| CODE_BRANCH | Git Parameter, remote branches, default `main` |
| ENV_CONFIG | `springboot-dev` or `springboot-prod` (Managed Files IDs) |
| TARGET_NODES | Active Choices Reactive checkboxes, eligible node names for selected environment |

The build runs on the node labeled `mac-build` using Docker Buildx. The selected branch must contain the current multi-stage Dockerfile and matching `.dockerignore` (merge the migration from main into older branches). Maven `clean verify` runs inside the builder stage using JDK 21 and Maven 3.9.9, with a persistent Maven dependency cache. Jenkins exports the JAR and Surefire XML reports from the `artifacts` target, then builds the `runtime` target using the same BuildKit cache. Failed Maven builds stop before publication; failure details appear in the Docker build log. Jenkins archives the successful JAR, test reports via JUnit, and build metadata. The pipeline generates an Asia/Shanghai timestamp tag, and publishes one linux/amd64 image to `registry.zane4j.com`. It deploys that image serially to selected nodes with labels `deploy dev` or `deploy prod`, checks health, and attempts local rollback on failure, stopping subsequent deployments.

DEV can reuse a local image; another node pulls it from the Registry if absent. PROD agents invoke the installed root-owned helper `/usr/local/sbin/deploy-jenkins-demo-v2`. No hard-coded target SSH address is used by the Pipeline.

See [Agent deployment and configuration](AGENT-DEPLOYMENT.md) for node setup, Managed Files, credentials, and production provisioning.

### Verify

After DEV deployment:

```bash
curl -fsS http://localhost:18081/actuator/health
curl -fsS http://localhost:18081/api/hello
```

On the PROD server the same endpoints are available at `127.0.0.1:18081`.
