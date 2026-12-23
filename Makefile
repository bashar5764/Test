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

.PHONY: help docker-build kernel packages rootfs bootimg bootimg-minimal recovery-zips release-bundle all test audit vm-smoke vm-screenshots clean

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
	@echo "  make recovery-zips    Build TWRP/OrangeFox flashable recovery zips into out/release/"
	@echo "  make release-bundle   Compress rootfs + build recovery zips + SHA256SUMS for GitHub Releases"
	@echo "  make all UI=phosh     Run complete end-to-end build pipeline inside Docker"
	@echo "  make test             Run automated verification suite (lint, manifests, geometry, mock-TWRP)"
	@echo "  make audit UI=phosh   Run deep rootfs stability audit (systemd units, CA trust, initramfs, e2fsck)"
	@echo "  make vm-smoke         Boot built rootfs in qemu-system-aarch64 and assert Phosh/systemd health"
	@echo "  make vm-screenshots   Boot built rootfs in qemu-system-aarch64 and capture docs/screenshots/*.png"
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

recovery-zips:
	$(DOCKER_RUN) ./scripts/build-flashable-zip.sh

release-bundle:
	$(DOCKER_RUN) ./scripts/build-release-bundle.sh

all:
	$(DOCKER_RUN) ./scripts/build-all.sh

test:
	$(DOCKER_RUN) ./tests/run-tests.sh

audit:
	$(DOCKER_RUN) ./tests/test-rootfs-audit.sh

vm-smoke:
	./scripts/capture-vm-screenshots.sh --smoke-only

vm-screenshots:
	./scripts/capture-vm-screenshots.sh

clean:
	rm -rf build work out pkg-repo
