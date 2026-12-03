# Automated AWS Infrastructure \& Multi-Environment CI/CD Pipeline

**End-to-End Cloud Automation Using Bash \& AWS CLI**

!\[AWS](https://img.shields.io/badge/Cloud-AWS-FF9900)
!\[Bash](https://img.shields.io/badge/Automation-Bash-4EAA25)
!\[CI/CD](https://img.shields.io/badge/DevOps-CI%2FCD-blue)

## Project Overview

MEZA is an AWS infrastructure and CI/CD automation project built using Bash scripting and the AWS CLI. It demonstrates how cloud infrastructure and application delivery can be automated across QC and Production environments without relying on a dedicated infrastructure-as-code framework.



\## 🎬 Project Demo



Watch the full demonstration of the automated AWS

infrastructure and multi-environment CI/CD pipeline.



\[!\[Watch Project Demo]

(https://youtu.be/et-zmGDKSPQ)

\*\*Click on the image above to watch the full demo.\*\*

## 

## Architecture

```mermaid
flowchart TD
    A\[Source Code - AWS CodeCommit] --> B\[AWS CodePipeline]
    B --> C\[AWS CodeBuild]
    C --> D\[S3 Build Artifacts]
    D --> E\[AWS CodeDeploy]
    E --> F\[QC Environment]
    E --> G\[Production Environment]
    H\[Load Balancer] --> I\[EC2 Auto Scaling Group]
    J\[Route 53] --> H
```

The diagram is a conceptual overview of the delivery workflow and application infrastructure, rather than an exact deployment topology.

## Key Features

* Automated VPC, public and private subnet, internet gateway and route table provisioning.
* IAM roles and policies for AWS services.
* EC2 launch templates, Auto Scaling and load balancing.
* DNS configuration using Amazon Route 53.
* SSH key management using AWS Secrets Manager.
* CI/CD automation using CodeCommit, CodeBuild, CodeDeploy and CodePipeline.
* Separate QC and Production environments.
* Resource discovery, tagging and reuse on repeated runs where implemented.
* Automated infrastructure cleanup.

## Technology Stack

|Category|Technologies|
|-|-|
|Automation|Bash, AWS CLI|
|Networking|VPC, Subnets, Route Tables, Internet Gateway|
|Compute|EC2, Auto Scaling, Elastic Load Balancing|
|Security|IAM, Security Groups, Secrets Manager|
|CI/CD|CodeCommit, CodeBuild, CodeDeploy, CodePipeline|
|Storage and DNS|Amazon S3, Route 53|
|Application|.NET|

## CI/CD Workflow

1. Source code is stored in AWS CodeCommit.
2. AWS CodePipeline orchestrates the delivery stages.
3. AWS CodeBuild builds the application using `buildspec.yml`.
4. Build artifacts are stored in Amazon S3.
5. AWS CodeDeploy deploys the application using `appspec.yml` and deployment scripts.
6. Changes are validated in QC before promotion to Production.

## Repository Components

|Component|Purpose|
|-|-|
|`infra/`|Infrastructure provisioning scripts|
|`scripts/`|Application deployment lifecycle scripts|
|`buildspec.yml`|CodeBuild instructions|
|`appspec.yml`|CodeDeploy configuration|
|`main.cs`|Application source code|
|`srv02.csproj`|.NET project configuration|
|`codecommit.sh`|Source repository automation|
|`codebuild.sh`|Build project automation|
|`codedeploy.sh`|Deployment automation|
|`codepipeline.sh`|Pipeline automation|
|`pipeline.sh`|Pipeline orchestration|

## Getting Started

### Prerequisites

* AWS account and appropriately scoped IAM permissions
* AWS CLI v2 configured with an authorized profile
* Bash environment (Linux, WSL or Git Bash)
* Git

```bash
aws --version
aws sts get-caller-identity
```

Review the environment configuration, AWS region, resource names and permissions before running the provisioning scripts. Follow the infrastructure and pipeline scripts in their documented dependency order. Never commit AWS credentials or private keys.

**Cost warning:** Deploying this project to AWS can incur charges. Review service pricing and clean up resources when testing is complete.

## Engineering Approach

* Modular scripts organized around AWS services.
* Resource discovery before creation to reduce duplicate provisioning.
* Environment-specific configuration and consistent resource tagging.
* Separation of infrastructure provisioning from application delivery.
* Repeatable deployment and cleanup workflows.

## Future Improvements

* Add automated validation and integration tests.
* Introduce deployment approval gates and rollback validation.
* Expand monitoring and centralized logging.
* Strengthen least-privilege IAM policies and secret rotation.
* Evaluate Terraform or CloudFormation for declarative infrastructure management.

## Author

Mohamed Tarek — IT Specialist | DevOps and Cloud Engineering

