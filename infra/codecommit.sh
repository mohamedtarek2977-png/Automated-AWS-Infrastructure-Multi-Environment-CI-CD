#!/bin/bash

# ==========================================
# Variables
# ==========================================

iam_user_name="$project_name-$env-user"
git_secret_name="$project_name-$env-git-credentials"

# ==========================================
# Create Repository
# ==========================================

create-repo(){

    check_repo=$(aws codecommit list-repositories \
        --region "$region" \
        --query "repositories[?repositoryName=='$repo_name'].repositoryId" \
        --output text)

    if [ -z "$check_repo" ]; then

        repo_id=$(aws codecommit create-repository \
            --repository-name "$repo_name" \
            --repository-description "Shared Application Repository" \
            --region "$region" \
            --tags Name="$repo_name",Environment=shared,Project="$project_name" \
            --query 'repositoryMetadata.repositoryId' \
            --output text)

        if [ -z "$repo_id" ]; then
            error "Error in creating Repository"
            exit 1
        fi

        created "Repository $repo_name | $repo_id"

    else

        repo_id=$check_repo

        exists "Repository $repo_name | $repo_id"

    fi

    repo_url=$(aws codecommit get-repository \
        --repository-name "$repo_name" \
        --region "$region" \
        --query 'repositoryMetadata.cloneUrlHttp' \
        --output text)

    echo "Repository URL = $repo_url"
}

# ==========================================
# Create Git HTTPS Credentials
# ==========================================

create-git-credentials(){

    git_secret_arn=$(aws secretsmanager list-secrets \
        --region "$region" \
        --query "SecretList[?Name=='$git_secret_name'].ARN" \
        --output text)

    check_credentials=$(aws iam list-service-specific-credentials \
        --user-name "$iam_user_name" \
        --service-name codecommit.amazonaws.com \
        --query "ServiceSpecificCredentials[?Status=='Active'].ServiceSpecificCredentialId" \
        --output text)

    if [ -n "$check_credentials" ]; then

        if [ -z "$git_secret_arn" ]; then
            error "Git Credentials exist but Secret is missing"
            error "Existing password cannot be retrieved"
            exit 1
        fi

        exists "Git Credentials for $iam_user_name"
        exists "Secret $git_secret_name"

    else

        git_credentials=$(aws iam create-service-specific-credential \
            --user-name "$iam_user_name" \
            --service-name codecommit.amazonaws.com \
            --query 'ServiceSpecificCredential' \
            --output json)

        if [ -z "$git_credentials" ]; then
            error "Error in creating Git Credentials"
            exit 1
        fi

        created "Git Credentials for $iam_user_name"

        if [ -z "$git_secret_arn" ]; then

            git_secret_arn=$(aws secretsmanager create-secret \
                --name "$git_secret_name" \
                --description "CodeCommit HTTPS Credentials" \
                --secret-string "$git_credentials" \
                --region "$region" \
                --tags Key=Name,Value="$git_secret_name" \
                       Key=Environment,Value="$env" \
                       Key=Project,Value="$project_name" \
                --query 'ARN' \
                --output text)

            if [ -z "$git_secret_arn" ]; then
                error "Error in creating Git Secret"
                exit 1
            fi

            created "Secret $git_secret_name"

        else

            secret_version=$(aws secretsmanager put-secret-value \
                --secret-id "$git_secret_arn" \
                --secret-string "$git_credentials" \
                --region "$region" \
                --query 'VersionId' \
                --output text)

            if [ -z "$secret_version" ]; then
                error "Error in updating Git Secret"
                exit 1
            fi

            success "Secret $git_secret_name updated"

        fi

        unset git_credentials

    fi
}

# ==========================================
# Create Branch
# ==========================================

create-branch(){

    local target_branch="$1"

    check_branch=$(aws codecommit list-branches \
        --repository-name "$repo_name" \
        --region "$region" \
        --query "branches[?@=='$target_branch']" \
        --output text)

    if [ -z "$check_branch" ]; then

        commit_id=$(aws codecommit list-branches \
            --repository-name "$repo_name" \
            --region "$region" \
            --query "branches[?@=='master']" \
            --output text)

        if [ -z "$commit_id" ]; then

            error "Master Branch does not exist"
            echo "Push the initial application commit first"
            exit 1

        fi

        commit_id=$(aws codecommit get-branch \
            --repository-name "$repo_name" \
            --branch-name master \
            --region "$region" \
            --query 'branch.commitId' \
            --output text)

        aws codecommit create-branch \
            --repository-name "$repo_name" \
            --branch-name "$target_branch" \
            --commit-id "$commit_id" \
            --region "$region"

        created "Branch $target_branch"

    else

        exists "Branch $target_branch"

    fi
}

# ==========================================
# Main Execution
# ==========================================

create-repo
create-git-credentials
create-branch "$branch_name"

success "CodeCommit setup completed"