#!/bin/bash
set -eu
umask 077
cd "$(dirname "$0")"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
exec /usr/bin/python3 -IB Scripts/renew_luma.py
