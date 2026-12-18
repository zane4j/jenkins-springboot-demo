pipeline {
    agent any

    options {
        timestamps()
        skipDefaultCheckout(true)
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    parameters {
        booleanParam(name: 'DEPLOY_TO_ZANE4J', defaultValue: false, description: 'Deploy this build to the zane4j demo service')
    }

    environment {
        APP_NAME = 'jenkins-springboot-demo'
        REGISTRY = 'registry.zane4j.com'
        IMAGE_TAG = "0.0.${BUILD_NUMBER}"
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Environment') {
            steps {
                sh '''
                    set -eu
                    java -version
                    mvn -version
                    docker version
                '''
            }
        }

        stage('Build and Test') {
            steps {
                sh 'mvn -B clean verify'
            }
            post {
                always {
                    junit testResults: 'target/surefire-reports/*.xml',
                          allowEmptyResults: false
                }
            }
        }

        stage('Package Artifact') {
            steps {
                archiveArtifacts artifacts: 'target/app.jar',
                                 fingerprint: true
            }
        }

        stage('Docker Build') {
            steps {
                sh '''
                    set -eu
                    docker build                       --platform linux/amd64                       --tag "${APP_NAME}:${IMAGE_TAG}"                       .
                '''
            }
        }

        stage('Docker Image Check') {
            steps {
                sh '''
                    set -eu
                    docker image inspect "${APP_NAME}:${IMAGE_TAG}"                       --format 'Image={{.RepoTags}} ID={{.Id}}'
                '''
            }
        }
        stage('Docker Push') {
            options { timeout(time: 20, unit: 'MINUTES') }
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'private-registry',
                    usernameVariable: 'REGISTRY_USER',
                    passwordVariable: 'REGISTRY_PASSWORD'
                )]) {
                    sh '''
                        set +x
                        set -eu
                        export DOCKER_CONFIG="$(mktemp -d)"
                        trap 'rm -rf "$DOCKER_CONFIG"' EXIT

                        printf '%s\\n' "$REGISTRY_PASSWORD" | docker login "$REGISTRY" --username "$REGISTRY_USER" --password-stdin

                        IMAGE="$REGISTRY/$APP_NAME:$IMAGE_TAG"
                        docker tag "$APP_NAME:$IMAGE_TAG" "$IMAGE"
                        attempt=1
                        until docker push "$IMAGE"; do
                            if [ "$attempt" -ge 3 ]; then
                                exit 1
                            fi
                            echo "Push failed, retrying in 5 seconds..."
                            sleep 5
                            attempt=$((attempt + 1))
                        done
                        echo "Published: $IMAGE"
                        docker logout "$REGISTRY"
                    '''
                }
            }
        }

        stage('Deploy to zane4j') {
            when {
                expression { return params.DEPLOY_TO_ZANE4J }
            }
            steps {
                sshagent(credentials: ['zane4j-ssh']) {
                    sh '''
                        set -eu
                        ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=10 deploy@zane4j.com "sudo -n /usr/local/sbin/deploy-jenkins-demo '$IMAGE_TAG'"
                    '''
                }
            }
        }

    }

    post {
        success {
            echo 'Image pushed; requested deployment (if enabled) passed.'
        }
        failure {
            echo 'Pipeline failed. Check the stage logs and test reports.'
        }
        always {
            echo "Build result: ${currentBuild.currentResult}"
        }
    }
}
