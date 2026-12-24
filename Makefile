SHELL := /usr/bin/env bash
BIN_DIR := bin
BINARY := $(BIN_DIR)/nihira-shell
PREFIX_BIN := $(HOME)/.local/bin
QS_CONFIG := $(HOME)/.config/quickshell/nihira-shell
NIHIRA_CONFIG := $(HOME)/.config/nihira-shell

.PHONY: all build test install-local dev clean

all: build

build:
	@mkdir -p $(BIN_DIR)
	cd tui && go build -o ../$(BINARY) ./cmd/nihira-shell

test:
	cd tui && go test -v ./...

install-local: build
	@./install.sh --dev

dev: build
	./$(BINARY) run

clean:
	rm -rf $(BIN_DIR)
