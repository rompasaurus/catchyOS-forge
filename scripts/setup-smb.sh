#!/usr/bin/env bash
set -euo pipefail
server=${MEDIA_SERVER:-MEDIA-ROG}
preview=0; reset=0; legacy=0
while (($#)); do
 case "$1" in
  --server) server=$2; shift ;;
  --preview) preview=1 ;;
  --reconfigure) reset=1 ;;
  --include-legacy) legacy=1 ;;
  *) echo "Unknown option $1" >&2; exit 2 ;;
 esac
 shift
done
[[ "$server" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || exit 2
base=/mnt/dookintel
uid=$(id -u); gid=$(id -g)
shares=("Bertha" "Movies" "Movies 2" "Steam" "TV Shows" "TV Shows 2" "TV Shows 3" "roms")
if ((legacy)); then shares+=("Steam Library" "TV Shows 4"); fi
render(){
 for share in "${shares[@]}"; do
  host=$server
  if [[ $share == "Steam Library" || $share == "TV Shows 4" ]]; then host=DOOKINTEL; fi
  access=rw; if [[ $share == roms ]]; then access=ro; fi
  remote=$share
  case "$share" in
   "Bertha") remote="Games and Media" ;;
   "Movies") remote="Movie Archive 1" ;;
   "Movies 2") remote="Movie Archive 2" ;;
   "Steam") remote="Books and Backups" ;;
   "TV Shows") remote="TV Archive 1" ;;
   "TV Shows 2") remote="TV Archive 2" ;;
   "TV Shows 3") remote="Media Dev and Photos" ;;
  esac
  target=${remote// /\\040}
  name=${share// /\\040}
  printf '%s %s cifs %s,credentials=/etc/samba/forge-%s-%s,vers=3.0,uid=%s,gid=%s,file_mode=0600,dir_mode=0700,nosuid,nodev,nofail,_netdev,x-systemd.automount,x-systemd.mount-timeout=15s 0 0\n' "//$host/$target" "$base/$name" "$access" "$uid" "${host,,}" "$uid" "$gid"
 done
}
merge(){
 awk 'NR==FNR {order[++n]=$2; row[$2]=$0; share[$2]=$1; sub(/^\/\/[^/]+\//,"",share[$2]);next}
 ($2 in row) {
  path=$1; sub(/^\/\/[^/]+\//,"",path)
  aliasOK=(($2=="/mnt/dookintel/Bertha" && path=="Games\\040and\\040ROMs") || ($2=="/mnt/dookintel/TV\\040Shows\\0403" && path=="Sweet\\040Spot\\040Library"))
  if($3!="cifs" || (!aliasOK && path!=share[$2] && $2!="/mnt/dookintel/" path) || (tolower($1)!="//dookintel/" tolower(path) && $4 !~ /credentials=\/etc\/samba\/forge-/ && index(row[$2],$1 " ")!=1)){print "Conflicting mount " $2 > "/dev/stderr";exit 2}
  next
 }
 {print}
 END{for(i=1;i<=n;i++)print row[order[i]]}' "$1" "$2"
}
if ((preview)); then render; exit; fi
[[ $uid != 0 ]] || { echo 'Run as the desktop user.' >&2; exit 1; }
umask 077
tmp=$(mktemp -d)
trap 'rm -f -- "$tmp/rows" "$tmp/fstab" "$tmp/old"; rmdir "$tmp"' EXIT
render > "$tmp/rows"
cp /etc/fstab "$tmp/old"
merge "$tmp/rows" "$tmp/old" > "$tmp/fstab"
sudo -v
command -v mount.cifs >/dev/null || sudo pacman -S --needed cifs-utils
sudo install -d /etc/samba
hosts=("$server")
if ((legacy)) && [[ ${server,,} != dookintel ]]; then hosts+=(DOOKINTEL); fi
for host in "${hosts[@]}"; do
 cred="/etc/samba/forge-$uid-${host,,}"
 if ((reset)) || ! sudo test -f "$cred"; then
  read -r -p "SMB username for $host " user
  read -r -s -p "SMB password for $host " secret; echo
  [[ -n $user && -n $secret ]] || exit 2
  printf 'username=%s\npassword=%s\n' "$user" "$secret" | sudo install -m 600 /dev/stdin "$cred"
  unset secret
 fi
done
for share in "${shares[@]}"; do sudo mkdir -p -- "$base/$share"; done
findmnt --verify --tab-file "$tmp/fstab" >/dev/null
if ! cmp -s "$tmp/old" "$tmp/fstab"; then
 cmp -s /etc/fstab "$tmp/old" || { echo 'fstab changed. Retry.'; exit 1; }
 sudo cp -p /etc/fstab "/etc/fstab.forge.$(date +%Y%m%d%H%M%S)"
 sudo install -m 644 "$tmp/fstab" /etc/fstab
fi
sudo systemctl daemon-reload
for share in "${shares[@]}"; do
 path="$base/$share"
 if mountpoint -q "$path"; then
  echo "Already mounted $path. Restart to pick up server changes."
 else
  sudo systemctl start "$(systemd-escape --path --suffix=automount "$path")"
 fi
done
