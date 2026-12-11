export CC_x86_64_unknown_linux_musl ?= musl-gcc
export CARGO_TARGET_DIR ?= target

.PHONY: build-HealthFunction
build-HealthFunction:
	cargo build --locked --release --target x86_64-unknown-linux-musl
	install -m 755 "$(CARGO_TARGET_DIR)/x86_64-unknown-linux-musl/release/agentbaby-health" "$(ARTIFACTS_DIR)/bootstrap"
