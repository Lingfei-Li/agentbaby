.PHONY: build-HealthFunction build-ContentManifestFunction build-EnrollmentFunction build-GuideHelpFunction build-PipAgentFunction
build-HealthFunction:
	$(MAKE) -C health $@

build-ContentManifestFunction:
	$(MAKE) -C content-manifest $@

build-EnrollmentFunction:
	$(MAKE) -C enrollment $@

build-GuideHelpFunction:
	$(MAKE) -C guide-help $@

build-PipAgentFunction:
	$(MAKE) -C pip-agent $@

.PHONY: build-LifecycleFunction build-LifecycleEraseFunction build-LifecycleErasureWorker build-ChangeDeliveryWorker
build-LifecycleFunction build-LifecycleEraseFunction build-LifecycleErasureWorker build-ChangeDeliveryWorker:
	$(MAKE) -C enrollment $@
