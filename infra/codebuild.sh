#!/bin/bash

# ==========================================
# Variables
# ==========================================

build_project_name="$project_name-$env-build"
codebuild_role_name="$project_name-$env-codebuild-role"

build_image="aws/codebuild/standard:7.0"
compute_type="BUILD_GENERAL1_SMALL"
build_timeout=30

# ==========================================
# Get CodeBuild IAM Role
# ==========================================

get-codebuild-role(){

    codebuild_role_arn=$(aws iam list-roles \
        --query "Roles[?RoleName=='$codebuild_role_name'].Arn" \
        --output text)

    if [ -z "$codebuild_role_arn" ]; then

        error "IAM Role $codebuild_role_name does not exist"
        exit 1

    else

        exists "IAM Role $codebuild_role_name"

    fi
}

# ==========================================
# Create CodeBuild Project
# ==========================================

create-build-project(){

    check_build=$(aws codebuild list-projects \
        --region "$region" \
        --query "projects[?@=='$build_project_name']" \
        --output text)

    if [ -z "$check_build" ]; then

        build_project_arn=$(aws codebuild create-project \
            --name "$build_project_name" \
            --description "Build Project for $project_name $env" \
            --source type=CODEPIPELINE,buildspec=buildspec.yml \
            --artifacts type=CODEPIPELINE \
            --environment type=LINUX_CONTAINER,image="$build_image",computeType="$compute_type",privilegedMode=false,imagePullCredentialsType=CODEBUILD \
            --service-role "$codebuild_role_arn" \
            --timeout-in-minutes "$build_timeout" \
            --region "$region" \
            --tags key=Name,value="$build_project_name" \
                   key=Environment,value="$env" \
                   key=Project,value="$project_name" \
            --query 'project.arn' \
            --output text)

        if [ -z "$build_project_arn" ]; then

            error "Error in creating CodeBuild Project"
            exit 1

        fi

        created "CodeBuild Project $build_project_name | $build_project_arn"

    else

        build_project_arn=$(aws codebuild batch-get-projects \
            --names "$build_project_name" \
            --region "$region" \
            --query 'projects[0].arn' \
            --output text)

        exists "CodeBuild Project $build_project_name | $build_project_arn"

    fi
}

# ==========================================
# Main Execution
# ==========================================

get-codebuild-role
create-build-project

success "CodeBuild setup completed"