{
  lib,
  stdenvNoCC,
  glossshift-app,
  gshift,
}:

stdenvNoCC.mkDerivation {
  pname = "glossshift";
  version = "0.2.0";
  dontUnpack = true;
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications" "$out/bin"
    ln -s '${glossshift-app}/Applications/GlossShift.app' "$out/Applications/GlossShift.app"
    ln -s "$out/Applications/GlossShift.app/Contents/MacOS/GlossShift" "$out/bin/glossshift"
    ln -s '${gshift}/bin/gshift' "$out/bin/gshift"
    runHook postInstall
  '';
  dontFixup = true;
  meta = {
    description = "Native macOS streaming translation popup and pure-native Markdown CLI";
    license = lib.licenses.mit;
    mainProgram = "glossshift";
    platforms = [ "aarch64-darwin" ];
  };
}
