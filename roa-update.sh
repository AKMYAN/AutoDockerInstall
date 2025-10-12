#!/bin/bash
set -e

TMPDIR=$(mktemp -d)

# 下载最新的 ROA 配置
wget -q -4 -O "$TMPDIR/roa_dn42.conf" https://dn42.burble.com/roa/dn42_roa_bird2_4.conf
wget -q -4 -O "$TMPDIR/roa_dn42_v6.conf" https://dn42.burble.com/roa/dn42_roa_bird2_6.conf

# 覆盖到 BIRD 配置目录
mv -f "$TMPDIR/roa_dn42.conf" /etc/bird/roa_dn42.conf
mv -f "$TMPDIR/roa_dn42_v6.conf" /etc/bird/roa_dn42_v6.conf

# 清理临时目录
rm -rf "$TMPDIR"

