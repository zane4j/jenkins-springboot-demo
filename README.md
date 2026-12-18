# Jenkins Spring Boot Demo
A minimal Spring Boot 3.5 / Java 21 application for practicing a single Jenkins CI/CD pipeline.

## Requirements
- JDK 21
- Maven 3.9+
- Docker (optional)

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
mvn -B clean package
docker build -t jenkins-springboot-demo:0.0.1 .
docker run --rm -p 8080:8080 jenkins-springboot-demo:0.0.1
```

## Jenkins CI/CD

Use only the root `Jenkinsfile`. Packaging and deployment run in the same Pipeline job.

### Setup

1. Install the Git Parameter, Git, Pipeline, Credentials Binding, JUnit and SSH Agent plugins as required. The Image Tag Parameter plugin is not needed.
2. Create or reuse one Jenkins Pipeline job, e.g. `jenkins-springboot-demo`.
3. Select **Pipeline script from SCM** and **Git**, with repository URL `https://github.com/zane4j/jenkins-springboot-demo.git`.
4. Select the `github-credentials` credential, set the branch specifier to `*/main` and Script Path to `Jenkinsfile`.
5. Save and run once using DEV to initialize the Jenkinsfile parameters if they are not yet visible. Disable the old split build/deploy jobs before running the new pipeline.

### Build with Parameters

| Parameter | Values |
| --- | --- |
| CODE_BRANCH | Git repository branches, default `main` |
| TARGET_ENV | `DEV` (Mac Docker Desktop) or `PROD` (zane4j server) |

The selected source branch is checked out explicitly. The pipeline generates a timestamp image tag in Asia/Shanghai time (`yyyyMMdd-HHmmss`), runs Maven verification, archives the JAR and build metadata, builds a linux/amd64 image, and publishes it to `registry.zane4j.com`. It then automatically deploys the same version to the selected environment; there is no separate image selection or build-only mode.

- DEV: uses the already built local image and the deployment script/configuration from main, with Compose health checking and rollback.
- PROD: uses SSH and the server's existing root-owned deployment script, which pulls the published image, checks health, and rolls back on failure.

Required existing credentials: `github-credentials`, `private-registry` (username/password), and `zane4j-ssh` (SSH key). Jenkins must have JDK 21, Maven, Docker CLI, Compose and access to Docker Desktop; PROD also requires the existing SSH known_hosts setup and server deployment script/registry credentials.

Verify after DEV deployment:

```bash
curl -fsS http://localhost:18081/actuator/health
curl -fsS http://localhost:18081/api/hello
```

The same endpoints are available on the PROD host at `127.0.0.1:18081` through SSH.
