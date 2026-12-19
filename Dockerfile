# syntax=docker/dockerfile:1

# Maven and JDK are needed only inside the build stage.
FROM maven:3.9.9-eclipse-temurin-21 AS builder
WORKDIR /build
COPY pom.xml .
COPY src/ src/
RUN --mount=type=cache,id=jenkins-springboot-demo-maven,target=/root/.m2,sharing=locked \
    mvn -B clean verify

# Export only CI artifacts to Jenkins; this stage is never pushed.
FROM scratch AS artifacts
COPY --from=builder /build/target/app.jar /app.jar
COPY --from=builder /build/target/surefire-reports/ /surefire-reports/

# The runtime image contains only the JRE and application.
FROM eclipse-temurin:21-jre AS runtime
WORKDIR /app
RUN useradd --system --uid 10001 --create-home appuser
COPY --from=builder --chown=appuser:appuser /build/target/app.jar /app/app.jar
USER appuser
EXPOSE 8080
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
