#!/bin/bash
# Хаанаас ч ажиллуулж болно: ~/BMTT/finereport-agent/scripts/run.sh <script.sql>
# DB хаяг: TVET_DB орчны хувьсагч эсвэл repo-ийн .env (git-д орохгүй), жишээ нь .env.example
cd "$(dirname "$0")/.." || exit 1
[ -f .env ] && . ./.env
: "${TVET_DB:?TVET_DB тохируулаагүй — .env.example-ийг .env болгож хуулаад бөглө}"
sqlcl "$TVET_DB" "@scripts/$1"
