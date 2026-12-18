pipeline {
    agent any

    options {
        timestamps()
        skipDefaultCheckout(true)
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '30'))
    }

    parameters {
        gitParameter(
            name: 'CODE_BRANCH',
            type: 'PT_BRANCH',
            branchFilter: 'origin/(.*)',
            defaultValue: 'main',
            selectedValue: 'DEFAULT',
            sortMode: 'ASCENDING_SMART',
            description: '选择要构建的代码分支'
        )
        choice(name: 'TARGET_ENV', choices: ['DEV', 'PROD'], description: 'DEV: 本地 Mac; PROD: zane4j 云服务器')
    }

    environment {
        APP_NAME = 'jenkins-springboot-demo'
        REGISTRY = 'registry.zane4j.com'
    }

    stages {
        stage('Checkout Selected Branch') {
            steps {
                script {
                    if (!(params.TARGET_ENV in ['DEV', 'PROD'])) {
                        error('Select DEV or PROD before running the pipeline.')
                    }
                }
                deleteDir()
                git branch: params.CODE_BRANCH ?: 'main',
                    credentialsId: 'github-credentials',
                    url: 'https://github.com/zane4j/jenkins-springboot-demo.git'
                script {
                    env.IMAGE_TAG = sh(script: 'TZ=Asia/Shanghai date +%Y%m%d-%H%M%S', returnStdout: true).trim()
                    env.SOURCE_COMMIT = sh(script: 'git rev-parse HEAD', returnStdout: true).trim()
                    currentBuild.description = (params.CODE_BRANCH ?: 'main') + ' | ' + params.TARGET_ENV + ' | ' + env.IMAGE_TAG
                }
                echo "Version: $IMAGE_TAG; commit: $SOURCE_COMMIT"
            }
        }

        stage('Build and Test') {
            steps {
                sh 'mvn -B clean verify'
            }
            post {
                always {
                    junit testResults: 'target/surefire-reports/*.xml', allowEmptyResults: false
                }
            }
        }

        stage('Archive Artifact') {
            steps {
                sh '''
                    set -eu
                    printf 'IMAGE_TAG=%s\\nSOURCE_COMMIT=%s\\nTARGET_ENV=%s\\n' "$IMAGE_TAG" "$SOURCE_COMMIT" "$TARGET_ENV" > build-info.txt
                '''
                archiveArtifacts artifacts: 'target/app.jar,build-info.txt', fingerprint: true
            }
        }

        stage('Build Image') {
            steps {
                sh '''
                    set -eu
                    docker build --platform linux/amd64 --label "org.opencontainers.image.revision=$SOURCE_COMMIT" --label "org.opencontainers.image.version=$IMAGE_TAG" -t "$REGISTRY/$APP_NAME:$IMAGE_TAG" .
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

        stage('Deploy to Mac DEV') {
            when {
                expression { return params.TARGET_ENV == 'DEV' }
            }
            steps {
                sh 'docker tag "$REGISTRY/$APP_NAME:$IMAGE_TAG" "$APP_NAME:$IMAGE_TAG"'
                // Keep deployment scripts on the trusted main configuration branch.
                dir('deployment-config') {
                    deleteDir()
                    git branch: 'main',
                        credentialsId: 'github-credentials',
                        url: 'https://github.com/zane4j/jenkins-springboot-demo.git'
                    sh 'bash deploy/deploy-mac.sh "$IMAGE_TAG"'
                }
            }
        }

        stage('Deploy to zane4j PROD') {
            when {
                expression { return params.TARGET_ENV == 'PROD' }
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
        success { echo "Deployment completed: $TARGET_ENV | $REGISTRY/$APP_NAME:$IMAGE_TAG" }
        failure { echo 'Build or deployment failed. Check stage logs and rollback result.' }
    }
}
