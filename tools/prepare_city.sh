#!/usr/bin/env bash
# 国土数値情報「行政区域」の岡山県 GeoJSON から市町村界を作る（講師用）
# 使い方：bash tools/prepare_city.sh data/raw/N03-20240101_33.geojson data/raw/okayama_city.fgb
set -euo pipefail

SRC="$1"
OUT="$2"
LAYER="$(basename "${SRC%.*}")"
TMP_DIR="$(mktemp -d "$(dirname "$OUT")/.prepare_city.XXXXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

# 岡山市の区を結合し、QJRB と同じ市町村コード 33100 にする
ogr2ogr -f FlatGeobuf -nln city \
  -dialect SQLite -sql "
    SELECT CASE WHEN N03_007 LIKE '331%' THEN '33100' ELSE N03_007 END AS city_code,
           N03_004 AS city_name,
           ST_Union(GEOMETRY) AS geometry
    FROM \"${LAYER//\"/\"\"}\"
    WHERE N03_007 LIKE '33%'
    GROUP BY 1, 2" \
  -nlt MULTIPOLYGON -t_srs EPSG:6668 -makevalid "$TMP_DIR/city.fgb" "$SRC"
mv -f "$TMP_DIR/city.fgb" "$OUT"
