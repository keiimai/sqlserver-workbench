#!/bin/bash
# --- 持ち込み先が渡す ODBC ドライバー一式を、ラボで真似て作る（Microsoft の公式の deb から。README.md）---
# 使い方: LAB_ACCEPT_EULA=Y bash mounts/build-odbc-driver.sh <linux/amd64|linux/arm64> <出力先>
# 出力先の形: opt/microsoft/（ドライバー本体）・etc/odbcinst.ini（登録）・bin/odbcinst と bin/odbc_config（unixODBC の道具）・lib/（それらが使う共有ライブラリ）・driver.json・build-checks.csv（作るときの検査の結果）
set -euo pipefail
platform="${1:?プラットフォーム（linux/amd64 か linux/arm64）を渡してください}"
dest="${2:?出力先を渡してください}"
if [ "${LAB_ACCEPT_EULA:-}" != Y ]; then
  echo "Microsoft ODBC Driver の使用条件に同意してから、LAB_ACCEPT_EULA=Y を設定してください。" >&2
  exit 1
fi

# --- ドライバーの版と、deb の SHA-256（プラットフォームごと）---
version="18.7.1.1-1"
case "$platform" in
  linux/amd64) arch=amd64; sha=f506cb3de8b34cd94e9014d247b39e9dfd7effad79edad3ab67096dc3c1b6b0e ;;
  linux/arm64) arch=arm64; sha=6a4cafb5efe6b899aeb674de56fdceee2380930f1a46c3693ba70f41291c81eb ;;
  *) echo "対応していないプラットフォームです: $platform" >&2; exit 1 ;;
esac
base="ubuntu:24.04@sha256:9c7f200c07e3d4a03e7249d2c16bf66a51120fb876aa2242cf31451412543289"

# --- 書き終えてから置き換える（半端な一式を残さない。docker の差し込みには絶対パスが要る）---
mkdir -p "$(dirname "$dest")"
dest="$(cd "$(dirname "$dest")" && pwd)/$(basename "$dest")"
partial="${dest}.partial"
rm -rf "$partial"
mkdir -p "$partial"
docker run --rm --platform "$platform" -v "$partial:/out" \
  -e VERSION="$version" -e ARCH="$arch" -e SHA="$sha" -e PLATFORM="$platform" \
  "$base" bash -euo pipefail -c '
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends ca-certificates wget >/dev/null
    deb=/tmp/msodbcsql18.deb
    wget -q -O "$deb" "https://packages.microsoft.com/ubuntu/24.04/prod/pool/main/m/msodbcsql18/msodbcsql18_${VERSION}_${ARCH}.deb"
    echo "$SHA  $deb" | sha256sum -c - >/dev/null
    # --- ドライバーが直に使うのに、deb の依存に無いもの（Kerberos の GSSAPI）も入れる ---
    ACCEPT_EULA=Y apt-get install -y -qq --no-install-recommends "$deb" libgssapi-krb5-2 >/dev/null
    driver=$(ls /opt/microsoft/msodbcsql18/lib64/libmsodbcsql-18.*.so.* | head -n 1)
    mkdir -p /out/etc /out/lib /out/opt /out/bin
    cp -a /opt/microsoft /out/opt/
    # --- unixODBC の道具（R の odbc 1.6 は、odbcinst が PATH に無いか、odbc_config で unixODBC を見つけられないと繋がない）---
    cp /usr/bin/odbcinst /out/bin/
    printf "#!/bin/sh\n# unixODBC の odbc_config の代わり（R の odbc が unixODBC の場所を知るためだけに使う）\ncase \"\$1\" in --version) echo 2.3.12 ;; *) echo /opt/lab-odbc/lib ;; esac\n" > /out/bin/odbc_config
    chmod 0755 /out/bin/odbc_config
    # --- ドライバーの登録（コンテナの中の /opt/microsoft を指す）---
    printf "[ODBC Driver 18 for SQL Server]\nDescription=Microsoft ODBC Driver 18 for SQL Server\nDriver=%s\nUsageCount=1\n" "$driver" > /out/etc/odbcinst.ini
    : > /out/etc/odbc.ini
    # --- ドライバーが使う共有ライブラリ（C の標準ライブラリと、受け口の libodbc.so.2 を除く）---
    skip="^(linux-vdso|ld-linux|libc\.so|libm\.so|libdl\.so|librt\.so|libpthread\.so|libresolv\.so|libstdc\+\+\.so|libgcc_s\.so|libodbc\.so)"
    for lib in $( (ldd "$driver"; ldd /usr/bin/odbcinst) | awk "/=> \\//{print \$1\"|\"\$3}"); do
      name=${lib%%|*}; path=${lib##*|}
      if ! echo "$name" | grep -Eq "$skip"; then cp -L "$path" "/out/lib/$name"; fi
    done
    # --- 一式だけでドライバーと道具の共有ライブラリが全部解決するかを確かめる ---
    unresolved=$( (LD_LIBRARY_PATH=/out/lib ldd "$driver"; LD_LIBRARY_PATH=/out/lib ldd /out/bin/odbcinst) | grep "not found" || true)
    if [ -n "$unresolved" ]; then echo "一式で解決しない共有ライブラリ: $unresolved" >&2; exit 1; fi
    pkgs=$(dpkg-query -W -f "\${Package}=\${Version}\n" msodbcsql18 odbcinst libodbcinst2 unixodbc-common libkrb5-3 libgssapi-krb5-2 openssl 2>/dev/null | paste -sd, -)
    # --- 作るときの検査の結果を CSV に残す（ここまで来れば、どれも通っている。通らなければ上で止まる）---
    libs=$(ls /out/lib | paste -sd " " -)
    printf "\xef\xbb\xbf\"check\",\"status\",\"detail\"\n\"deb_sha256\",\"PASS\",\"%s\"\n\"libraries\",\"PASS\",\"%s\"\n\"packages\",\"PASS\",\"%s\"\n" \
      "$SHA" "$libs" "$pkgs" > /out/build-checks.csv
    printf "{\"name\":\"ODBC Driver 18 for SQL Server\",\"package\":\"msodbcsql18\",\"version\":\"%s\",\"platform\":\"%s\",\"deb_sha256\":\"%s\",\"driver\":\"%s\",\"source\":\"lab\",\"apt\":\"%s\"}\n" \
      "$VERSION" "$PLATFORM" "$SHA" "$driver" "$pkgs" > /out/driver.json
  '
rm -rf "$dest"
mv "$partial" "$dest"
echo "[mounts] 作りました: $dest"
