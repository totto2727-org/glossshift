{
  lib,
  stdenv,
  writeText,
  darwin,
  tky,
  swift,
  cacert,
  rcodesign,
  glossshift-llama-server,
}:

let
  fs = lib.fileset;
  isProdFile =
    file:
    !(lib.hasSuffix "_test.tky" file.name)
    && !(lib.hasSuffix "_wbtest.tky" file.name)
    && !(lib.hasSuffix "_e2e_test.tky" file.name);
  src = fs.toSource {
    root = ../.;
    fileset = fs.intersection (fs.unions [
      ../tky.mod
      ../pkg
      ../cmd/glossshift
      ../macos/packaging
    ]) (fs.fileFilter isProdFile ../.);
  };
  artifactMap = writeText "glossshift-tky-artifact-map.json" (
    builtins.toJSON {
      "std/clipboard#tky_clipboard" = "${tky.stdBridges.clipboard}/lib/libtky_clipboard_bridge.a";
      "std/crypto_backend#tky_crypto" = "${tky.stdBridges.crypto}/lib/libtky_crypto_bridge.a";
      "std/http_native#tky_tls" = "${tky.stdBridges.tls}/lib/libtky_tls_bridge.a";
    }
  );
  runtimeJson = writeText "glossshift-runtime.json" (
    builtins.toJSON {
      llamaServer = "${glossshift-llama-server}/bin/llama-server";
      sslCertFile = "${cacert}/etc/ssl/certs/ca-bundle.crt";
    }
  );
in
stdenv.mkDerivation {
  pname = "glossshift-app";
  version = "0.2.0";
  inherit src;
  TKY_NO_AUTO_NIX = "1";
  TKY_ARTIFACT_MAP = "${artifactMap}";
  nativeBuildInputs = [
    tky
    swift
    (lib.getBin darwin.cctools)
    rcodesign
  ];
  buildPhase = ''
    runHook preBuild
    export HOME="$TMPDIR/home"
    export XDG_CACHE_HOME="$TMPDIR/cache"
    export TKY_TARGET_DIR="$TMPDIR/tky-build"
    export TKY_SWIFT_LIB_DIR="${swift.swift}/lib/swift/macosx"
    mkdir -p "$HOME" "$XDG_CACHE_HOME" "$TKY_TARGET_DIR" "$TMPDIR/out"
    tky app build --target macos --release --sign-identity none --output "$TMPDIR/out" cmd/glossshift
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications"
    cp -R "$TMPDIR/out/GlossShift.app" "$out/Applications/GlossShift.app"
    app="$out/Applications/GlossShift.app"
    chmod -R u+w "$app"
    mkdir -p "$app/Contents/Resources"
    cp "${runtimeJson}" "$app/Contents/Resources/runtime.json"
    chmod 0644 "$app/Contents/Resources/runtime.json"
    rcodesign sign "$app"
    runHook postInstall
  '';
  dontFixup = true;
  meta = {
    description = "In-process Swift 6 AppKit macOS bundle for GlossShift";
    license = lib.licenses.mit;
    platforms = [ "aarch64-darwin" ];
  };
}
