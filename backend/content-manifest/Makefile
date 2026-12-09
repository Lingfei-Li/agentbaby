.PHONY: build-ContentManifestFunction
build-ContentManifestFunction:
	cargo build --locked --release --target x86_64-unknown-linux-musl
	install -m 755 target/x86_64-unknown-linux-musl/release/agentbaby-content-manifest "$(ARTIFACTS_DIR)/bootstrap"
