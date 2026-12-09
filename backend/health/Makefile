.PHONY: build-HealthFunction
build-HealthFunction:
	cargo build --locked --release --target x86_64-unknown-linux-musl
	install -m 755 target/x86_64-unknown-linux-musl/release/agentbaby-health "$(ARTIFACTS_DIR)/bootstrap"
