#!/bin/zsh
# Downloads what the library needs and the repository does not ship: card pictures (TCGdex)
# and today's prices for your cards (Cardmarket). Only fetches what is missing.
set -euo pipefail
cd "${0:A:h}/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p Resources/cards

python3 -I - <<'PY' > "$tmp/images"
import json, os
lib = json.load(open("Resources/library.json"))
urls = {c["id"]: c.get("image") for s in lib["sets"] for c in s["cards"]}
for path, card in sorted({c["image"]: c for c in lib["cards"]}.items()):
    if os.path.exists("Resources/" + path): continue
    url = urls.get(card.get("cardId"))
    print(path, url + "/high.webp" if url else "-")
PY
while read -r file url; do
  if [[ $url == - ]]; then echo "No picture known for $file: add it to Resources/$file yourself." >&2; continue; fi
  echo "Downloading $file"
  curl -sfL --max-time 60 -o "$tmp/image" "$url"
  mv "$tmp/image" "Resources/$file"
done < "$tmp/images"

if ! python3 -I - <<'PY'
import json, sys
try:
    have = {e["idProduct"] for e in json.load(open("Resources/seed-prices.json"))["priceGuides"]}
except (OSError, ValueError):
    sys.exit(1)
need = {c["productId"] for c in json.load(open("Resources/library.json"))["cards"] if c.get("productId")}
sys.exit(0 if need <= have else 1)
PY
then
  echo "Downloading prices"
  curl -sfL --max-time 120 -o "$tmp/guide.json" https://downloads.s3.cardmarket.com/productCatalog/priceGuide/price_guide_6.json
  python3 -I - "$tmp/guide.json" <<'PY'
import json, sys
guide = json.load(open(sys.argv[1]))
need = {c["productId"] for c in json.load(open("Resources/library.json"))["cards"] if c.get("productId")}
guide["priceGuides"] = [e for e in guide["priceGuides"] if e["idProduct"] in need]
json.dump(guide, open("Resources/seed-prices.json", "w"))
PY
fi
