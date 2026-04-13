DOCKER := $(shell { command -v podman || command -v docker; })
TIMESTAMP := $(shell date -u +"%Y%m%d%H%M")
COMMIT := $(shell git rev-parse --short HEAD 2>/dev/null)
ifeq ($(shell uname),Darwin)
SELINUX1 :=
SELINUX2 :=
else
SELINUX1 := :z
SELINUX2 := ,z
endif

.PHONY: all left clean_firmware clean_image clean

# Default goal when running `make` with no args — keeps `all` as the primary
# target even though the new dtsi rules are physically listed before it.
.DEFAULT_GOAL := all

DOCKER_RAKE_IMG := adv360-rake
GENERATED_DTSI  := config/hrm/hrm_settings.dtsi config/hrm/hrm.dtsi config/hrm/bilateral_layers.dtsi
RAKE_TEMPLATES  := $(wildcard config/hrm/*.dtsi.erb) Rakefile

.PHONY: dtsi dtsi-image clean_dtsi

dtsi: dtsi-image $(GENERATED_DTSI)

$(GENERATED_DTSI): $(RAKE_TEMPLATES)
	$(DOCKER) run --rm -v $(PWD):/app $(DOCKER_RAKE_IMG) rake dtsi

dtsi-image:
	$(DOCKER) build -t $(DOCKER_RAKE_IMG) -f Dockerfile.rake . >/dev/null

clean_dtsi:
	rm -f $(GENERATED_DTSI)

all: dtsi
	$(shell bin/get_version_local.sh clique >> /dev/null)
	$(DOCKER) build --tag zmk --file Dockerfile .
	$(DOCKER) run --rm -it --name zmk \
		-v $(PWD)/firmware:/app/firmware$(SELINUX1) \
		-v $(PWD)/config:/app/config:ro$(SELINUX2) \
		-e TIMESTAMP=$(TIMESTAMP) \
		-e COMMIT=$(COMMIT) \
		-e BUILD_RIGHT=true \
		zmk
	git checkout config/version.dtsi

left: dtsi
	$(shell bin/get_version_local.sh clique >> /dev/null)
	$(DOCKER) build --tag zmk --file Dockerfile .
	$(DOCKER) run --rm -it --name zmk \
		-v $(PWD)/firmware:/app/firmware$(SELINUX1) \
		-v $(PWD)/config:/app/config:ro$(SELINUX2) \
		-e TIMESTAMP=$(TIMESTAMP) \
		-e COMMIT=$(COMMIT) \
		-e BUILD_RIGHT=false \
		zmk
	git checkout config/version.dtsi

clean_firmware:
	rm -f firmware/*.uf2

clean_image:
	$(DOCKER) image rm zmk docker.io/zmkfirmware/zmk-build-arm:stable

clean: clean_firmware clean_image clean_dtsi
