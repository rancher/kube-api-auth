TARGETS := $(shell ls scripts)

# The following are set by rancher/ecm-distro-tools/actions/publish-image:
#   REPO             <registry>/<repo> to push to
#   TAG              tag to push
#   TARGET_PLATFORMS platforms to build, comma separated
#   IID_FILE_FLAG    --iidfile flag, required for signing the pushed image
IMAGE ?= kube-api-auth
REPO ?= rancher
TAG ?= dev
TARGET_PLATFORMS ?= linux/amd64,linux/arm64
IMAGE_NAME ?= $(REPO)/$(IMAGE):$(TAG)

$(TARGETS):
	@./scripts/$@

.DEFAULT_GOAL := ci

# Builds the image for TARGET_PLATFORMS and pushes it to IMAGE_NAME.
# Final releases (vX.Y.Z) are also tagged latest, unless TAG_LATEST=false.
# The BCI base image is pinned by digest, and the pinned reference is recorded
# in the image labels.
.PHONY: push-image
push-image:
	@latest=""; \
	if [ "$(TAG_LATEST)" != false ] && echo "$(TAG)" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$$'; then \
		latest="--tag $(REPO)/$(IMAGE):latest"; \
	fi; \
	base_tag=$$(awk -F= '/^ARG BASE_IMAGE=/ {print $$2; exit}' Dockerfile); \
	[ -n "$$base_tag" ] || { echo "could not parse BASE_IMAGE from Dockerfile" >&2; exit 1; }; \
	base_digest=$$(docker buildx imagetools inspect "$$base_tag" \
		--format '{{.Manifest.Digest}}'); \
	base_image=$$(docker buildx imagetools inspect "$$base_tag" --format '{{json .Image}}' \
		| jq -er '[.[].config.Labels."org.opensuse.reference"] | unique \
			| if length == 1 then .[0] else error("base image ref differs across platforms") end'); \
	docker buildx build \
		$(IID_FILE_FLAG) \
		$(BUILDX_ARGS) \
		--platform=$(TARGET_PLATFORMS) \
		--build-arg VERSION=$(TAG) \
		--label org.opencontainers.image.version=$(TAG) \
		--label org.opencontainers.image.revision=$$(git rev-parse HEAD) \
		--label org.opencontainers.image.created=$$(date -u +%Y-%m-%dT%H:%M:%SZ) \
		--build-arg BASE_IMAGE="$$base_image" \
		--build-arg BASE_DIGEST="$$base_digest" \
		--tag $(IMAGE_NAME) \
		$$latest \
		--push \
		.

# Same as push-image, with an SBOM and max-mode provenance attached.
.PHONY: push-prime-image
push-prime-image:
	BUILDX_ARGS="--sbom=true --attest type=provenance,mode=max" \
	$(MAKE) push-image TAG_LATEST=false

.PHONY: $(TARGETS)
