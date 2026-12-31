{
  lib,
  stdenvNoCC,
  writeText,
  tky,
  cacert,
  makeBinaryWrapper,
  glossshift-llama-server,
}:

let
  fs = lib.fileset;
  isProdTky =
    file:
    !(lib.hasSuffix "_test.tky" file.name)
    && !(lib.hasSuffix "_wbtest.tky" file.name)
    && !(lib.hasSuffix "_e2e_test.tky" file.name);
  src = fs.toSource {
    root = ../.;
    fileset = fs.intersection (fs.unions [
      ../tky.mod
      ../pkg/models
      ../pkg/config
      ../pkg/prompt
      ../pkg/cli_plan
      ../pkg/model
      ../pkg/inference
      ../pkg/autostart
      ../cmd/gshift
    ]) (fs.fileFilter isProdTky ../.);
  };
  artifactMap = writeText "gshift-tky-artifact-map.json" (
    builtins.toJSON {
      "std/crypto_backend#tky_crypto" = "${tky.stdBridges.crypto}/lib/libtky_crypto_bridge.a";
      "std/http_native#tky_tls" = "${tky.stdBridges.tls}/lib/libtky_tls_bridge.a";
    }
  );
in
stdenvNoCC.mkDerivation {
  pname = "gshift";
  version = "0.2.0";
  inherit src;
  TKY_NO_AUTO_NIX = "1";
  TKY_ARTIFACT_MAP = "${artifactMap}";
  nativeBuildInputs = [
    tky
    makeBinaryWrapper
  ];
  buildPhase = ''
    runHook preBuild
    export HOME="$TMPDIR/home"
    export XDG_CACHE_HOME="$TMPDIR/cache"
    export TKY_TARGET_DIR="$TMPDIR/tky-build"
    mkdir -p "$HOME" "$XDG_CACHE_HOME" "$TKY_TARGET_DIR"
    tky build --release cmd/gshift -o "$TMPDIR/gshift-unwrapped"
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec" "$out/bin"
    install -m 0755 "$TMPDIR/gshift-unwrapped" "$out/libexec/gshift"
    makeBinaryWrapper "$out/libexec/gshift" "$out/bin/gshift" \
      --set GLOSSSHIFT_LLAMA_SERVER '${glossshift-llama-server}/bin/llama-server' \
      --set SSL_CERT_FILE '${cacert}/etc/ssl/certs/ca-bundle.crt'
    runHook postInstall
  '';
  meta = {
    description = "Pure-native Tsukuyomi CLI for local Markdown translation";
    license = lib.licenses.mit;
    mainProgram = "gshift";
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
    ];
  };
}
