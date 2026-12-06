if [ $# -ne 1 ]; then
  echo "usage: nixpkgs-index <file>" >&2
  exit 2
fi
list=$1

if [ "$(readlink "$list" || true)" = "$packages" ]; then
  exit 0
fi
mkdir -p "$(dirname "$list")"
ln -sfT "$packages" "$list.new"
mv -fT "$list.new" "$list"
echo updated
