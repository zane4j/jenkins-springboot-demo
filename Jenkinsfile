pipeline {
    agent any

    options {
        timestamps()
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    environment {
        APP_NAME = 'jenkins-springboot-demo'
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
    }

    post {
        success {
            echo 'CI passed and Docker image was built successfully.'
        }
        failure {
            echo 'Pipeline failed. Check the stage logs and test reports.'
        }
        always {
            echo "Build result: ${currentBuild.currentResult}"
        }
    }
}
