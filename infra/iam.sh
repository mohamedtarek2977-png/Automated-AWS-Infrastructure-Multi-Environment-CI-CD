#!/bin/bash

# ==========================================
# Variables
# ==========================================

iam_user_name="$project_name-$env-user"

ec2_role_name="$project_name-$env-ec2-role"
codedeploy_role_name="$project_name-$env-codedeploy-role"
codebuild_role_name="$project_name-$env-codebuild-role"
codepipeline_role_name="$project_name-$env-codepipeline-role"

instance_profile_name="$project_name-$env-ec2-profile"

account_id=$(aws sts get-caller-identity \
    --query 'Account' \
    --output text)

# Names used in the next scripts

# Repository name comes from conf-qc.sh or conf-prod.sh
if [ -z "$repo_name" ]; then
    error "Repository name is missing from configuration"
    exit 1
fi
build_project_name="$project_name-$env-build"
artifact_bucket="$project_name-$env-artifacts-$account_id-$region"

# ==========================================
# Create IAM User
# ==========================================

create-user(){

    check_user=$(aws iam list-users \
        --query "Users[?UserName=='$iam_user_name'].Arn" \
        --output text)

    if [ -z "$check_user" ]; then

        user_arn=$(aws iam create-user \
            --user-name "$iam_user_name" \
            --tags Key=Name,Value="$iam_user_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'User.Arn' \
            --output text)

        if [ -z "$user_arn" ]; then
            error "Error in creating IAM User"
            exit 1
        fi

        created "IAM User $iam_user_name"

    else

        exists "IAM User $iam_user_name"
        user_arn=$check_user

        aws iam tag-user \
            --user-name "$iam_user_name" \
            --tags Key=Name,Value="$iam_user_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"

    fi

}

# ==========================================
# Create IAM Role
# ==========================================

# $1 = Role Name
# $2 = AWS Service

create-role(){

    local role_name="$1"
    local service_name="$2"

    check_role=$(aws iam list-roles \
        --query "Roles[?RoleName=='$role_name'].Arn" \
        --output text)

    if [ -z "$check_role" ]; then

        trust_policy=$(cat <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "$service_name"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}
EOF
)

        role_arn=$(aws iam create-role \
            --role-name "$role_name" \
            --assume-role-policy-document "$trust_policy" \
            --tags Key=Name,Value="$role_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'Role.Arn' \
            --output text)

        if [ -z "$role_arn" ]; then
            error "Error in creating IAM Role"
            exit 1
        fi

        created "IAM Role $role_name"

    else

        exists "IAM Role $role_name"
        role_arn=$check_role

        aws iam tag-role \
            --role-name "$role_name" \
            --tags Key=Name,Value="$role_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"

    fi

}

# ==========================================
# Create IAM Policy
# ==========================================

# $1 = Policy Name
# $2 = Policy Document

create-policy(){

    local policy_name="$1"
    local policy_document="$2"

    check_policy=$(aws iam list-policies \
        --scope Local \
        --query "Policies[?PolicyName=='$policy_name'].Arn" \
        --output text)

    if [ -z "$check_policy" ]; then

        policy_arn=$(aws iam create-policy \
            --policy-name "$policy_name" \
            --policy-document "$policy_document" \
            --tags Key=Name,Value="$policy_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'Policy.Arn' \
            --output text)

        if [ -z "$policy_arn" ]; then
            error "Error in creating IAM Policy"
            exit 1
        fi

        created "IAM Policy $policy_name"

    else

        policy_arn=$check_policy

        default_version=$(aws iam get-policy \
            --policy-arn "$policy_arn" \
            --query 'Policy.DefaultVersionId' \
            --output text)

        current_document=$(aws iam get-policy-version \
            --policy-arn "$policy_arn" \
            --version-id "$default_version" \
            --query 'PolicyVersion.Document' \
            --output json)

        # Normalize JSON before comparing (Python 3 is required).
        current_json=$(printf '%s' "$current_document" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin),sort_keys=True))')
        desired_json=$(printf '%s' "$policy_document" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin),sort_keys=True))')

        if [ "$current_json" == "$desired_json" ]; then
            exists "IAM Policy $policy_name"
        else
            version_count=$(aws iam list-policy-versions \
                --policy-arn "$policy_arn" \
                --query 'length(Versions)' \
                --output text)

            if [ "$version_count" == "5" ]; then
                oldest_version=$(aws iam list-policy-versions \
                    --policy-arn "$policy_arn" \
                    --query 'sort_by(Versions[?IsDefaultVersion==`false`], &CreateDate)[0].VersionId' \
                    --output text)

                aws iam delete-policy-version \
                    --policy-arn "$policy_arn" \
                    --version-id "$oldest_version"
            fi

            aws iam create-policy-version \
                --policy-arn "$policy_arn" \
                --policy-document "$policy_document" \
                --set-as-default > /dev/null

            success "IAM Policy $policy_name updated"
        fi

        aws iam tag-policy \
            --policy-arn "$policy_arn" \
            --tags Key=Name,Value="$policy_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"

    fi

}

