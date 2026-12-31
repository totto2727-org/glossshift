set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list

# Portable CI gate run on both Linux and macOS shells.
ci:
    tky check .
    tky test --no-sync .

check:
    tky check .

test:
    tky test --no-sync .

test-e2e:
    tky test --e2e --no-sync .

build-cli:
    tky build --release cmd/gshift

package-app:
    if [ "$(uname -s)" != "Darwin" ]; then echo "package-app requires macOS" >&2; exit 1; fi
    tky app build --target macos --release cmd/glossshift

cli *args:
    tky run cmd/gshift -- {{args}}

# Asset generation remains a macOS development operation.
generate-icons:
    if [ "$(uname -s)" != "Darwin" ]; then echo "generate-icons requires macOS" >&2; exit 1; fi
    mkdir -p tmp/icons
    swiftc -module-cache-path "$PWD/tmp/icons/module-cache" scripts/generateIcons.swift -o tmp/icons/generate-icons
    tmp/icons/generate-icons
