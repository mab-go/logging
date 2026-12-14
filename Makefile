# logging — Run 'make' or 'make help' to see available commands

.DEFAULT_GOAL := help

BIN         := ./bin
GOLANGCI    := $(BIN)/golangci-lint
GOIMPORTS   := $(BIN)/goimports
# Pinned golangci-lint release for reproducible `make lint`; bump if unsupported on current Go (see go.mod).
# golangci-lint v2.14.0 and goimports v0.50.0 need Go >= 1.26 to build; go.mod's toolchain line provides it.
GOLANGCI_LINT_VERSION ?= v2.14.0
# Pinned goimports (golang.org/x/tools); bump if `make fmt` fails or is incompatible with go.mod Go version.
GOIMPORTS_VERSION ?= v0.50.0
# Pinned govulncheck (golang.org/x/vuln) for `make vuln`; it fetches the vulnerability database fresh on every run.
# It runs on go.mod's toolchain line, not the go 1.21 floor: the standard library it scans is the one logging builds with.
GOVULNCHECK_VERSION ?= v1.10.0

# golangci-lint must be built with Go >= go.mod; auto follows deps' older go version, so pin to module Go.
# Prefer explicit `toolchain` directive (e.g. go1.27.5); `go 1.26` alone is not a valid GOTOOLCHAIN value.
GO_MOD_VERSION := $(shell grep -E '^go ' go.mod | head -1 | awk '{print $$2}')
TOOLCHAIN_FROM_MOD := $(shell grep -E '^toolchain ' go.mod | head -1 | awk '{print $$2}')
TOOLCHAIN_FOR_TOOLS ?= $(if $(TOOLCHAIN_FROM_MOD),$(TOOLCHAIN_FROM_MOD),go$(GO_MOD_VERSION))

RACE ?= 1
OPEN ?= $(shell command -v xdg-open 2>/dev/null || echo "open")

.PHONY: help check \
        setup \
        test test\:cover \
        lint lint\:fix fmt vet vuln \
        mod\:tidy mod\:verify \
        clean clean\:cache clean\:all \
        versions

#------------------------------------------------------------------------------
# Help
#------------------------------------------------------------------------------

help: ## Show available commands
	@awk '\
		/^#-+$$/ { next } \
		/^# [A-Za-z]/ { section = substr($$0, 3); next } \
		/^[a-zA-Z_:\\-]+:.*## / { \
			match($$0, /## /); \
			desc = substr($$0, RSTART + 3); \
			prefix = substr($$0, 1, RSTART - 1); \
			gsub(/\\:/, "\x01", prefix); \
			sub(/: .*/, "", prefix); \
			gsub(/\x01/, ":", prefix); \
			target = prefix; \
			targets[section] = targets[section] sprintf("  \033[36m%-22s\033[0m %s\n", target, desc); \
			order[section] = order[section] ? order[section] : ++count; \
		} \
		END { \
			for (i = 1; i <= count; i++) { \
				for (s in order) { \
					if (order[s] == i) { \
						if (i > 1) printf "\n"; \
						printf "\033[1m%s\033[0m\n", s; \
						printf "%s", targets[s]; \
					} \
				} \
			} \
		}' $(MAKEFILE_LIST)

check: mod\:verify vet lint test ## Run every check CI runs: mod:verify, vet, lint, test

#------------------------------------------------------------------------------
# Setup
#------------------------------------------------------------------------------

setup: ## Install required Go tools into ./bin (project-local)
	@mkdir -p $(BIN)
	GOTOOLCHAIN=$(TOOLCHAIN_FOR_TOOLS) GOBIN=$(abspath $(BIN)) go install github.com/golangci/golangci-lint/v2/cmd/golangci-lint@$(GOLANGCI_LINT_VERSION)
	GOTOOLCHAIN=$(TOOLCHAIN_FOR_TOOLS) GOBIN=$(abspath $(BIN)) go install golang.org/x/tools/cmd/goimports@$(GOIMPORTS_VERSION)
	@echo ""
	@echo "Setup complete: $(GOLANGCI), $(GOIMPORTS)"
	@echo ""

#------------------------------------------------------------------------------
# Test
#------------------------------------------------------------------------------

test: ## Run all tests (RACE=1 default; RACE=0 to disable -race)
	go test $(if $(filter 1,$(RACE)),-race,) ./...

test\:cover: ## Coverage report; opens HTML unless CI is set (override OPEN=...)
	go test $(if $(filter 1,$(RACE)),-race,) -coverprofile=coverage.out -covermode=atomic ./...
	go tool cover -html=coverage.out -o coverage.html
	@if [ -z "$$CI" ]; then $(OPEN) coverage.html; else echo "Wrote coverage.html (CI set, skipping browser)"; fi

#------------------------------------------------------------------------------
# Lint and Format
#------------------------------------------------------------------------------

lint: ## Run golangci-lint
	@test -x $(GOLANGCI) || (echo "Run 'make setup' to install golangci-lint" && exit 1)
	$(GOLANGCI) run ./...

lint\:fix: ## Run golangci-lint with --fix
	@test -x $(GOLANGCI) || (echo "Run 'make setup' to install golangci-lint" && exit 1)
	$(GOLANGCI) run --fix ./...

fmt: ## Format with goimports (gofmt + import fixes; -l lists changed files, -w writes)
	@test -x $(GOIMPORTS) || (echo "Run 'make setup' to install goimports into ./bin" && exit 1)
	$(GOIMPORTS) -l -w .

vet: ## Run go vet
	go vet ./...

vuln: ## Scan the Go standard library for known vulnerabilities (govulncheck)
	GOTOOLCHAIN=$(TOOLCHAIN_FOR_TOOLS) go run golang.org/x/vuln/cmd/govulncheck@$(GOVULNCHECK_VERSION) ./...

#------------------------------------------------------------------------------
# Module
#------------------------------------------------------------------------------

mod\:tidy: ## Run go mod tidy
	go mod tidy

mod\:verify: ## Run go mod verify
	go mod verify

#------------------------------------------------------------------------------
# Clean
#------------------------------------------------------------------------------

clean: ## Remove coverage artifacts
	rm -f coverage.out coverage.html

clean\:cache: ## Clear Go test cache
	go clean -testcache

clean\:all: clean ## Run clean plus remove ./bin (Go tools)
	rm -rf $(BIN)

#------------------------------------------------------------------------------
# Utilities
#------------------------------------------------------------------------------

versions: ## Show Go and required tool versions
	@echo "Go: $$(go version)"
	@if test -x $(GOLANGCI); then $(GOLANGCI) version; else echo "golangci-lint: not installed (run make setup)"; fi
	@if test -x $(GOIMPORTS); then echo "goimports (module metadata):"; go version -m $(GOIMPORTS) 2>&1 | head -4; else echo "goimports: not installed (run make setup)"; fi
