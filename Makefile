BINARY  := btrepl
VERSION := $(shell git describe --tags --always --dirty 2>/dev/null | sed -e 's/^v//' -e 's/^[^0-9]/0.0.0+&/' || echo "0.0.1")
ARCHS   := amd64 arm64

GO_ROOT  := src/btrepl
BUILD_DIR := build
DEB_MAINTAINER := Oleksandr Liakhov <eleutherius69@gmail.com>
DEB_DESCRIPTION := btrfs snapshot replication tool
DEB_DEPENDS := btrfs-progs, openssh-client
HOMEPAGE := https://eleutherius.github.io/btrepl/
# rpm forbids '-' in Version, so git-describe suffixes become dot-separated.
RPM_VERSION := $(subst -,.,$(VERSION))
NFPM := go run github.com/goreleaser/nfpm/v2/cmd/nfpm@v2.47.0

GO_SOURCES := $(shell find $(GO_ROOT) -name '*.go' -not -path './.git/*')
PROTO_SRC   := $(GO_ROOT)/api/btrepl.proto
PROTO_GO    := $(GO_ROOT)/api/btrepl.pb.go $(GO_ROOT)/api/btrepl_grpc.pb.go
PROTO_PY    := src/pybtrepl/btrepl/_pb/btrepl_pb2.py src/pybtrepl/btrepl/_pb/btrepl_pb2_grpc.py

.PHONY: all proto proto-go proto-py build deb rpm archives packages clean \
        test-integration test-integration-clean test-distros test-channels \
        cluster-up cluster-down

all: deb

proto: proto-go proto-py

proto-go: $(PROTO_GO)

$(PROTO_GO): $(PROTO_SRC)
	protoc --go_out=$(GO_ROOT) --go_opt=paths=source_relative \
	       --go-grpc_out=$(GO_ROOT) --go-grpc_opt=paths=source_relative \
	       --proto_path=$(GO_ROOT) $(PROTO_SRC)

proto-py: $(PROTO_PY)

$(PROTO_PY): $(PROTO_SRC)
	python3 -m grpc_tools.protoc \
	    --proto_path=$(GO_ROOT)/api \
	    --python_out=src/pybtrepl/btrepl/_pb \
	    --grpc_python_out=src/pybtrepl/btrepl/_pb \
	    --pyi_out=src/pybtrepl/btrepl/_pb \
	    $(PROTO_SRC)
	@sed -i '' 's/^import btrepl_pb2/from btrepl._pb import btrepl_pb2/' \
	    src/pybtrepl/btrepl/_pb/btrepl_pb2_grpc.py

build: $(foreach arch,$(ARCHS),$(BUILD_DIR)/bin/$(BINARY)_linux_$(arch))

$(BUILD_DIR)/bin/$(BINARY)_linux_%: $(GO_SOURCES)
	GOOS=linux GOARCH=$* go build -C $(GO_ROOT) \
		-ldflags="-s -w -X main.version=$(VERSION)" \
		-o ../../$@ ./cmd/$(BINARY)

deb: build $(foreach arch,$(ARCHS),$(BUILD_DIR)/$(BINARY)_$(VERSION)_$(arch).deb)

$(BUILD_DIR)/$(BINARY)_$(VERSION)_%.deb: $(BUILD_DIR)/bin/$(BINARY)_linux_%
	$(eval PKG := $(BUILD_DIR)/pkg/$(BINARY)_$(VERSION)_$*)
	$(eval GOARCH := $*)
	@rm -rf $(PKG)

	@mkdir -p $(PKG)/usr/local/bin $(PKG)/lib/systemd/system $(PKG)/DEBIAN
	@install -m755 $< $(PKG)/usr/local/bin/$(BINARY)
	@install -m644 $(GO_ROOT)/deploy/$(BINARY).service $(PKG)/lib/systemd/system/$(BINARY).service

	@printf 'Package: %s\nVersion: %s\nArchitecture: %s\nMaintainer: %s\nDepends: %s\nHomepage: %s\nDescription: %s\n' \
		"$(BINARY)" "$(VERSION)" "$(GOARCH)" "$(DEB_MAINTAINER)" "$(DEB_DEPENDS)" "$(HOMEPAGE)" "$(DEB_DESCRIPTION)" \
		> $(PKG)/DEBIAN/control

	@printf '#!/bin/sh\nset -e\nsystemctl daemon-reload\nsystemctl enable $(BINARY).service\nsystemctl start $(BINARY).service\n' \
		> $(PKG)/DEBIAN/postinst
	@chmod 755 $(PKG)/DEBIAN/postinst

	@printf '#!/bin/sh\nset -e\nsystemctl stop $(BINARY).service || true\nsystemctl disable $(BINARY).service || true\n' \
		> $(PKG)/DEBIAN/prerm
	@chmod 755 $(PKG)/DEBIAN/prerm

	dpkg-deb --build --root-owner-group $(PKG) $@
	@echo "built: $@"

