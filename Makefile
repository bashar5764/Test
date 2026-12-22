IMAGE_NAME ?= beryllium-arch-builder:latest
UI ?= phosh
KERNEL_TAG ?= sdm845-6.18.2-r0
ROOTFS_SIZE_MB ?= 4096
CA_MOUNT := $(if $(wildcard /etc/ssl/certs/ca-certificates.crt),-v /etc/ssl/certs/ca-certificates.crt:/etc/ssl/certs/ca-certificates.crt:ro,)
DOCKER_RUN = docker run --rm --privileged \
	-v "$(CURDIR):/workspace" \
	$(CA_MOUNT) \
	-e UI="$(UI)" \
	-e KERNEL_TAG="$(KERNEL_TAG)" \
	-e ROOTFS_SIZE_MB="$(ROOTFS_SIZE_MB)" \
	$(IMAGE_NAME)

.PHONY: help docker-build kernel packages rootfs bootimg bootimg-minimal all test clean

help:
	@echo "Arch Linux ARM Mainline Port for Xiaomi Poco F1 (beryllium)"
	@echo ""
	@echo "Targets:"
	@echo "  make docker-build     Build the reproducible x86_64->aarch64 Docker toolchain image"
	@echo "  make kernel           Cross-compile sdm845-mainline kernel + Tianma/EBBG DTBs"
	@echo "  make packages         Build in-repo Arch Linux ARM PKGBUILDs into pkg-repo/"
	@echo "  make rootfs UI=phosh  Build Arch Linux ARM 4K-ext4 rootfs (phosh|plasma-mobile|sxmo|headless)"
	@echo "  make bootimg          Pack boot-tianma.img and boot-ebbg.img (requires initramfs)"
	@echo "  make bootimg-minimal  Pack boot-tianma.img and boot-ebbg.img with minimal test initramfs"
	@echo "  make all UI=phosh     Run complete end-to-end build pipeline inside Docker"
	@echo "  make test             Run automated verification suite (lint, manifests, bootimg geometry)"
	@echo "  make clean            Remove build/, work/, out/, and pkg-repo/"

docker-build:
	docker build -f docker/Dockerfile.builder -t $(IMAGE_NAME) .

kernel:
	$(DOCKER_RUN) ./scripts/build-kernel.sh

packages:
	$(DOCKER_RUN) ./scripts/build-packages.sh

rootfs:
	$(DOCKER_RUN) ./scripts/build-rootfs.sh

bootimg:
	$(DOCKER_RUN) ./scripts/build-bootimg.sh

bootimg-minimal:
	$(DOCKER_RUN) ./scripts/build-bootimg.sh --minimal-initramfs

all:
	$(DOCKER_RUN) ./scripts/build-all.sh

test:
	$(DOCKER_RUN) ./tests/run-tests.sh

clean:
	rm -rf build work out pkg-repo
