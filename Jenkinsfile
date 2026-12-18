pipeline {
    agent any
    options {
        timestamps()
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }
    stages {
        stage('Checkout') {
            steps { checkout scm }
        }
        stage('Environment') {
            steps {
                sh '''
                    set -eu
                    java -version
                    mvn -version
                '''
            }
        }
        stage('Build and Test') {
            steps { sh 'mvn -B clean verify' }
            post {
                always {
                    junit testResults: 'target/surefire-reports/*.xml', allowEmptyResults: false
                }
            }
        }
        stage('Package Artifact') {
            steps {
                archiveArtifacts artifacts: 'target/app.jar', fingerprint: true
            }
        }
    }
    post {
        success { echo 'CI passed. The executable JAR is archived in Jenkins.' }
        failure { echo 'CI failed. Check the stage logs and test reports.' }
        always { echo "Build result: ${currentBuild.currentResult}" }
    }
}
