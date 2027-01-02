#!/usr/bin/env bash
set -euo pipefail

# check.sh: Unified check and verification runner for the mirror monorepo.
# Usage:
#   ./scripts/check.sh [all|macos|vendor|test|test-macos|syntax]

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

MODE="${1:-all}"
FAILED=0

log_ok() {
    printf "\033[0;32m[OK]\033[0m %s\n" "$1"
}

log_warn() {
    printf "\033[0;33m[WARN]\033[0m %s\n" "$1"
}

log_fail() {
    printf "\033[0;31m[FAIL]\033[0m %s\n" "$1"
}

log_info() {
    printf "\033[0;34m[INFO]\033[0m %s\n" "$1"
}

check_syntax() {
    log_info "Checking shell scripts syntax..."
    local script_fail=0
    for s in "$REPO_ROOT"/scripts/*.sh "$REPO_ROOT"/scripts/perf/*.sh; do
        if [[ -f "$s" ]]; then
            # package-macos.sh is a zsh script, and bash rejects its syntax.
            local shell=bash
            if head -1 "$s" | grep -q zsh; then shell=zsh; fi
            if "$shell" -n "$s"; then
                log_ok "Syntax valid: $(basename "$s")"
            else
                log_fail "Syntax error: $(basename "$s")"
                script_fail=1
            fi
        fi
    done
    return $script_fail
}

check_macos() {
    log_info "Checking macOS Swift package..."
    if [[ ! -f "$REPO_ROOT/macos/Package.swift" ]]; then
        log_warn "macos/Package.swift does not exist yet (skipping)"
        return 0
    fi

    if ! command -v swift >/dev/null 2>&1; then
        log_fail "swift is not installed or not in PATH"
        return 1
    fi

    if ! "$REPO_ROOT/scripts/build-tls.sh"; then
        log_fail "the link's TLS (macos/MirrorTLS) did not build"
        return 1
    fi

    mkdir -p /tmp/clang-module-cache /tmp/swiftpm-module-cache /tmp/swift-module-cache
    if CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache \
       SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swiftpm-module-cache \
       swift build \
         --disable-sandbox \
         --package-path "$REPO_ROOT/macos" \
         -Xswiftc -module-cache-path -Xswiftc /tmp/swift-module-cache \
         -Xcc -fmodules-cache-path=/tmp/clang-module-cache; then
        log_ok "swift build passed for macos/"
    else
        log_fail "swift build failed for macos/"
        return 1
    fi
}

test_macos() {
    log_info "Testing macOS Swift package..."
    if [[ ! -f "$REPO_ROOT/macos/Package.swift" ]]; then
        log_warn "macos/Package.swift does not exist yet (skipping)"
        return 0
    fi

    if ! command -v swift >/dev/null 2>&1; then
        log_fail "swift is not installed or not in PATH"
        return 1
    fi

    if ! "$REPO_ROOT/scripts/build-tls.sh"; then
        log_fail "the link's TLS (macos/MirrorTLS) did not build"
        return 1
    fi

    if ! "$REPO_ROOT/scripts/build-tls.sh" test; then
        log_fail "the tests of macos/MirrorTLS failed"
        return 1
    fi

    # GitHub's Mac has three cores. All tests at once keep each other waiting there until some give up.
    local pace=--parallel
    if [[ -n "${CI:-}" ]]; then pace=--no-parallel; fi

    mkdir -p /tmp/clang-module-cache /tmp/swiftpm-module-cache /tmp/swift-module-cache
    if CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache \
       SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swiftpm-module-cache \
       swift test $pace \
         --disable-sandbox \
         --package-path "$REPO_ROOT/macos" \
         -Xswiftc -module-cache-path -Xswiftc /tmp/swift-module-cache \
         -Xcc -fmodules-cache-path=/tmp/clang-module-cache; then
        log_ok "swift test passed for macos/"
    else
        log_fail "swift test failed for macos/"
        return 1
    fi
}

vendor_status() {
    log_info "Checking third_party vendor status..."
    local expected=("NearDrop" "adb_client" "mtp-rs" "scrcpy" "cameraextension" "libASPL" "protocol")
    local found=0
    local missing=0

    if [[ -f "$REPO_ROOT/third_party/MANIFEST.md" ]]; then
        log_ok "third_party/MANIFEST.md is present"
    else
        log_warn "third_party/MANIFEST.md is not present"
    fi

    for v in "${expected[@]}"; do
        if [[ -d "$REPO_ROOT/third_party/$v" ]]; then
            log_ok "Vendored repository found: third_party/$v"
            found=$((found + 1))
        else
            log_warn "Vendored repository pending: third_party/$v"
            missing=$((missing + 1))
        fi
    done

    echo "Vendor Summary: $found found, $missing pending"
}

case "$MODE" in
    syntax)
        check_syntax || FAILED=1
        ;;
    macos)
        check_macos || FAILED=1
        ;;
    test-macos)
        test_macos || FAILED=1
        ;;
    vendor)
        vendor_status
        ;;
    test)
        if [[ -f "$REPO_ROOT/macos/Package.swift" ]]; then
            test_macos || FAILED=1
        fi
        ;;
    all)
        check_syntax || FAILED=1
        if [[ -f "$REPO_ROOT/macos/Package.swift" ]]; then
            check_macos || FAILED=1
        fi
        vendor_status
        ;;
    *)
        echo "Usage: $0 [all|macos|vendor|test|test-macos|syntax]"
        exit 1
        ;;
esac

exit $FAILED
