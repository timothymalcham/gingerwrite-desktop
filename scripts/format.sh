#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

case "${1:-}" in
  "")
    exec xcrun swift-format format --in-place --recursive Sources Tests Package.swift
    ;;
  --check)
    exec xcrun swift-format lint --strict --recursive Sources Tests Package.swift
    ;;
  *)
    echo "Usage: $0 [--check]" >&2
    exit 2
    ;;
esac
