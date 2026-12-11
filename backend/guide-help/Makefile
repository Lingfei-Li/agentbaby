export CC_x86_64_unknown_linux_musl ?= musl-gcc

.PHONY: build-GuideHelpFunction
build-GuideHelpFunction:
	cargo build --locked --release --target x86_64-unknown-linux-musl
	install -m 755 target/x86_64-unknown-linux-musl/release/agentbaby-guide-help "$(ARTIFACTS_DIR)/bootstrap"
