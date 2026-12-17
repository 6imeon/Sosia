#!/bin/sh
# Checks formatting of all Swift sources. Use `swift format -i -r Sources Tests` to fix.
set -eu
cd "$(git rev-parse --show-toplevel)"
swift format lint --strict -r Sources Tests Package.swift
