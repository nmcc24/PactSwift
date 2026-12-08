# Security Policy

Report vulnerabilities privately through GitHub security advisories on this repository. Do not open a public issue.

While 2.0 is in beta, only the latest published beta is supported: a fix ships in the next beta. Once 2.0.0 ships, the latest 2.x release is supported. This fork does not maintain 1.x (use upstream).

## Pact plugins

1. Verifying a pact can make the Pact core download and run a Pact plugin that the pact declares. When the plugin is not installed in `~/.pact/plugins` (or in `$PACT_PLUGIN_DIR`, when that is set), the core fetches it from the Pact Foundation's plugin index and starts it as a child process with the rights of your test process.
2. `ProviderVerifier.Options(allowPlugins: false)`, the default, refuses such pacts in `.files` and `.directories` sources only. PactSwift reads those local files before the run and throws `invalidOptions` when one declares a plugin.
3. For `.broker` and `.urls` sources, `allowPlugins` has no effect: the core fetches those pacts during the run, and anyone who can publish a pact to your broker or URL can make your provider verification download and run a plugin from that index. Mitigations: publish to the broker only from publishers you trust, run the verification in a least-privilege CI job that holds no secrets it does not need, or download the pacts and verify them as `.files`, where `allowPlugins: false` applies. The Pact core has no switch to refuse plugins; the request for one is [pact-foundation/pact-plugins#129](https://github.com/pact-foundation/pact-plugins/issues/129). Once the core has one, a 2.x minor release may make `allowPlugins: false` apply to `.broker` and `.urls` sources too.
