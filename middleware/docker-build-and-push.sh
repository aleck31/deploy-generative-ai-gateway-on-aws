#!/bin/bash

if [ $# -ne 2 ]; then
  echo "Usage: $0 <APP_NAME> <ARCH>"
  exit 1
fi

APP_NAME=$1
ARCH=$2

AWS_REGION=$(aws ec2 describe-availability-zones --output text --query 'AvailabilityZones[0].[RegionName]')
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query "Account" --output text)

# Check if the repository already exists
REPO_EXISTS=$(aws ecr describe-repositories --repository-names $APP_NAME 2>/dev/null)

if [ -z "$REPO_EXISTS" ]; then
    # Repository does not exist, create it with tag
    aws ecr create-repository --repository-name $APP_NAME --tags Key=project,Value=llmgateway
else
    echo "Repository $APP_NAME already exists, checking tags..."
    
    # Get current tags for the repository
    CURRENT_TAGS=$(aws ecr list-tags-for-resource --resource-arn arn:aws:ecr:${AWS_REGION}:${AWS_ACCOUNT_ID}:repository/${APP_NAME})
    
    # Check if project=llmgateway tag exists
    if ! echo "$CURRENT_TAGS" | grep -q '"Key": "project".*"Value": "llmgateway"'; then
        echo "Adding project=llmgateway tag..."
        aws ecr tag-resource \
            --resource-arn arn:aws:ecr:${AWS_REGION}:${AWS_ACCOUNT_ID}:repository/${APP_NAME} \
            --tags Key=project,Value=llmgateway
    else
        echo "Tag project=llmgateway already exists."
    fi
fi

echo $ARCH

# Multi-arch manifest — see scripts/docker-build-and-push.sh for the rationale.
# Note this image has RUN steps (pip install), so the foreign architecture is built
# under QEMU and is noticeably slower than the native one.
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
echo "Platforms: $PLATFORMS"

BUILDER_NAME="litellm-multiarch"
if ! docker buildx inspect "$BUILDER_NAME" >/dev/null 2>&1; then
    echo "Creating buildx builder $BUILDER_NAME"
    docker buildx create --name "$BUILDER_NAME" --driver docker-container --bootstrap
fi

if [ -z "${SKIP_BINFMT:-}" ]; then
    docker run --privileged --rm tonistiigi/binfmt --install all >/dev/null 2>&1 || \
        echo "WARNING: could not register QEMU binfmt handlers; a cross-arch build may fail"
fi

ECR_IMAGE="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$APP_NAME:latest"
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

echo "Building and pushing $ECR_IMAGE for $PLATFORMS"
docker buildx build \
    --builder "$BUILDER_NAME" \
    --platform "$PLATFORMS" \
    -t "$ECR_IMAGE" \
    --push .

echo "Pushed $ECR_IMAGE"
docker buildx imagetools inspect "$ECR_IMAGE" --format '{{range .Manifest.Manifests}}  {{.Platform.OS}}/{{.Platform.Architecture}}
{{end}}' 2>/dev/null || true