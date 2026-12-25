# files.sh <simulator> <file>: puts a file under Files > On My iPhone, where iOS's file picker finds it.
G="$HOME/Library/Developer/CoreSimulator/Devices/$1/data/Containers/Shared/AppGroup"
for D in "$G"/*/; do
  N=$(plutil -extract MCMMetadataIdentifier raw "$D/.com.apple.mobile_container_manager.metadata.plist" 2>/dev/null)
  [ "$N" = group.com.apple.FileProvider.LocalStorage ] || continue
  mkdir -p "$D/File Provider Storage" && cp "$2" "$D/File Provider Storage/" && ls -l "$D/File Provider Storage"
  exit 0
done
echo "no place for files"
