# Jenkins Spring Boot Demo
A minimal Spring Boot 3.5 / Java 21 application for practicing a Jenkins CI pipeline.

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

## Jenkins setup
1. Create a Jenkins Pipeline job.
2. Select **Pipeline script from SCM**.
3. Select **Git**, then enter this repository URL.
4. Select the GitHub credential configured in Jenkins.
5. Set branch to `*/main` and Script Path to `Jenkinsfile`.
6. Save and run **Build Now**.

The pipeline runs `mvn -B clean verify`, publishes JUnit results, and archives `target/app.jar`.

## API response
```json
{
  "application": "jenkins-springboot-demo",
  "message": "Hello from zane4j!",
  "status": "ok"
}
```

This is a CI-only pipeline. Production deployment is intentionally not configured yet.
