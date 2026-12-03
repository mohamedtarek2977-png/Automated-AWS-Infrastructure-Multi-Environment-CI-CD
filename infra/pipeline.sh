#!/bin/bash

set -e

source ./output.sh

env="$1"

case "$env" in

    qc)
        source ./conf-qc.sh
        ;;

    prod)
        source ./conf-prod.sh
        ;;

    *)
        error "Unknown Environment"
        echo "Usage: bash pipeline.sh [qc|prod]"
        exit 1
        ;;

esac

# ==========================================
# Pipeline Information
# ==========================================

section "CI/CD DEPLOYMENT"

echo "Project     : $project_name"
echo "Environment : $env"
echo "Region      : $region"
echo "Repository  : $repo_name"
echo "Branch      : $branch_name"

# ==========================================
# CodeCommit
# ==========================================

section "CODECOMMIT"
source ./codecommit.sh

# ==========================================
# CodeBuild
# ==========================================

section "CODEBUILD"
source ./codebuild.sh

# ==========================================
# CodeDeploy
# ==========================================

section "CODEDEPLOY"
source ./codedeploy.sh

# ==========================================
# CodePipeline
# ==========================================

section "CODEPIPELINE"
source ./codepipeline.sh

# ==========================================
# Completed
# ==========================================

section "COMPLETED"

success "CI/CD deployment completed successfully"