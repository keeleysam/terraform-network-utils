BINARY     = terraform-provider-networkutils
HOSTNAME   = registry.terraform.io
NAMESPACE  = keeleysam
NAME       = networkutils
VERSION    = 0.1.0

OS_ARCH    = $(shell go env GOOS)_$(shell go env GOARCH)
INSTALL_DIR = ~/.terraform.d/plugins/$(HOSTNAME)/$(NAMESPACE)/$(NAME)/$(VERSION)/$(OS_ARCH)

.DEFAULT_GOAL := build

.PHONY: build install test testacc vet fmt clean

build:
	go build -o $(BINARY) .

install: build
	mkdir -p $(INSTALL_DIR)
	cp $(BINARY) $(INSTALL_DIR)/

test:
	go test ./... -count=1 -race

coverage:
	go test ./internal/iputil/ -coverprofile=coverage.out -count=1
	go tool cover -func=coverage.out | tail -5
	go tool cover -html=coverage.out -o coverage.html

vet:
	go vet ./...

fmt:
	gofmt -w .

clean:
	rm -f $(BINARY) coverage.out coverage.html
