{
  # The SDK checks of logos-ui-contracts (DECISIONS G1170): each Logos SDK generates a client for
  # every contract here, with its sensitivity marks carried, and the C++ SDK the provider side.
  # A flake of its own, so that a module using logos-ui-contracts locks only logos-sdk-common
  # through it, not three SDKs. Run from the repository's root: `nix flake check ./checks`.
  description = "logos-ui-contracts: client generation in the Nim, Rust and C++ SDKs";

  inputs = {
    contracts.url = "path:..";
    logos-sdk-nim.url = "github:logos-co/logos-sdk-nim/9226c7aa24e296728bb3f3dcec15f20389a7c86e";
    logos-sdk-rust.url = "github:logos-co/logos-sdk-rust/b9240f127b52fb447f060c2c27cae244dd7a0b73";
    logos-sdk-cpp.url = "github:logos-co/logos-sdk-cpp/226ea98ef0c185d613a346f07e22329008a4c0f3";
  };

  outputs =
    {
      self,
      contracts,
      logos-sdk-nim,
      logos-sdk-rust,
      logos-sdk-cpp,
    }:
    let
      common = contracts.inputs.logos-sdk-common;
      inherit (common.inputs.nixpkgs) lib;
      systems = builtins.filter (
        s:
        builtins.hasAttr s logos-sdk-nim.packages
        && builtins.hasAttr s logos-sdk-rust.packages
        && builtins.hasAttr s logos-sdk-cpp.packages
      ) (builtins.attrNames common.packages);
    in
    {
      checks = lib.genAttrs systems (
        system:
        let
          pkgs = common.inputs.nixpkgs.legacyPackages.${system};
          prompt = contracts.lib.contracts.consent_prompt;
          run =
            name: inputs: script:
            pkgs.runCommand name { nativeBuildInputs = inputs ++ [ common.packages.${system}.lcn-common ]; } ''
              set -eu
              ${script}
              touch $out
            '';
          # A provider of the contract, as the shell will be: its own contract has one method, and
          # `_implements` names the computed root.
          providerDoc = pkgs.writeText "prompt_provider_fixture.cddl" ''
            ; -- metadata --
            _module = "prompt_provider_fixture"
            _implements = [
              h'${prompt.root}',
            ]

            prompt_provider_fixture.ping_request = {}

            prompt_provider_fixture.ping_response = {}
          '';
        in
        {
          # Nim: `lcn-gen calls` writes `invoke` and `prepareInvoke` for `prompt_secret`, each
          # naming the marked response, so the kit erases it.
          nim-client = run "nim-client" [ logos-sdk-nim.packages.${system}.lcn-gen ] ''
            lcn-gen calls --out:out ${prompt.cddl}
            ls out
            grep -q 'routeCall(.*"prompt_secret".*"consent_prompt.prompt_secret_response")' out/consent_prompt_calls.nim
            grep -q 'ConsentPromptPromptSecretRequest' out/consent_prompt_calls.nim
          '';

          # Rust: `logos-sdk-gen render` writes the types, each erasable (`Wipe`), for
          # `Route::call_async_sensitive` and `call_typed`; it writes no typed client for an
          # interface contract (G1173).
          rust-client = run "rust-client" [ logos-sdk-rust.packages.${system}.logos-sdk-gen ] ''
            logos-sdk-gen render --out out ${prompt.description}
            ls out
            grep -q 'pub struct PromptSecretRequest' out/consent_prompt_types.rs
            grep -q 'impl sdk__::wipe::Wipe for PromptSecretResponse ' out/consent_prompt_types.rs
          '';

          # C++: `logos-cpp-gen render` writes the types with the document's root, and
          # `logos-cpp-gen client` the client, whose `prompt_secret` calls mark the response.
          cpp-client = run "cpp-client" [ logos-sdk-cpp.packages.${system}.cppGen ] ''
            mkdir out
            logos-cpp-gen render ${prompt.description} --out:out
            logos-cpp-gen client ${prompt.description} --out:out
            ls out
            grep -q 'LOGOS_CPP_DOCUMENT_consent_prompt_ROOT_0' out/consent_prompt.hpp
            grep -q '"prompt_secret", req, false, true)' out/consent_prompt_client.hpp
            grep -q '"prompt_secret", req, timeout_ms, false, true)' out/consent_prompt_client.hpp
          '';

          # C++: a module implementing the contract renders, with `prompt_secret` dispatched to its
          # hook and the response marked, and its export lists.
          cpp-provider = run "cpp-provider" [ logos-sdk-cpp.packages.${system}.cppGen ] ''
            lcn-common describe --out:d --interface:${prompt.cddl} ${providerDoc}
            mkdir out
            logos-cpp-gen render d/prompt_provider_fixture.lcnbd --out:out
            ls out
            grep -q '"prompt_secret", ::logos::sdk::schema::At{.*}, ::logos::sdk::schema::At{.*}, false, true, params' out/prompt_provider_fixture_module.cpp
            test -s out/prompt_provider_fixture.map
            test -s out/prompt_provider_fixture.exp
          '';
        }
      );
    };
}