# ==========================================
# Attach Policy to Role
# ==========================================

# $1 = Role Name
# $2 = Policy ARN

attach-role-policy(){

    local role_name="$1"
    local target_policy_arn="$2"

    check_attachment=$(aws iam list-attached-role-policies \
        --role-name "$role_name" \
        --query "AttachedPolicies[?PolicyArn=='$target_policy_arn'].PolicyArn" \
        --output text)

    if [ -z "$check_attachment" ]; then

        aws iam attach-role-policy \
            --role-name "$role_name" \
            --policy-arn "$target_policy_arn"

        success "Policy ${target_policy_arn##*/} attached to $role_name"

    else

        exists "Policy ${target_policy_arn##*/} attached to $role_name"

    fi
}

# ==========================================
# Attach Policy to User
# ==========================================

# $1 = User Name
# $2 = Policy ARN

attach-user-policy(){

    local user_name="$1"
    local target_policy_arn="$2"

    check_attachment=$(aws iam list-attached-user-policies \
        --user-name "$user_name" \
        --query "AttachedPolicies[?PolicyArn=='$target_policy_arn'].PolicyArn" \
        --output text)

    if [ -z "$check_attachment" ]; then

        aws iam attach-user-policy \
            --user-name "$user_name" \
            --policy-arn "$target_policy_arn"

        success "Policy ${target_policy_arn##*/} attached to $user_name"

    else

        exists "Policy ${target_policy_arn##*/} attached to $user_name"

    fi
}

# ==========================================
# Create Instance Profile
# ==========================================

create-instance-profile(){

    check_profile=$(aws iam list-instance-profiles \
        --query "InstanceProfiles[?InstanceProfileName=='$instance_profile_name'].Arn" \
        --output text)

    if [ -z "$check_profile" ]; then

        instance_profile_arn=$(aws iam create-instance-profile \
            --instance-profile-name "$instance_profile_name" \
            --tags Key=Name,Value="$instance_profile_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'InstanceProfile.Arn' \
            --output text)

        if [ -z "$instance_profile_arn" ]; then
            error "Error in creating Instance Profile"
            exit 1
        fi

        created "Instance Profile $instance_profile_name"

    else

        exists "Instance Profile $instance_profile_name"
        instance_profile_arn=$check_profile

        aws iam tag-instance-profile \
            --instance-profile-name "$instance_profile_name" \
            --tags Key=Name,Value="$instance_profile_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"

    fi

}

# ==========================================
# Add EC2 Role to Instance Profile
# ==========================================

add-role-to-profile(){

    check_role=$(aws iam get-instance-profile \
        --instance-profile-name "$instance_profile_name" \
        --query 'InstanceProfile.Roles[*].RoleName' \
        --output text)

    if [ -z "$check_role" ]; then

        aws iam add-role-to-instance-profile \
            --instance-profile-name "$instance_profile_name" \
            --role-name "$ec2_role_name"

        success "EC2 Role added to Instance Profile"

    elif [ "$check_role" == "$ec2_role_name" ]; then

        exists "EC2 Role in Instance Profile"

    else

        error "Instance Profile contains another Role"
        exit 1

    fi
}

# ==========================================
# IAM User Policy
# ==========================================

create-codecommit-policy(){

    codecommit_policy=$(cat <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "codecommit:GitPull",
                "codecommit:GitPush",
                "codecommit:GetRepository",
                "codecommit:GetBranch",
                "codecommit:ListBranches"
            ],
            "Resource": "arn:aws:codecommit:$region:$account_id:$repo_name"
        }
    ]
}
EOF
)

    create-policy "$project_name-$env-codecommit-policy" "$codecommit_policy"

    codecommit_policy_arn=$policy_arn

    attach-user-policy "$iam_user_name" "$codecommit_policy_arn"
}

# ==========================================
# EC2 Role and Policy
# ==========================================

