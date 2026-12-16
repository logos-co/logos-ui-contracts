# logos-ui-contracts

Interface contracts that Logos modules use to reach a deployment's user interface, with no user-interface code:
backends that call them stay free of Qt and of any shell. The first is `consent_prompt`, through which a backend asks
the person for a secret in the deployment's own trusted dialog.

The repository's name is provisional.

## Licence

Dual-licensed under the MIT licence (`LICENSE-MIT`) and the Apache License 2.0 (`LICENSE-APACHE-v2`), at
your option.
