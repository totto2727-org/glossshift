{
  description = "A native macOS translation popup and Markdown CLI built with Tsukuyomi";

  inputs = {
    nixpkgs.url = "https://flakehub.com/f/NixOS/nixpkgs/0.1";
    nixpkgs-llama.url = "github:NixOS/nixpkgs/d4f25a3e562008648d45bcf2d70bcc7422cad84e";
    tsukuyomi.url = "github:totto2727-org/tsukuyomi-lang";
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-llama,
      tsukuyomi,
      ...
    }:
    let
      overlay = final: _previous: {
        tky = tsukuyomi.packages.${final.stdenv.hostPlatform.system}.tky;
        glossshift-llama-server =
          nixpkgs-llama.legacyPackages.${final.stdenv.hostPlatform.system}.llama-cpp;
        gshift = final.callPackage ./nix/gshift.nix { };
        glossshift-app = final.callPackage ./nix/swift-macos.nix { };
        glossshift = final.callPackage ./package.nix { };
      };
      mkPkgs =
        system:
        import nixpkgs {
          inherit system;
          overlays = [ overlay ];
        };
      darwinPkgs = mkPkgs "aarch64-darwin";
      linuxPkgs = mkPkgs "x86_64-linux";
      mkArtifactMap =
        pkgs: name: bridges:
        pkgs.writeText name (builtins.toJSON bridges);
      ciArtifactMap =
        pkgs:
        mkArtifactMap pkgs "glossshift-ci-tky-artifact-map.json" {
          "std/crypto_backend#tky_crypto" = "${pkgs.tky.stdBridges.crypto}/lib/libtky_crypto_bridge.a";
          "std/http_native#tky_tls" = "${pkgs.tky.stdBridges.tls}/lib/libtky_tls_bridge.a";
        };
      darwinDevArtifactMap = mkArtifactMap darwinPkgs "glossshift-dev-tky-artifact-map.json" {
        "std/clipboard#tky_clipboard" = "${darwinPkgs.tky.stdBridges.clipboard}/lib/libtky_clipboard_bridge.a";
        "std/crypto_backend#tky_crypto" = "${darwinPkgs.tky.stdBridges.crypto}/lib/libtky_crypto_bridge.a";
        "std/http_native#tky_tls" = "${darwinPkgs.tky.stdBridges.tls}/lib/libtky_tls_bridge.a";
      };
      mkCiShell =
        pkgs:
        pkgs.mkShell {
          TKY_NO_AUTO_NIX = "1";
          TKY_ARTIFACT_MAP = "${ciArtifactMap pkgs}";
          packages = [
            pkgs.tky
            pkgs.just
          ];
        };
    in
    {
      overlays.default = overlay;

      packages = {
        aarch64-darwin = {
          inherit (darwinPkgs)
            gshift
            glossshift
            glossshift-llama-server
            ;
          default = darwinPkgs.glossshift;
        };
        x86_64-linux = {
          inherit (linuxPkgs)
            gshift
            glossshift-llama-server
            ;
          default = linuxPkgs.gshift;
        };
      };

      devShells = {
        aarch64-darwin = {
          ci = mkCiShell darwinPkgs;
          default = darwinPkgs.mkShell {
            TKY_NO_AUTO_NIX = "1";
            TKY_ARTIFACT_MAP = "${darwinDevArtifactMap}";
            GLOSSSHIFT_LLAMA_SERVER = "llama-server";
            SSL_CERT_FILE = "${darwinPkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
            packages = [
              darwinPkgs.tky
              darwinPkgs.just
              darwinPkgs.swift
              darwinPkgs.glossshift-llama-server
            ];
          };
        };
        x86_64-linux = {
          ci = mkCiShell linuxPkgs;
        };
      };
    };
}
