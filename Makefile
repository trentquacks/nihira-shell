SHELL := /usr/bin/env bash
BIN_DIR := bin
BINARY := $(BIN_DIR)/nihira-shell
QMLLINT := $(shell command -v /usr/lib/qt6/bin/qmllint || command -v qmllint || true)

.PHONY: all build test lint check install-local uninstall dev aur-srcinfo clean

all: build

build:
	@mkdir -p $(BIN_DIR)
	cd tui && go build -o ../$(BINARY) ./cmd/nihira-shell

test:
	cd tui && go test -race -count=1 ./...

lint:
	cd tui && go vet ./...
	@if [ -n "$(QMLLINT)" ]; then \
		out=$$($(QMLLINT) -I shell $$(find shell -name '*.qml' | sort) 2>&1 | grep -E "Error:|syntax error|Invalid" || true); \
		if [ -n "$$out" ]; then echo "$$out"; exit 1; fi; \
		echo "qmllint: 0 errors"; \
	else \
		echo "qmllint not found (skipping QML syntax lint)"; \
	fi

check: lint test

install-local: build
	@./install.sh --dev

uninstall:
	@./install.sh --uninstall

dev: build
	./$(BINARY) run

aur-srcinfo:
	cd packaging/aur && makepkg --printsrcinfo > .SRCINFO

clean:
	rm -rf $(BIN_DIR)
