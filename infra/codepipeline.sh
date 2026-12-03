#!/bin/bash

# ==========================================
# Variables
# ==========================================

pipeline_name="$project_name-$env-pipeline"
codepipeline_role_name="$project_name-$env-codepipeline-role"

account_id=$(aws sts get-caller-identity \
    --query 'Account' \
    --output text)

artifact_bucket="$project_name-$env-artifacts-$account_id-$region"

# ==========================================
# Get CodePipeline IAM Role
# ==========================================

get-codepipeline-role(){

    codepipeline_role_arn=$(aws iam list-roles \
        --query "Roles[?RoleName=='$codepipeline_role_name'].Arn" \
        --output text)

    if [ -z "$codepipeline_role_arn" ]; then

        error "IAM Role $codepipeline_role_name does not exist"
        exit 1

    else

        exists "IAM Role $codepipeline_role_name"

    fi
}

# ==========================================
# Create Artifact Bucket
# ==========================================

create-artifact-bucket(){

    check_bucket=$(aws s3api list-buckets \
        --query "Buckets[?Name=='$artifact_bucket'].Name" \
        --output text)

    if [ -z "$check_bucket" ]; then

        aws s3api create-bucket \
            --bucket "$artifact_bucket" \
            --region "$region" \
	    --create-bucket-configuration LocationConstraint="$region"

        created "Artifact Bucket $artifact_bucket"

    else

        exists "Artifact Bucket $artifact_bucket"

    fi

    aws s3api put-bucket-tagging \
        --bucket "$artifact_bucket" \
        --region "$region" \
        --tagging "TagSet=[
            {Key=Name,Value=$artifact_bucket},
            {Key=Environment,Value=$env},
            {Key=Project,Value=$project_name}
        ]"

    success "Artifact Bucket Tags configured"
}

# ==========================================
# Prepare Pipeline JSON
# ==========================================

prepare-pipeline-json(){

    pipeline_json=$(cat << EOF
{
    "pipeline": {
        "name": "$pipeline_name",
        "roleArn": "$codepipeline_role_arn",
        "artifactStore": {
            "type": "S3",
            "location": "$artifact_bucket"
        },
        "pipelineType": "V2",
        "executionMode": "QUEUED",
        "stages": [
            {
                "name": "Source",
                "actions": [
                    {
                        "name": "Source",
                        "actionTypeId": {
                            "category": "Source",
                            "owner": "AWS",
                            "provider": "CodeCommit",
                            "version": "1"
                        },
                        "runOrder": 1,
                        "configuration": {
                            "RepositoryName": "$repo_name",
                            "BranchName": "$branch_name",
                            "PollForSourceChanges": "true",
                            "OutputArtifactFormat": "CODE_ZIP"
                        },
                        "outputArtifacts": [
                            {
                                "name": "SourceArtifact"
                            }
                        ]
                    }
                ]
            },
            {
                "name": "Build",
                "actions": [
                    {
                        "name": "Build",
                        "actionTypeId": {
                            "category": "Build",
                            "owner": "AWS",
                            "provider": "CodeBuild",
                            "version": "1"
                        },
                        "runOrder": 1,
                        "configuration": {
                            "ProjectName": "$build_project_name"
                        },
                        "inputArtifacts": [
                            {
                                "name": "SourceArtifact"
                            }
                        ],
                        "outputArtifacts": [
                            {
                                "name": "BuildArtifact"
                            }
                        ]
                    }
                ]
            },
            {
                "name": "Deploy",
                "actions": [
                    {
                        "name": "Deploy",
                        "actionTypeId": {
                            "category": "Deploy",
                            "owner": "AWS",
                            "provider": "CodeDeploy",
                            "version": "1"
                        },
                        "runOrder": 1,
                        "configuration": {
                            "ApplicationName": "$app_name",
                            "DeploymentGroupName": "$deployment_group_name"
                        },
                        "inputArtifacts": [
                            {
                                "name": "BuildArtifact"
                            }
                        ]
                    }
                ]
            }
        ]
    },
    "tags": [
        {
            "key": "Name",
            "value": "$pipeline_name"
        },
        {
            "key": "Environment",
            "value": "$env"
        },
        {
            "key": "Project",
            "value": "$project_name"
        }
    ]
}
EOF
)

    success "Pipeline Configuration prepared"
}

# ==========================================
# Create Pipeline
# ==========================================

create-pipeline(){

    check_pipeline=$(aws codepipeline list-pipelines \
        --region "$region" \
        --query "pipelines[?name=='$pipeline_name'].name" \
        --output text)

    if [ -z "$check_pipeline" ]; then

        prepare-pipeline-json

        pipeline_result=$(aws codepipeline create-pipeline \
            --cli-input-json "$pipeline_json" \
            --region "$region" \
            --query 'pipeline.name' \
            --output text)

        if [ -z "$pipeline_result" ]; then

            error "Error in creating Pipeline"
            exit 1

        fi

        created "Pipeline $pipeline_name"

    else

        exists "Pipeline $pipeline_name"

    fi
}

# ==========================================
# Main Execution
# ==========================================

get-codepipeline-role
create-artifact-bucket
create-pipeline

success "CodePipeline setup completed"
