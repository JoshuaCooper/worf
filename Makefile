OVERLAY ?= homelab
KUBECTL ?= kubectl
WAIT    ?= 300s
VERSION ?= v0.1.0

.PHONY: help install uninstall uninstall-all keys demo demo-patch test lint bundle status

help: ## List targets
	@awk -F':.*## ' '/^[a-z-]+:.*## / {printf "  %-14s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

install: ## Install WORF (cert-manager, trust-manager, PKI, overlay, keys)
	@echo "==> cert-manager"
	$(KUBECTL) apply -k deploy/base/cert-manager
	$(KUBECTL) -n cert-manager wait deploy --all --for=condition=Available --timeout=$(WAIT)
	@echo "==> trust-manager"
	$(KUBECTL) apply --server-side -k deploy/base/trust-manager
	$(KUBECTL) -n cert-manager wait deploy/trust-manager --for=condition=Available --timeout=$(WAIT)
	@echo "==> PKI"
	$(KUBECTL) apply -k deploy/base/pki
	$(KUBECTL) -n cert-manager wait certificate/worf-root-ca --for=condition=Ready --timeout=$(WAIT)
	$(KUBECTL) wait clusterissuer/worf-ca --for=condition=Ready --timeout=$(WAIT)
	@echo "==> WORF ($(OVERLAY))"
	$(KUBECTL) apply -k deploy/overlays/$(OVERLAY)
	hack/apk-keys.sh
	$(KUBECTL) -n worf-system wait deploy --all --for=condition=Available --timeout=$(WAIT)
	$(KUBECTL) -n worf-packages wait deploy --all --for=condition=Available --timeout=$(WAIT)
	@echo "==> WORF installed"

keys: ## Regenerate worf-apk-keys from this cluster's signing key
	hack/apk-keys.sh

demo: ## Publish hello-worf 0.1.0 and build an image that pins it
	@hack/demo.sh

demo-patch: ## Publish hello-worf 0.1.1 and rebuild: new digest, patched package
	@hack/demo-patch.sh

test: ## Phase 2 exit test: packages only via the in-cluster frontend
	@hack/exit-test.sh

status: ## Show WORF pods and certificates
	@$(KUBECTL) get pods -n worf-system
	@$(KUBECTL) get pods -n worf-packages
	@$(KUBECTL) get certificates -A | grep -E 'NAME|worf|registry|apk'

uninstall: ## Remove WORF (namespaces, data, PKI); keeps cert-manager and trust-manager
	-$(KUBECTL) delete -k deploy/overlays/$(OVERLAY) --ignore-not-found --wait
	-$(KUBECTL) delete -k deploy/base/pki --ignore-not-found
	-$(KUBECTL) -n cert-manager delete secret worf-root-ca --ignore-not-found
	@rm -f .demo-digest

uninstall-all: uninstall ## Also remove trust-manager and cert-manager
	-$(KUBECTL) delete -k deploy/base/trust-manager --ignore-not-found
	-$(KUBECTL) delete -k deploy/base/cert-manager --ignore-not-found

lint: ## Render every overlay and validate with kubeconform
	@for o in deploy/overlays/*/; do \
	  echo "==> $$o"; \
	  $(KUBECTL) kustomize $$o | kubeconform -strict -summary -ignore-missing-schemas -kubernetes-version 1.35.0 - || exit 1; \
	done
	@bash -n hack/*.sh && echo "hack/*.sh syntax ok"

bundle: ## Render dist/worf-install-$(VERSION).yaml (PKI + overlay)
	@mkdir -p dist
	@{ $(KUBECTL) kustomize deploy/base/pki; echo "---"; $(KUBECTL) kustomize deploy/overlays/$(OVERLAY); } > dist/worf-install-$(VERSION).yaml
	@echo "dist/worf-install-$(VERSION).yaml"
