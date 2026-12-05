# Patches to the Pact core sources

`Scripts/build-pact-ffi` applies every `*.patch` here (lower-case `.patch`, ASCII names `NNNN-<what>.patch`) to the pinned pact-reference checkout, in name order, before
it builds. Paths in a patch are relative to the pact-reference root. A patch that does not apply stops the build.
`build-info.txt`, the release notes of each `pact-ffi-<version>-<revision>` release and `THIRD_PARTY_NOTICES` list
the patches, so a released core never differs from upstream silently. `pactffi_version` still reports the upstream
version.

Adding, changing or removing a patch changes the core: bump `BUILD_REVISION` in
`.github/workflows/build_libpact_ffi.yml` unless the Pact core version changes too.

On every Pact core bump, check each patch: drop it when upstream has the fix, refresh it when upstream changed the
file.

| Patch | Why | Upstream |
|---|---|---|
| `0001-pact-models-offset-hour.patch` | `pact_models` reads the hour of a zone offset (`Z`, `X`, `x`, `O`) with the hour-of-am-pm parser, which accepts 0 to 11. In a zone at ±12:00 or beyond (New Zealand, Fiji, Tonga, Samoa, Kiribati) the core generates a date or time that its own matcher rejects. The patch reads offset hours 0 to 18 and adds unit tests. | Not fixed in pact-reference 0.5.14 (`rust/pact_models/src/time_utils.rs`) |
