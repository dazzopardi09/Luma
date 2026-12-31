#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
exec /usr/bin/python3 -IB Scripts/link_plan.py "$@"
