{
  description = "logos-ui-contracts: interface contracts through which Logos modules reach a deployment's user interface, with no user-interface code";

  inputs = {
    # The language-neutral schema layer. Its `lcn-common` writes every generated file here,
    # the root included (DECISIONS G1170): no root is typed by hand. Locked to an exact revision.
    logos-sdk-common.url = "github:logos-co/logos-sdk-common/cef76dbea36646ac9cb585e67a00b587f967b336";
  };

  outputs =
    { self, logos-sdk-common }:
    let
      inherit (logos-sdk-common.inputs.nixpkgs) lib;
      systems = builtins.attrNames logos-sdk-common.packages;
      forAllSystems = f: lib.genAttrs systems f;

      # The repository without its flake files, so editing them rebuilds no check.
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [
          ./contracts
          ./docs
          ./tools
        ];
      };

      # The contracts this repository defines, by file stem. Each has `contracts/<stem>.cddl`
      # and its generated files under `contracts/generated/`.
      contracts = [ "consent_prompt" ];

      perSystem =
        system:
        let
          pkgs = logos-sdk-common.inputs.nixpkgs.legacyPackages.${system};
          lcnCommon = logos-sdk-common.packages.${system}.lcn-common;
          regen = pkgs.writeShellApplication {
            name = "logos-ui-contracts-regen";
            runtimeInputs = [
              lcnCommon
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
              pkgs.diffutils
              pkgs.python3
            ];
            text = builtins.readFile ./tools/regen.sh;
          };
        in
        {
          inherit pkgs lcnCommon regen;
        };
      bySystem = forAllSystems perSystem;
    in
    {
      # For consumers: the documents and the computed roots, as flake data.
      # `inputs.logos-ui-contracts.lib.contracts.consent_prompt.cddl` is the document a backend's
      # SDK generates its client from; `.description` the binding description (`.lcnbd`) the
      # Rust and C++ generators read; `.root` the schema root in hex; `.schema` the
      # `logos.schema_response` bytes a route to the contract is opened with (G1170).
      lib.contracts = lib.genAttrs contracts (stem: {
        cddl = "${src}/contracts/${stem}.cddl";
        description = "${src}/contracts/generated/${stem}.lcnbd";
        header = "${src}/contracts/generated/${stem}_types.h";
        root = lib.removeSuffix "\n" (builtins.readFile ./contracts/generated/${stem}.root);
        schema = "${src}/contracts/generated/${stem}.schema.cbor";
      });

      packages = forAllSystems (system: {
        # The contracts and their documentation, as installed files.
        default = bySystem.${system}.pkgs.runCommand "logos-ui-contracts" { } ''
          mkdir -p $out/share/logos-ui-contracts
          cp -r ${src}/contracts ${src}/docs $out/share/logos-ui-contracts/
        '';
        regen = bySystem.${system}.regen;
      });

      # `nix run .#regen` at the repository's root writes `contracts/generated/` again.
      apps = forAllSystems (system: {
        regen = {
          type = "app";
          program = lib.getExe bySystem.${system}.regen;
          meta.description = "Write contracts/generated/ again from the documents";
        };
      });

      checks = forAllSystems (
        system:
        let
          s = bySystem.${system};
          run =
            name: script:
            s.pkgs.runCommand name {
              nativeBuildInputs = [
                s.regen
                s.lcnCommon
                s.pkgs.diffutils
                s.pkgs.gnused
                s.pkgs.python3
              ];
            } script;
        in
        {
          # The committed generated files are what `lcn-common` writes from the documents now.
          generated-current = run "generated-current" ''
            cp -r ${src} repo && chmod -R u+w repo && cd repo
            rm -rf contracts/generated
            logos-ui-contracts-regen
            diff -r ${src}/contracts/generated contracts/generated
            touch $out
          '';

          # tools/schema_response.py writes, for logos-sdk-common's `lcn.storage_fetch` document,
          # the very bytes logos-sdk-common's own code computed for it (its generated
          # `LcnStorageFetchSchema`), so the `.schema.cbor` files here are what an SDK would build.
          schema-response-known-answer = run "schema-response-known-answer" ''
            common=${logos-sdk-common}/logos_sdk_common/contracts
            python3 -I ${src}/tools/schema_response.py $common/lcn_storage_fetch.cddl mine.cbor
            python3 -I ${src}/tools/schema_response_kat.py $common/generated/lcn_storage_fetch_root.nim mine.cbor
            touch $out
          '';

          # A provider that names the computed root in `_implements` is accepted; one whose
          # root no longer matches the document, or whose own method reuses the interface's bare
          # method name (INTERFACE l.319-322), is refused (G1171, G1172).
          provider-accepts = run "provider-accepts" ''
            sh ${src}/tools/provider-check.sh ${src}
            touch $out
          '';
        }
      );

      formatter = forAllSystems (system: bySystem.${system}.pkgs.nixfmt-rfc-style);
    };
}
