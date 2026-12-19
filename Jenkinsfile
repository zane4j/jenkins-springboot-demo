// Parameters are configured in the Jenkins job UI, not in this file.
def targets = []
def profile = ''

pipeline {
    agent none

    options {
        timestamps()
        skipDefaultCheckout(true)
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '30'))
    }

    environment {
        APP_NAME = 'jenkins-springboot-demo'
        REGISTRY = 'registry.zane4j.com'
    }

    stages {
        stage('Validate Selection') {
            steps {
                script {
                    profile = ['springboot-dev': 'dev', 'springboot-prod': 'prod'][params.ENV_CONFIG] ?: ''
                    if (!profile || !params.CODE_BRANCH) {
                        error('Configure CODE_BRANCH and ENV_CONFIG in Build with Parameters.')
                    }

                    targets = (params.TARGET_NODES ?: '').toString().split(',')
                        .collect { it.trim() }.findAll { it }.unique()
                    if (!targets || targets.any { !(it ==~ /[A-Za-z0-9_.-]+/) }) {
                        error('Select one or more valid deployment nodes.')
                    }

                    // Validate target identity and environment labels before packaging.
                    for (String target : targets) {
                        timeout(time: 2, unit: 'MINUTES') {
                            node("${target} && deploy && ${profile}") {
                                if (env.NODE_NAME != target) {
                                    error("Expected node ${target}, got ${env.NODE_NAME}")
                                }
                                if (profile == 'prod') {
                                    sh 'sudo -n /usr/local/sbin/deploy-jenkins-demo-v2 --check'
                                } else {
                                    sh 'docker info >/dev/null && docker compose version'
                                }
                            }
                        }
                    }
                }
            }
        }

        stage('Build and Publish') {
            agent { label 'mac-build' }
            stages {
                stage('Checkout') {
                    steps {
                        deleteDir()
                        checkout scm
                        stash name: 'deployment-tools', includes: 'deploy/deploy.sh,deploy/compose.yml,deploy/compose.dev.yml'
                        deleteDir()
                        git branch: params.CODE_BRANCH,
                            credentialsId: 'github-credentials',
                            url: 'https://github.com/zane4j/jenkins-springboot-demo.git'
                        script {
                            env.IMAGE_TAG = sh(script: 'TZ=Asia/Shanghai date +%Y%m%d-%H%M%S', returnStdout: true).trim()
                            env.SOURCE_COMMIT = sh(script: 'git rev-parse HEAD', returnStdout: true).trim()
                            currentBuild.description = params.CODE_BRANCH + ' | ' + params.ENV_CONFIG + ' | ' + env.IMAGE_TAG
                        }
                    }
                }
                stage('Build and Test in Docker') {
                    steps {
                        sh '''
                            set -eu
                            docker buildx version
                            docker buildx build --platform linux/amd64 --progress plain --target artifacts --output type=local,dest=target .
                            test -s target/app.jar
                        '''
                        junit testResults: 'target/surefire-reports/*.xml', allowEmptyResults: false
                    }
                }

                stage('Archive Artifact') {
                    steps {
                        sh '''
                            set -eu
                            printf 'IMAGE_TAG=%s\\nSOURCE_COMMIT=%s\\nENV_CONFIG=%s\\nTARGET_NODES=%s\\n' "$IMAGE_TAG" "$SOURCE_COMMIT" "$ENV_CONFIG" "$TARGET_NODES" > build-info.txt
                        '''
                        archiveArtifacts artifacts: 'target/app.jar,build-info.txt', fingerprint: true
                    }
                }

                stage('Build Image') {
                    steps {
                        sh '''
                            set -eu
                            docker buildx build --platform linux/amd64 --progress plain --target runtime --load --label "org.opencontainers.image.revision=$SOURCE_COMMIT" --label "org.opencontainers.image.version=$IMAGE_TAG" -t "$REGISTRY/$APP_NAME:$IMAGE_TAG" .
                            docker image inspect "$REGISTRY/$APP_NAME:$IMAGE_TAG" --format 'Image={{.RepoTags}} ID={{.Id}}'
                        '''
                    }
                }

                stage('Publish Image') {
                    options { timeout(time: 20, unit: 'MINUTES') }
                    steps {
                        withCredentials([usernamePassword(credentialsId: 'private-registry',
                            usernameVariable: 'REGISTRY_USER', passwordVariable: 'REGISTRY_PASSWORD')]) {
                            sh '''
                                set +x
                                set -eu
                                export DOCKER_CONFIG="$(mktemp -d)"
                                trap 'rm -rf "$DOCKER_CONFIG"' EXIT
                                printf '%s\\n' "$REGISTRY_PASSWORD" | docker login "$REGISTRY" --username "$REGISTRY_USER" --password-stdin
        
                                # Avoid overwriting a version already published.
                                code="$(printf 'header = "Authorization: Basic %s"\\n' "$(printf '%s:%s' "$REGISTRY_USER" "$REGISTRY_PASSWORD" | base64 | tr -d '\\r\\n')" | curl -sS --max-time 30 --config - -o /dev/null -w '%{http_code}' -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.docker.distribution.manifest.list.v2+json' "https://$REGISTRY/v2/$APP_NAME/manifests/$IMAGE_TAG")"
                                if [ "$code" != 404 ]; then
                                    echo "Version already exists or registry returned unexpected status: $code" >&2
                                    exit 1
                                fi
        
                                IMAGE="$REGISTRY/$APP_NAME:$IMAGE_TAG"
                                attempt=1
                                until docker push "$IMAGE"; do
                                    if [ "$attempt" -ge 3 ]; then exit 1; fi
                                    sleep 5
                                    attempt=$((attempt + 1))
                                done
                                echo "PUBLISHED: $IMAGE"
                                docker logout "$REGISTRY"
                            '''
                        }
                    }
                }
            }
        }

        stage('Deploy Selected Nodes') {
            steps {
                script {
                    // Serial rollout: stop on the first failure.
                    for (String target : targets) {
                        echo "Deploy ${env.IMAGE_TAG} to ${target}"
                        timeout(time: 15, unit: 'MINUTES') {
                            node("${target} && deploy && ${profile}") {
                                if (env.NODE_NAME != target) {
                                    error("Expected node ${target}, got ${env.NODE_NAME}")
                                }
                                dir('agent-deployment') {
                                    deleteDir()
                                    try {
                                        configFileProvider([configFile(fileId: params.ENV_CONFIG, variable: 'APP_CONFIG')]) {
                                            withEnv(["DEPLOY_PROFILE=${profile}"]) {
                                                if (profile == 'prod') {
                                                    sh 'sudo -n /usr/local/sbin/deploy-jenkins-demo-v2 "$DEPLOY_PROFILE" "$IMAGE_TAG" < "$APP_CONFIG"'
                                                } else {
                                                    unstash 'deployment-tools'
                                                    withCredentials([usernamePassword(credentialsId: 'private-registry',
                                                        usernameVariable: 'REGISTRY_USER', passwordVariable: 'REGISTRY_PASSWORD')]) {
                                                        sh '''
                                                            set +x
                                                            set -eu
                                                            export DOCKER_CONFIG="$(mktemp -d)"
                                                            trap 'rm -rf "$DOCKER_CONFIG"' EXIT
                                                            IMAGE="$REGISTRY/$APP_NAME:$IMAGE_TAG"
                                                            if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
                                                                printf '%s\\n' "$REGISTRY_PASSWORD" | docker login "$REGISTRY" --username "$REGISTRY_USER" --password-stdin
                                                                docker pull --platform linux/amd64 "$IMAGE"
                                                            fi
                                                        '''
                                                    }
                                                    sh 'bash deploy/deploy.sh "$DEPLOY_PROFILE" "$IMAGE_TAG" < "$APP_CONFIG"'
                                                }
                                            }
                                        }
                                    } finally {
                                        deleteDir()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    post {
        success { echo "Deployment completed: $IMAGE_TAG" }
        failure { echo 'Build or deployment failed. Later nodes were not deployed; check stage logs and rollback result.' }
    }
}
