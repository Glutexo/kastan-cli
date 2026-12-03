SWIFT ?= swift
DOCKER ?= docker
GIT ?= git
PREFIX ?= $(HOME)/.local

CLI_IMAGE ?= kastan-cli:local
CONTAINER_VERSION ?= $(shell sed -n 's/.*let version = "\([^"]*\)".*/\1/p' Sources/KastanCLI/kastan.swift)
CONTAINER_REVISION ?= $(shell $(GIT) rev-parse --verify HEAD 2>/dev/null || printf '%s' unknown)

.DEFAULT_GOAL := build

.PHONY: build install-cli test container-images test-container-images

build:
	$(SWIFT) build --force-resolved-versions --product kastan-cli

install-cli: ## Build and install the kastan command and its resources.
	$(SWIFT) build --configuration release --force-resolved-versions --product kastan-cli
	@build_dir="$$($(SWIFT) build --configuration release --force-resolved-versions --show-bin-path)" && \
		sh Scripts/install-cli.sh "$$build_dir" "$(PREFIX)"

test:
	$(SWIFT) test --force-resolved-versions

container-images:
	$(DOCKER) build \
		--build-arg KASTAN_VERSION="$(CONTAINER_VERSION)" \
		--build-arg KASTAN_REVISION="$(CONTAINER_REVISION)" \
		--target cli \
		--tag "$(CLI_IMAGE)" \
		.

test-container-images: container-images ## Smoke-test the container entry points and CLI resources.
	@test "$$($(DOCKER) run --rm "$(CLI_IMAGE)" --version)" = "$(CONTAINER_VERSION)"
	$(DOCKER) run --rm "$(CLI_IMAGE)" --language cs --help | grep -F '🌰 Použití:'
