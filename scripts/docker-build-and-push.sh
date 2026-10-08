#!/bin/bash

if [ $# -ne 3 ]; then
  echo "Usage: $0 <APP_NAME> <BUILD_FROM_SOURCE> <ARCH>"
  exit 1
fi

APP_NAME=$1
BUILD_FROM_SOURCE=$(echo "$2" | tr '[:upper:]' '[:lower:]')
ARCH=$3

# check again if LITELLM_VERSION is set if script is used standalone
source .env
if [[ (-z "$LITELLM_VERSION") || ("$LITELLM_VERSION" == "placeholder") ]]; then
    echo "LITELLM_VERSION must be set in .env file"
    exit 1
fi

if [ "$BUILD_FROM_SOURCE" = "true" ]; then
    echo "Building from source..."
    if [ ! -d "litellm-source" ]; then
        echo "Fetching source for LiteLLM version ${LITELLM_VERSION}"
        mkdir litellm-source
        curl -L https://github.com/BerriAI/litellm/archive/refs/tags/${LITELLM_VERSION}.tar.gz | tar -xz -C litellm-source --strip-components=1
    else
        LITELLM_SOURCE_VERSION=$(yq '.tool.poetry.version' litellm-source/pyproject.toml)
        if [ v"$LITELLM_SOURCE_VERSION" != "$LITELLM_VERSION" ]; then
            echo "Your specified version ${LITELLM_VERSION} does not match the source version ${LITELLM_SOURCE_VERSION}"
            echo "Please remove the litellm-source directory manually and re-run this script when you change the version number"
            exit 1
        else
            echo "Source version ${LITELLM_VERSION} already exists, skipping fetching".
        fi
    fi

    cd litellm-source
fi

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

# Build a multi-arch manifest instead of a single-arch image.
# Why: the image used to be built only for the architecture named by CPU_ARCHITECTURE,
# so a build host of a different arch needed QEMU/binfmt registered or the build died
# with "exec format error". A multi-arch manifest removes that coupling entirely —
# the same tag runs on x86_64 and arm64 tasks, and ECS/EKS pulls the matching variant.
# Override PLATFORMS to build fewer arches (e.g. PLATFORMS=linux/arm64) for a faster build.
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
echo "Platforms: $PLATFORMS"

# Multi-platform builds need the docker-container driver; the default "docker" driver
# can only produce a single arch. Reuse the builder across runs if it already exists.
BUILDER_NAME="litellm-multiarch"
if ! docker buildx inspect "$BUILDER_NAME" >/dev/null 2>&1; then
    echo "Creating buildx builder $BUILDER_NAME"
    docker buildx create --name "$BUILDER_NAME" --driver docker-container --bootstrap
fi

# Cross-arch stages still need QEMU for any RUN instruction. Registering is idempotent
# and cheap; without it a foreign-arch build fails with "exec format error".
if [ -z "${SKIP_BINFMT:-}" ]; then
    docker run --privileged --rm tonistiigi/binfmt --install all >/dev/null 2>&1 || \
        echo "WARNING: could not register QEMU binfmt handlers; a cross-arch build may fail"
fi

ECR_IMAGE="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$APP_NAME:${LITELLM_VERSION}"
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

# --push is required: a multi-arch result cannot be loaded into the local docker image
# store, so build and push are a single step (no separate docker tag/push).
echo "Building and pushing $ECR_IMAGE for $PLATFORMS"
docker buildx build \
    --builder "$BUILDER_NAME" \
    --platform "$PLATFORMS" \
    --build-arg LITELLM_VERSION=${LITELLM_VERSION} \
    -t "$ECR_IMAGE" \
    --push .

echo "Pushed $ECR_IMAGE"
docker buildx imagetools inspect "$ECR_IMAGE" --format '{{range .Manifest.Manifests}}  {{.Platform.OS}}/{{.Platform.Architecture}}
{{end}}' 2>/dev/null || true
