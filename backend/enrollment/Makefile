export CC_x86_64_unknown_linux_musl ?= musl-gcc

.PHONY: build-EnrollmentFunction
build-EnrollmentFunction:
	cargo build --locked --release --target x86_64-unknown-linux-musl
	install -m 755 target/x86_64-unknown-linux-musl/release/agentbaby-enrollment "$(ARTIFACTS_DIR)/bootstrap"
