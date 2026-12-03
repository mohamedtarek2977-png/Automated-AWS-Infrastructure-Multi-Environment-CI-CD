#!/bin/bash

# ==========================================
# Variables
# ==========================================

app_name="$project_name-$env-app"
deployment_group_name="$project_name-$env-dg"
asg_name="$project_name-$env-asg"
codedeploy_role_name="$project_name-$env-codedeploy-role"

deployment_config="CodeDeployDefault.OneAtATime"

# ==========================================
# Get CodeDeploy IAM Role
# ==========================================

get-codedeploy-role(){

    codedeploy_role_arn=$(aws iam list-roles \
        --query "Roles[?RoleName=='$codedeploy_role_name'].Arn" \
        --output text)

    if [ -z "$codedeploy_role_arn" ]; then

        error "IAM Role $codedeploy_role_name does not exist"
        exit 1

    else

        exists "IAM Role $codedeploy_role_name"

    fi
}

# ==========================================
# Check Auto Scaling Group
# ==========================================

check-asg(){

    asg_arn=$(aws autoscaling describe-auto-scaling-groups \
        --auto-scaling-group-names "$asg_name" \
        --region "$region" \
        --query 'AutoScalingGroups[*].AutoScalingGroupARN' \
        --output text)

    if [ -z "$asg_arn" ]; then

        error "Auto Scaling Group $asg_name does not exist"
        exit 1

    else

        exists "Auto Scaling Group $asg_name"

    fi
}

# ==========================================
# Create CodeDeploy Application
# ==========================================

create-application(){

    check_app=$(aws deploy list-applications \
        --region "$region" \
        --query "applications[?@=='$app_name']" \
        --output text)

    if [ -z "$check_app" ]; then

        app_id=$(aws deploy create-application \
            --application-name "$app_name" \
            --compute-platform Server \
            --region "$region" \
            --tags Key=Name,Value="$app_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'applicationId' \
            --output text)

        if [ -z "$app_id" ]; then

            error "Error in creating CodeDeploy Application"
            exit 1

        fi

        created "CodeDeploy Application $app_name | $app_id"

    else

        app_id=$(aws deploy get-application \
            --application-name "$app_name" \
            --region "$region" \
            --query 'application.applicationId' \
            --output text)

        exists "CodeDeploy Application $app_name | $app_id"

    fi
}

# ==========================================
# Create Deployment Group
# ==========================================

create-deployment-group(){

    check_dg=$(aws deploy list-deployment-groups \
        --application-name "$app_name" \
        --region "$region" \
        --query "deploymentGroups[?@=='$deployment_group_name']" \
        --output text)

    if [ -z "$check_dg" ]; then

        deployment_group_id=$(aws deploy create-deployment-group \
            --application-name "$app_name" \
            --deployment-group-name "$deployment_group_name" \
            --deployment-config-name "$deployment_config" \
            --service-role-arn "$codedeploy_role_arn" \
            --auto-scaling-groups "$asg_name" \
            --deployment-style deploymentType=IN_PLACE,deploymentOption=WITHOUT_TRAFFIC_CONTROL \
            --termination-hook-enabled \
            --region "$region" \
            --tags Key=Name,Value="$deployment_group_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'deploymentGroupId' \
            --output text)

        if [ -z "$deployment_group_id" ]; then

            error "Error in creating Deployment Group"
            exit 1

        fi

        created "Deployment Group $deployment_group_name | $deployment_group_id"

    else

        deployment_group_id=$(aws deploy get-deployment-group \
            --application-name "$app_name" \
            --deployment-group-name "$deployment_group_name" \
            --region "$region" \
            --query 'deploymentGroupInfo.deploymentGroupId' \
            --output text)

        exists "Deployment Group $deployment_group_name | $deployment_group_id"

    fi
}

# ==========================================
# Main Execution
# ==========================================

get-codedeploy-role
check-asg
create-application
create-deployment-group

success "CodeDeploy setup completed"