rpm: build $(foreach arch,$(ARCHS),$(BUILD_DIR)/$(BINARY)_$(VERSION)_$(arch).rpm)

$(BUILD_DIR)/$(BINARY)_$(VERSION)_%.rpm: $(BUILD_DIR)/bin/$(BINARY)_linux_% $(GO_ROOT)/deploy/rpm/nfpm.yaml
	@mkdir -p $(BUILD_DIR)/pkg
	@sed -e 's/@VERSION@/$(RPM_VERSION)/' -e 's/@ARCH@/$*/g' \
		$(GO_ROOT)/deploy/rpm/nfpm.yaml > $(BUILD_DIR)/pkg/nfpm_$*.yaml
	$(NFPM) package --config $(BUILD_DIR)/pkg/nfpm_$*.yaml --packager rpm --target $@
	@echo "built: $@"

# btrepl_linux_<arch>.tar.gz: the binary, the systemd unit, LICENSE and README,
# for install.sh on distros without our APT/RPM repositories and for manual
# installs. The name has no version so that releases/latest/download finds it.
archives: build $(foreach arch,$(ARCHS),$(BUILD_DIR)/$(BINARY)_linux_$(arch).tar.gz)

$(BUILD_DIR)/$(BINARY)_linux_%.tar.gz: $(BUILD_DIR)/bin/$(BINARY)_linux_% $(GO_ROOT)/deploy/$(BINARY).service LICENSE README.md
	$(eval STAGE := $(BUILD_DIR)/archive/$*)
	@rm -rf $(STAGE) && mkdir -p $(STAGE)
	@install -m755 $< $(STAGE)/$(BINARY)
	@install -m644 $(GO_ROOT)/deploy/$(BINARY).service LICENSE README.md $(STAGE)/
	tar -C $(STAGE) --owner=0 --group=0 --numeric-owner -czf $@ $(BINARY) $(BINARY).service LICENSE README.md
	@echo "built: $@"

packages: deb rpm archives

clean:
	rm -rf $(BUILD_DIR)

# ── Cluster lifecycle ──────────────────────────────────────────────────────────

# Create/start the 4-node Incus cluster (1 master + 3 slaves).
# BTREPL_INCUS_TYPE=container for hosts without KVM; see tests/integration/conftest.py.
cluster-up: deb
	uv run python -c \
	    "import sys; sys.path.insert(0,'tests/integration'); \
	     from conftest import _setup_cluster; _setup_cluster()"

# Destroy all cluster VMs.
cluster-down:
	uv run python -c \
	    "import sys; sys.path.insert(0,'tests/integration'); \
	     from conftest import _teardown_cluster; _teardown_cluster()"

# ── Integration tests ──────────────────────────────────────────────────────────

# Run tests against an already-running cluster.
test-integration:
	uv run pytest tests/integration/ -v

# Spin up, test, leave running.
test-integration-up: deb
	uv pip install -q -e .
	uv run pytest tests/integration/ -v --spin-up

# Spin up, test, destroy.
test-integration-clean: deb
	uv pip install -q -e .
	uv run pytest tests/integration/ -v --spin-up --teardown

# Install the packages from build/ on fresh instances of several distros.
test-distros: packages
	uv run pytest tests/integration/test_install.py -v --distros

# Install from the site: install.sh, the APT and RPM repositories.
test-channels:
	uv run pytest tests/integration/test_install.py -v --channels
