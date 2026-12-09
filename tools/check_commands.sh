#!/usr/bin/env bash
# 講義資料のコマンドが、今の環境で動くかをまとめて確認する（講師用）
#   使い方：bash tools/check_commands.sh
#   標高データ（data/raw/dem）を取得済みであること
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf data/work data/output
mkdir -p data/work data/output
q() { "$@" >/dev/null 2>&1 || { echo "NG: $*"; exit 1; }; echo "OK: $(echo "$*" | cut -c1-80)"; }

# 2-2
q gdal vector info --summary data/raw/okayama_city.fgb
q gdal raster info --stats data/raw/dem/dem_N34E133.tif
# 3.1
q gdal vector convert data/raw/okayama_city.fgb data/work/okayama_city.geojson
q gdal vector make-point --x lon --y lat --output-crs EPSG:4326 practice/stations.csv data/work/stations.fgb
q gdal raster convert --of COG data/raw/dem/dem_N34E133.tif data/work/dem_N34E133_cog.tif
# 3.2
q gdal vector reproject -d EPSG:6673 data/raw/okayama_city.fgb data/work/city_6673.fgb
q gdal vector reproject -d EPSG:6673 data/raw/okayama_landuse.fgb data/work/landuse_6673.fgb
q gdal raster reproject -d EPSG:6673 -r bilinear --resolution 30,30 data/raw/dem/dem_N34E133.tif data/work/dem_N34E133_6673.tif
# 3.3
q gdal vector filter --where "city_name = '総社市'" data/work/city_6673.fgb data/work/soja.fgb
q gdal vector clip --like data/work/soja.fgb data/work/landuse_6673.fgb data/work/landuse_soja.fgb
q gdal raster clip --like data/work/soja.fgb data/work/dem_N34E133_6673.tif data/work/dem_soja.tif
q gdal raster clip --overwrite --like data/work/city_6673.fgb --like-where "city_name = '倉敷市'" data/work/dem_N34E133_6673.tif data/work/dem_kurashiki.tif
q gdal vector clip --like data/work/city_6673.fgb --like-where "city_name = '倉敷市'" data/work/landuse_6673.fgb data/work/landuse_kurashiki_clip.fgb
# 3.4
q gdal raster mosaic data/raw/dem/*.tif data/work/dem_mosaic.vrt
q gdal raster mosaic --of COG data/raw/dem/*.tif data/work/dem_mosaic.tif
q gdal vector filter --where "city_name = '倉敷市'" data/raw/okayama_landuse.fgb data/work/lu_kurashiki.fgb
q gdal vector filter --where "city_name = '総社市'" data/raw/okayama_landuse.fgb data/work/lu_soja.fgb
q gdal vector concat --mode=single --output-layer landuse data/work/lu_kurashiki.fgb data/work/lu_soja.fgb data/work/lu_2cities.fgb
# Shapefile コラム
mkdir -p data/work/shp
q gdal vector convert --lco ENCODING=UTF-8 data/raw/okayama_city.fgb data/work/shp/okayama_city.shp
q gdal vector pipeline read data/work/shp/okayama_city.shp ! set-geom-type --geometry-type MULTIPOLYGON ! write data/work/city_from_shp.fgb
# 5
q bash scripts/01_prepare.sh
q gdal raster pipeline read data/work/dem_mosaic.vrt ! reproject -d EPSG:6673 -r bilinear --resolution 30,30 ! clip --like data/work/city_6673.fgb --like-where "city_name = '総社市'" ! write --overwrite --of COG data/output/dem_soja.tif
q gdal vector pipeline read data/raw/okayama_landuse.fgb ! filter --where "city_name = '倉敷市'" ! reproject -d EPSG:6673 ! write --overwrite data/work/landuse_kurashiki.fgb
q gdal vector sql --dialect SQLite --sql "SELECT lu_name, SUM(ST_Area(geometry))/10000 AS area_ha FROM landuse WHERE city_name = '総社市' GROUP BY lu_name ORDER BY area_ha DESC" data/work/landuse_6673.fgb data/output/landuse_soja.csv
q bash scripts/02_stats.sh
# 7（テーマのヒント）
q gdal raster slope data/work/dem_6673.tif data/work/slope.tif
q gdal raster reclassify -m "[0,15)=0; [15,90]=1; NO_DATA=NO_DATA" data/work/slope.tif data/work/steep.tif
q gdal raster zonal-stats --zones data/work/city_6673.fgb --include-field city_name --stat mean data/work/steep.tif data/output/steep_ratio.csv
q gdal vector pipeline read data/raw/okayama_river.fgb ! reproject -d EPSG:6673 ! buffer --distance 200 ! write data/work/river_buf200.fgb
q gdal vector clip --like data/work/river_buf200.fgb data/work/landuse_6673.fgb data/work/landuse_riverside.fgb
# 8
q python3 -c "from osgeo import gdal; gdal.UseExceptions(); gdal.Run('raster','reproject',input='data/raw/dem/dem_N34E133.tif',output='data/work/dem_py.tif',output_crs='EPSG:6673',resampling='bilinear',overwrite=True)"

echo "すべて OK"
echo "--- 資料に書いてある値との照合 ---"
echo "倉敷市の標高: $(gdal raster info data/work/dem_kurashiki.tif | grep 'Size is')"
echo "倉敷市の土地利用 clip: $(gdal vector info data/work/landuse_kurashiki_clip.fgb | grep 'Feature Count')"
echo "総社市の平均標高 zonal-stats: $(grep 総社市 data/output/elevation_by_city.csv)"
gdal raster clip --quiet --overwrite --like data/work/city_6673.fgb --like-where "city_name = '総社市'" data/work/dem_6673.tif data/work/soja_check.tif
echo "総社市の平均標高 clip+info: $(gdal raster info --stats --format json data/work/soja_check.tif | jq '.bands[0].mean')"
echo "流域数（資料：898）: $(($(wc -l < data/output/elevation_by_basin.csv) - 1))"
head -3 data/output/steep_ratio.csv
