export CC_x86_64_unknown_linux_musl ?= musl-gcc
export CARGO_TARGET_DIR ?= target

.PHONY: build-EnrollmentFunction build-LifecycleFunction build-LifecycleEraseFunction build-LifecycleErasureWorker build-ChangeDeliveryWorker
build-EnrollmentFunction build-LifecycleFunction build-LifecycleEraseFunction build-LifecycleErasureWorker build-ChangeDeliveryWorker:
	cargo build --locked --release --target x86_64-unknown-linux-musl
	install -m 755 "$(CARGO_TARGET_DIR)/x86_64-unknown-linux-musl/release/agentbaby-enrollment" "$(ARTIFACTS_DIR)/bootstrap"