create-ec2-iam(){

    create-role "$ec2_role_name" "ec2.amazonaws.com"

    ec2_role_arn=$role_arn

    ec2_policy=$(cat <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:GetObjectVersion"
            ],
            "Resource": "arn:aws:s3:::$artifact_bucket/*"
        },
        {
            "Effect": "Allow",
            "Action": [
                "s3:ListBucket",
                "s3:GetBucketLocation"
            ],
            "Resource": "arn:aws:s3:::$artifact_bucket"
        }
    ]
}
EOF
)

    create-policy "$project_name-$env-ec2-policy" "$ec2_policy"

    ec2_policy_arn=$policy_arn

    attach-role-policy "$ec2_role_name" "$ec2_policy_arn"

    attach-role-policy "$ec2_role_name" \
        "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"

    create-instance-profile

    add-role-to-profile
}

# ==========================================
# CodeDeploy Role and Policy
# ==========================================

create-codedeploy-iam(){

    create-role "$codedeploy_role_name" "codedeploy.amazonaws.com"

    codedeploy_role_arn=$role_arn

    attach-role-policy "$codedeploy_role_name" \
        "arn:aws:iam::aws:policy/service-role/AWSCodeDeployRole"
}

# ==========================================
# CodeBuild Role and Policy
# ==========================================

create-codebuild-iam(){

    create-role "$codebuild_role_name" "codebuild.amazonaws.com"

    codebuild_role_arn=$role_arn

    codebuild_policy=$(cat <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "logs:CreateLogGroup",
                "logs:CreateLogStream",
                "logs:PutLogEvents"
            ],
            "Resource": [
                "arn:aws:logs:$region:$account_id:log-group:/aws/codebuild/$build_project_name",
                "arn:aws:logs:$region:$account_id:log-group:/aws/codebuild/$build_project_name:*"
            ]
        },
        {
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:GetObjectVersion",
                "s3:PutObject"
            ],
            "Resource": "arn:aws:s3:::$artifact_bucket/*"
        },
        {
            "Effect": "Allow",
            "Action": [
                "s3:GetBucketAcl",
                "s3:GetBucketLocation",
                "s3:ListBucket"
            ],
            "Resource": "arn:aws:s3:::$artifact_bucket"
        },
        {
            "Effect": "Allow",
            "Action": [
                "codecommit:GitPull"
            ],
            "Resource": "arn:aws:codecommit:$region:$account_id:$repo_name"
        }
    ]
}
EOF
)

    create-policy "$project_name-$env-codebuild-policy" "$codebuild_policy"

    codebuild_policy_arn=$policy_arn

    attach-role-policy "$codebuild_role_name" "$codebuild_policy_arn"
}

# ==========================================
# CodePipeline Role and Policy
# ==========================================

create-codepipeline-iam(){

    create-role "$codepipeline_role_name" "codepipeline.amazonaws.com"

    codepipeline_role_arn=$role_arn

    codepipeline_policy=$(cat <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "codecommit:GetBranch",
                "codecommit:GetCommit",
                "codecommit:GetRepository",
                "codecommit:UploadArchive",
                "codecommit:GetUploadArchiveStatus",
                "codecommit:CancelUploadArchive"
            ],
            "Resource": "arn:aws:codecommit:$region:$account_id:$repo_name"
        },
        {
            "Effect": "Allow",
            "Action": [
                "codebuild:StartBuild",
                "codebuild:BatchGetBuilds"
            ],
            "Resource": "arn:aws:codebuild:$region:$account_id:project/$build_project_name"
        },
        {
            "Effect": "Allow",
            "Action": [
                "codedeploy:CreateDeployment",
                "codedeploy:GetApplication",
                "codedeploy:GetApplicationRevision",
                "codedeploy:RegisterApplicationRevision",
                "codedeploy:GetDeployment",
                "codedeploy:GetDeploymentConfig"
            ],
            "Resource": "*"
        },
        {
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:GetObjectVersion",
                "s3:PutObject"
            ],
            "Resource": "arn:aws:s3:::$artifact_bucket/*"
        },
        {
            "Effect": "Allow",
            "Action": [
                "s3:GetBucketVersioning",
                "s3:GetBucketAcl",
                "s3:GetBucketLocation"
            ],
            "Resource": "arn:aws:s3:::$artifact_bucket"
        }
    ]
}
EOF
)

    create-policy "$project_name-$env-codepipeline-policy" "$codepipeline_policy"

    codepipeline_policy_arn=$policy_arn

    attach-role-policy "$codepipeline_role_name" "$codepipeline_policy_arn"
}

# ==========================================
# Main Execution
# ==========================================

create-user

create-codecommit-policy

create-ec2-iam

create-codedeploy-iam

create-codebuild-iam

create-codepipeline-iam

success "IAM setup completed"
