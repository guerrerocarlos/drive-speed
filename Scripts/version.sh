#!/bin/bash
# Run from the repository root. Keep release tags and the bundle in sync.
version="$(cat VERSION)"
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "Expected a major.minor.patch version in VERSION" >&2
  exit 1
fi
