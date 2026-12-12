OUT=ogsun-kod.txt
{
  find . -type f \( -name '*.js' -o -name '*.html' -o -name '*.sql' -o -name package.json \) \
    -not -path '*/node_modules/*' -not -path '*/.git/*' -not -name package-lock.json | sort |
  while read -r f; do
    echo "===== $f ====="
    sed -E "s/eyJ[A-Za-z0-9._-]{20,}/XXXX/g; s/sb_(secret|publishable)_[A-Za-z0-9_-]+/XXXX/g; s/((password|secret|api_?key|token|modpas)[A-Za-z_]*[[:space:]]*(={1,3}|:|\|\|)[[:space:]]*[\"'])[^\"']+/\1XXXX/Ig" "$f"
  done
  echo "===== .env (non varyab yo sèlman) ====="
  grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' .env
} > "$OUT"
cp "$OUT" ~/storage/downloads/ 2>/dev/null && echo "Fichye a nan Download: $OUT" || echo "Fichye a la: $PWD/$OUT"
