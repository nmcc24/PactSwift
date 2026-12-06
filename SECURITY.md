# Security Policy

Report vulnerabilities privately through GitHub security advisories on this repository. Do not open a public issue.

While 2.0 is in beta, only the latest published beta is supported: a fix ships in the next beta. Once 2.0.0 ships, the latest 2.x release is supported. This fork does not maintain 1.x (use upstream).

## Pact plugins

Verifying a pact can make the Pact core download and run a Pact plugin that the pact declares: when the plugin is not installed in `~/.pact/plugins` (or in `$PACT_PLUGIN_DIR`, when that is set), the core fetches it from the Pact Foundation's plugin index and starts it as a child process with the rights of your test process. PactSwift refuses pacts that declare a plugin in `.files` and `.directories` sources unless you pass `ProviderVerifier.Options(allowPlugins: true)`. It cannot check pacts from a Pact Broker or a URL before the core fetches them: anyone who can publish a pact to your broker can make your provider verification download and run a plugin from that index. Verify only pacts from sources you trust.
