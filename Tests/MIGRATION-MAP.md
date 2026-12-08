# Test migration map: 1.x to 2.0

One row per 1.x test. Paths are relative to `Tests/` at tag `v1-final` for 1.x and to `Tests/PactSwiftTests/` for 2.0.

## Matchers and generators

The 80 non-Objective-C tests are ported to Swift Testing. The test display name is the 1.x name. The 1.x assertions on `rules`, `value` and `generator` properties become assertions on the integration JSON, because 2.0 values hold parameters only.

| 1.x file | 1.x test | 2.0 file | 2.0 test | Status |
|---|---|---|---|---|
| `Matchers/DecimalLikeTests.swift` | `testMatcher_DecimalLike_InitsWithValue` | `Values/Matchers/DecimalLikeTests.swift` | `initsWithValue` | ported |
| `Matchers/DecimalLikeTests.swift` | `testMatcher_DecimalLike_SetsRules` | `Values/Matchers/DecimalLikeTests.swift` | `setsRules` | ported |
| `Matchers/EachKeyLikeTests.swift` | `testMatcher_EachKeyLike_InitsWithStringValue` | `Values/Matchers/EachKeyLikeTests.swift` | `initsWithStringValue` | ported |
| `Matchers/EachKeyLikeTests.swift` | `testMatcher_EachKeyLike_InitsWithIntValue` | `Values/Matchers/EachKeyLikeTests.swift` | `initsWithIntValue` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_InitsWithValue` | `Values/Matchers/EachLikeTests.swift` | `initsWithValue` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_InitsWithDefault_MinValue` | `Values/Matchers/EachLikeTests.swift` | `initsWithDefaultMin` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_InitsWithProvided_MinValue` | `Values/Matchers/EachLikeTests.swift` | `initsWithProvidedMin` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_InitsWithout_MaxValue` | `Values/Matchers/EachLikeTests.swift` | `initsWithoutMax` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_InitsWithProvided_MaxValue` | `Values/Matchers/EachLikeTests.swift` | `initsWithProvidedMax` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_InitsWithMinAndMaxValue` | `Values/Matchers/EachLikeTests.swift` | `initsWithMinAndMax` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_InitsWithCount` | `Values/Matchers/EachLikeTests.swift` | `initsWithCount` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_SetsMinMaxRules` | `Values/Matchers/EachLikeTests.swift` | `setsMinMaxRules` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_SetsDefaultMinParametersRules` | `Values/Matchers/EachLikeTests.swift` | `setsDefaultMinParametersRules` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_OmitsMaxParametersRules` | `Values/Matchers/EachLikeTests.swift` | `omitsMaxParametersRules` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_OmitsDefaultMinParametersRules` | `Values/Matchers/EachLikeTests.swift` | `omitsDefaultMinParametersRules` | ported |
| `Matchers/EachLikeTests.swift` | `testMatcher_EachLike_HandlesBogusMinMax` | `Values/Matchers/EachLikeTests.swift` | `handlesBogusMinMax` | changed behaviour: min greater than max throws (1.x swapped them) |
| `Matchers/EqualToTests.swift` | `testMatcher_Equal_InitsWithToString` | `Values/Matchers/EqualToTests.swift` | `initsWithString` | ported |
| `Matchers/EqualToTests.swift` | `testMatcher_Equal_InitsWithToInt` | `Values/Matchers/EqualToTests.swift` | `initsWithInt` | ported |
| `Matchers/EqualToTests.swift` | `testMatcher_EqualTo_InitsWithDouble` | `Values/Matchers/EqualToTests.swift` | `initsWithDouble` | ported |
| `Matchers/EqualToTests.swift` | `testMatcher_EqualTo_InitsWithArrayOfStrings` | `Values/Matchers/EqualToTests.swift` | `initsWithArrayOfStrings` | ported |
| `Matchers/EqualToTests.swift` | `testMatcher_EqualTo_InitsWithDecimal` | `Values/Matchers/EqualToTests.swift` | `initsWithDecimal` | ported |
| `Matchers/EqualToTests.swift` | `testMatcher_EqualTo_SetsRules` | `Values/Matchers/EqualToTests.swift` | `setsRules` | ported |
| `Matchers/FromProviderStateTests.swift` | `testMatcher_FromProviderState_InitsWithValue` | `Values/Matchers/FromProviderStateTests.swift` | `initsWithValue` | ported |
| `Matchers/FromProviderStateTests.swift` | `testMatcher_FromProviderState_InitsWithparameter` | `Values/Matchers/FromProviderStateTests.swift` | `initsWithParameter` | ported |
| `Matchers/FromProviderStateTests.swift` | `testMatcher_FromProviderState_SetsRules` | `Values/Matchers/FromProviderStateTests.swift` | `setsRules` | ported |
| `Matchers/IncludesLikeTests.swift` | `testInitsWith_ArrayArgument` | `Values/Matchers/IncludesTests.swift` | `andWithTwoRules` | ported |
| `Matchers/IncludesLikeTests.swift` | `testInitsWith_VariadicArgument` | `Values/Matchers/IncludesTests.swift` | `orBecomesARegex` | ported |
| `Matchers/IncludesLikeTests.swift` | `testInitsWith_ArrayArgument_AndGeneratedValue` | `Values/Matchers/IncludesTests.swift` | `andWithGeneratedValueFromAnArray` | ported |
| `Matchers/IncludesLikeTests.swift` | `testInitsWith_VariadicArgument_AndGeneratedValue` | `Values/Matchers/IncludesTests.swift` | `andWithGeneratedValue` | ported |
| `Matchers/IncludesLikeTests.swift` | `testMatcher_IncludesLike_SetsRules` | `Values/Matchers/IncludesTests.swift` | `everyAndRuleIsAnIncludeWithItsValue` | ported |
| `Matchers/IntegerLikeTests.swift` | `testMatcher_IntegerLike_InitsWithValue` | `Values/Matchers/IntegerLikeTests.swift` | `initsWithValue` | ported |
| `Matchers/IntegerLikeTests.swift` | `testMatcher_IntegerLike_SetsRules` | `Values/Matchers/IntegerLikeTests.swift` | `setsRules` | ported |
| `Matchers/MatchNullTests.swift` | `testMatcher_MatchNull` | `Values/Matchers/MatchNullTests.swift` | `valueIsNull` | ported |
| `Matchers/MatchNullTests.swift` | `testMatcher_MatchNull_SetsRules` | `Values/Matchers/MatchNullTests.swift` | `setsRules` | ported |
| `Matchers/OneOfTests.swift` | `testMatcher_OneOf_InitsWithStringValue` | `Values/Matchers/OneOfTests.swift` | `initsWithStrings` | ported |
| `Matchers/OneOfTests.swift` | `testMatcher_OneOf_InitsWithIntValue` | `Values/Matchers/OneOfTests.swift` | `initsWithInts` | ported |
| `Matchers/OneOfTests.swift` | `testMatcher_OneOf_InitsWithDecimal` | `Values/Matchers/OneOfTests.swift` | `initsWithDecimals` | ported |
| `Matchers/OneOfTests.swift` | `testMatcher_OneOf_InitsWithFloat` | `Values/Matchers/OneOfTests.swift` | `initsWithDoubles` | ported |
| `Matchers/OneOfTests.swift` | `testMatcher_OneOf_UsingOutOfBoundsIndex` | `Values/Matchers/OneOfTests.swift` | `fourInts` | ported |
| `Matchers/OneOfTests.swift` | `testMatcher_OneOf_InitsWithArray` | `Values/Matchers/OneOfTests.swift` | `initsWithAnArray` | ported |
| `Matchers/OneOfTests.swift` | `testMatcher_OneOf_SetsRules` | `Values/Matchers/OneOfTests.swift` | `setsRules` | ported |
| `Matchers/RegexLikeTests.swift` | `testMatcher_RegexLike_InitsWithValue` | `Values/Matchers/RegexLikeTests.swift` | `initsWithValue` | ported |
| `Matchers/RegexLikeTests.swift` | `testMatcher_RegexLike_SetsRules` | `Values/Matchers/RegexLikeTests.swift` | `setsRules` | ported |
| `Matchers/SomethingLikeTests.swift` | `testMatcher_SomethingLike_InitsWithValue` | `Values/Matchers/LikeTests.swift` | `initsWithValue` | ported |
| `Matchers/SomethingLikeTests.swift` | `testMatcher_SomethingLike_SetsRules` | `Values/Matchers/LikeTests.swift` | `setsRules` | ported |
| `ExampleGenerators/DateTimeExpressionTests.swift` | `testDateTimeExpressionExampleGenerator` | `Values/Generators/DateTimeTests.swift` | `expressionAndFormatKeys` | ported |
| `ExampleGenerators/DateTimeTests.swift` | `testDateTimeExampleGenerator` | `Values/Generators/DateTimeTests.swift` | `exampleIsTheGivenDateFormatted` | ported |
| `ExampleGenerators/ProviderStateGeneratorTests.swift` | `testProviderGenerator` | `Values/Matchers/FromProviderStateTests.swift` | `generatorType` | ported |
| `ExampleGenerators/ProviderStateGeneratorTests.swift` | `testProviderGenerator_WithExpression` | `Values/Matchers/FromProviderStateTests.swift` | `generatorKeepsTheExampleAndExpression` | ported |
| `ExampleGenerators/ProviderStateGeneratorTests.swift` | `testProviderGenerator_WithType` | `Values/Matchers/FromProviderStateTests.swift` | `generatorKeyIsPresent` | ported |
| `ExampleGenerators/ProviderStateGeneratorTests.swift` | `testProviderGenerator_SetsRules` | `Values/Matchers/FromProviderStateTests.swift` | `generatorSetsRules` | ported |
| `ExampleGenerators/RandomBooleanTests.swift` | `testBooleanExampleGenerator` | `Values/Generators/RandomBoolTests.swift` | `exampleIsTrue` | ported |
| `ExampleGenerators/RandomDateTests.swift` | `testRandomDate` | `Values/Generators/RandomDateTests.swift` | `defaultFormatIsExplicit` | ported |
| `ExampleGenerators/RandomDateTests.swift` | `testRandomDate_WithFormat` | `Values/Generators/RandomDateTests.swift` | `formattedExampleUsesTheFormat` | ported |
| `ExampleGenerators/RandomDateTests.swift` | `testRandomDate_SetsRules` | `Values/Generators/RandomDateTests.swift` | `setsRules` | ported |
| `ExampleGenerators/RandomDateTimeTests.swift` | `testRandomDateTime` | `Values/Generators/RandomDateTimeTests.swift` | `defaultFormatIsExplicit` | ported |
| `ExampleGenerators/RandomDateTimeTests.swift` | `testRandomDateTime_WithFormat` | `Values/Generators/RandomDateTimeTests.swift` | `formattedExampleUsesTheFormat` | ported |
| `ExampleGenerators/RandomDateTimeTests.swift` | `testRandomDateTime_SetsRules` | `Values/Generators/RandomDateTimeTests.swift` | `setsRules` | ported |
| `ExampleGenerators/RandomDecimalTests.swift` | `testRandomDecimal` | `Values/Generators/RandomDecimalTests.swift` | `defaultHasSixDigits` | ported |
| `ExampleGenerators/RandomDecimalTests.swift` | `testRandomDecimal_WithDigits` | `Values/Generators/RandomDecimalTests.swift` | `digitsAboveNineAreInvalid` | changed behaviour: digits above 9 throw (1.x capped them at 9) |
| `ExampleGenerators/RandomDecimalTests.swift` | `testRandomDecimal_SetsRules` | `Values/Generators/RandomDecimalTests.swift` | `setsRules` | changed behaviour: digits above 9 throw (1.x capped them at 9) |
| `ExampleGenerators/RandomHexadecimalTests.swift` | `testRandomHexadecimal` | `Values/Generators/RandomHexadecimalTests.swift` | `defaultHasEightCharacters` | ported |
| `ExampleGenerators/RandomHexadecimalTests.swift` | `testRandomHexadecimal_WithDigits` | `Values/Generators/RandomHexadecimalTests.swift` | `sixteenCharacters` | ported |
| `ExampleGenerators/RandomHexadecimalTests.swift` | `testRandomHexadecimal_SetsRules` | `Values/Generators/RandomHexadecimalTests.swift` | `setsRules` | ported |
| `ExampleGenerators/RandomIntTests.swift` | `testRandomIntExampleGenerator` | `Values/Generators/RandomIntTests.swift` | `exampleIsTheMinimum` | ported |
| `ExampleGenerators/RandomIntTests.swift` | `testRandomInt_SetsRules` | `Values/Generators/RandomIntTests.swift` | `setsRules` | ported |
| `ExampleGenerators/RandomStringTests.swift` | `testRandomString` | `Values/Generators/RandomStringTests.swift` | `defaultHasTwentyCharacters` | ported |
| `ExampleGenerators/RandomStringTests.swift` | `testRandomString_WithSize` | `Values/Generators/RandomStringTests.swift` | `sizeOfManyCharacters` | ported |
| `ExampleGenerators/RandomStringTests.swift` | `testRandomRegex` | `Values/Generators/RandomStringTests.swift` | `regexGenerator` | ported |
| `ExampleGenerators/RandomStringTests.swift` | `testRandomString_SetsSizeRules` | `Values/Generators/RandomStringTests.swift` | `setsSizeRules` | ported |
| `ExampleGenerators/RandomStringTests.swift` | `testRandomString_SetsRegexRules` | `Values/Generators/RandomStringTests.swift` | `setsRegexRules` | ported |
| `ExampleGenerators/RandomTimeTests.swift` | `testRandomTime` | `Values/Generators/RandomTimeTests.swift` | `defaultFormatIsExplicit` | ported |
| `ExampleGenerators/RandomTimeTests.swift` | `testRandomTime_WithFormat` | `Values/Generators/RandomTimeTests.swift` | `formattedExampleUsesTheFormat` | ported |
| `ExampleGenerators/RandomTimeTests.swift` | `testRandomTime_SetsRules` | `Values/Generators/RandomTimeTests.swift` | `setsRules` | ported |
| `ExampleGenerators/RandomUuidTests.swift` | `testRandomUUIDExampleGenerator` | `Values/Generators/RandomUUIDTests.swift` | `exampleParsesAsAUUID` | ported |
| `ExampleGenerators/RandomUuidTests.swift` | `testRandomUUIDDefaultFormat` | `Values/Generators/RandomUUIDTests.swift` | `defaultFormat` | ported |
| `ExampleGenerators/RandomUuidTests.swift` | `testRandomUUIDUpperCaseHyphenatedFormat` | `Values/Generators/RandomUUIDTests.swift` | `upperCaseHyphenated` | ported |
| `ExampleGenerators/RandomUuidTests.swift` | `testRandomUUIDSimpleFormat` | `Values/Generators/RandomUUIDTests.swift` | `simple` | ported |
| `ExampleGenerators/RandomUuidTests.swift` | `testRandomUUIDLowerCaseHyphenatedFormat` | `Values/Generators/RandomUUIDTests.swift` | `lowerCaseHyphenated` | ported |
| `ExampleGenerators/RandomUuidTests.swift` | `testRandomUUIDURNFormat` | `Values/Generators/RandomUUIDTests.swift` | `urn` | ported |

## Encoding fixes before 2.0

- `like`, `equalTo` and `fromProviderState` reject an array of two or more elements that holds matchers. 1.x wrote per-index rules, which the core cannot express. The golden regression re-expresses `somethingLikeArray` (the only affected fixture of the 131) as a plain array, without the array-level `type` rule.
- `eachLike` writes matchers and generators in the first copy only; copies after it are the plain example, so the pact holds each rule once (1.x wrote them per copy, and the core never removes duplicates). An example of more than 1000 elements, after clamping to `min` and `max`, is an invalid argument.
- `eachKeyLike` matches the values by type, as 1.x did: each entry that is not a matcher or generator is written inside `like`, so the core writes `type` at `$.v.*`. This supersedes the `EachKeyLikeTests` "`values` matcher" line below, which wrote plain entries without a child rule (the core then compares the values by equality). An empty map is an invalid argument. Side effects, for `expected-diffs.json`: a plain-array entry of two or more elements with matchers is rejected (it gave per-index rules at `$.v.*[i]`); a nested `eachKeyLike` entry is a matcher, so it is not wrapped and the core writes no `type` rule at `$.*` there, while golden `eachKeyLikeNested` has one; several plain entries each add one `type` rule at `$.v.*` (duplicates in the rule list, harmless).
- `randomInt` takes `Int32`, the core's range. `randomString(size:)` and `randomHexadecimal(digits:)` are limited to 65535, the core's 16-bit storage; a generated hexadecimal value never has more than 16 characters.
- Generators verify by type by default (`PactValue.GeneratorVerification.byType`); 1.x pinned the example. Pass `verification: .exactExample` for the 1.x behaviour.
- `decimalLike(_: Double)` keeps the double's own shortest text, so very small and large finite values encode (`1e-300`). `RandomDecimal` examples now have the decimal point inside the digits, as the core generates them (`1.00000`); this supersedes the `DecimalLikeTests`/`RandomDecimal` line below for `randomDecimal`. `escapeRegex` works on Unicode scalars, and `oneOf` keeps one alternative per escaped text.
- Date and time formats are limited to what the Pact core 0.5.14 reads and generates (a probe of 0.5.13 on 2026-11-30, recorded in `PactSwiftTests/Values/DateFormatCases.swift`; `DateFormatEvidenceTests` runs every row against the bundled core; the doc comments list the formats), and `D`, `w`, `k` and `K` are rejected because the core fails on some dates or hours with them. `randomDate` takes date letters only; `randomTime` takes time letters and offsets. Examples are in UTC. Offsets from -12:00 to +14:00 are read, because the Pact core is built with a patch for `pact_models`' zone-offset hours (`DateFormatEvidenceTests` checks examples in UTC and in six fixed zones, and CI reruns the suites at +14:00, -12:00 and Chatham's offset).
- `PactValue` is a struct with static constructors (`.string(_:)`, `.int(_:)`, `.array(_:)`, and so on): `switch` over it is not supported, so new matchers can be added without breaking clients.

## Header and query values

- Plain header and query values are sent to the Pact core as `{"value":"<text>"}`, so text that is itself JSON (`{"page":1}`, `{"value":"x"}`) reaches the pact file and the mock server as written, as in 1.x (header values are still trimmed, and the core's multi-value headers such as `Accept` are still split on `,`). Before, the core read such a value as integration JSON: an object without a matcher key became `""` or its `value` member (an array there became several values), and a `pact:matcher:type` key added a matching rule. New tests: `Pact/HeaderQueryValueTests` (pact file and wire, request and response, header and query).

## Regex matchers

- `run` checks every `.regex` matcher with the Pact core's own matcher before the mock server starts. The core matches the whole value (Oniguruma's whole-string search, pinned by `PactFFITests/RegexMatcherCheckTests`). 1.x checked while encoding, but only that the example contained a match (`range(of:options: .regularExpression)`), so 2.0 is stricter: an example 1.x accepted can throw (as with D15's UUID, below), and so can a pattern that Foundation accepted and Oniguruma rejects. In a header the core trims the value, and splits and trims a multi-value header such as `Accept` or `Vary` on commas; the check matches each element, as the mock server does. The example of a `randomString(regex:example:)` generator is checked under both verifications, and a NUL in it throws; under `.exactExample` it is checked as written (no trim, no split on commas in a header), because only an `equality` matcher is written. Under `.byType` (the default) a value that the Pact core generates for the pattern is checked too, because the mock server's matcher will see it; the draw is random, so a pattern whose generated values do not all match it as a whole (`v1|v10`) can throw on some runs. The `generate` example of `includes(.or, generate:)` is checked as well. A pattern the core cannot compile, or an example the pattern does not match, throws `invalidInteraction` naming the place. A `randomString(regex:example:)` pattern the core refuses carries the core's message in the reason. New tests: `Pact/RegexMatcherRunTests`, `Values/RegexCheckEncodingTests`, `PactFFITests/RegexMatcherCheckTests`, `PactFFITests/RegexGeneratorRejectionTests`.

## Repaired and misread arguments

- `eachLike` with `min` greater than `max` throws; 1.x swapped the bounds. `randomDecimal(digits:)` above 9 throws; 1.x capped it at 9. `eachLike` with `max` alone still accepts an empty array (Pact's meaning of a maximum without a minimum), as 1.x's pact did, although its doc promised one element (`v1-final:Sources/Matchers/EachLike.swift:90`); it is pinned through the core.
- A path must be a string that starts with `/`, or a matcher whose example starts with `/`; a generator function at the path, also inside a matcher, throws, because the mock server matches the path by equality on its example and the provider is sent a newly generated path (a `fromProviderState` expression that holds `${` starts with `/` or `${`; a bare parameter name is not judged); 1.x did not check a path matcher's example. A `Content-Type` matcher or generator whose example is not a JSON type throws when the part has a body, and so does a plain `Content-Type` that is not a string; 1.x sent such a body as JSON without complaint. `BodyContentTypeTests.matcherValuedHeaderGivesJSON` still pins that a matcher never decides the body. New tests: `Pact/RepairedArgumentTests` (20 tests, 61 cases).

## Golden regression

The 131 golden files (149 interactions) in `Fixtures/golden-1x` are re-expressed in `PactSwiftTests/Regression/GoldenCases+*.swift` and run through `Pact.run` against the real Pact core. `matchesTheGoldenInteraction` sends each interaction the request that the pact itself holds (read back from the core while the mock server runs), which must match, and a request with one part broken, which must fail with the expected mismatch. `Scripts/pact-diff` compares the pact files that the runs write, on macOS and on the iOS simulator, with the golden files. Every difference is listed with its reason in `Fixtures/expected-diffs.json`. A difference that is not listed fails CI, and so does a listed item that matches nothing.

27 1.x tests are mapped here: the 24 tests of `Model/PactBuilderTests.swift` and the 3 tests of the 1.x recorder. 1.x asserted on the encoded model, and the golden files are the recorded output of that model, so the regression covers each of them. The expected-diffs file keeps one entry per cause.

| 1.x file | 1.x test | 2.0 file | 2.0 test | Status |
|---|---|---|---|---|
| `Model/PactBuilderTests.swift` | `testPact_SetsMatcher_EqualTo` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`equalTo-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsMatcher_SomethingLike` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`somethingLike-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsNestedMatchers_in_SomethingLike` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`somethingLikeObject-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsDefaultMin_EachLikeMatcher` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`eachLike-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsProvidedMin_ForEachLikeMatcher` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`eachLikeMin-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsProvidedMax_ForEachLikeMatcher` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`eachLikeMax-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsMinMax_ForEachLikeMatcher` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`eachLikeMinMax-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsMatcher_IntegerLike` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`integerLike-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsMatcher_DecimalLike` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`decimalLike-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsMatcher_RegexLike` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`regexLike-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_FailsMatcher_InvalidRegex` | `Regression/GoldenRegressionTests.swift` | `regexExampleNotMatchingItsPattern` and `unparsableRegex` | ported: throws invalidInteraction before the run (1.x threw while encoding); a whole-value match, not 1.x's substring search |
| `Model/PactBuilderTests.swift` | `testPact_SetsMatcher_IncludesLike_DefaultsToAND` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`includesAnd-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsMatcher_IncludesLike_CombineMatchersWithOR` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`includesOr-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomBool` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomBool-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomDate` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomDateFormat-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomDateTime` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomDateFormat-body.json`, `randomDateTimeFormat-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomDecimal` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomDecimal-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomHexadecimal` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomHexadecimal-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomInt` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomInt-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomString` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomStringSize-body.json`, `randomStringRegex-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomTime` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomTimeFormat-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_SetsExampleGenerator_RandomUUID` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`randomUuidUpper-body.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_ProcessesMatchers_InHeaders` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (the `*-headers.json` cases, such as `somethingLike-headers.json` and `randomUuidUpper-headers.json`) | superseded by the golden regression |
| `Model/PactBuilderTests.swift` | `testPact_ProcessesMatcher_InRequestPath` | `Regression/GoldenRegressionTests.swift` | `matchesTheGoldenInteraction` (`regexLike-path.json`) | superseded by the golden regression |
| `Golden/GoldenRecordingTests.swift` | `record` | | | deleted: the recorder stays at `v1-final`; superseded by the golden regression |
| `Golden/GoldenRecordingTests.swift` | `recordScenario` | | | deleted: the recorder stays at `v1-final`; superseded by the golden regression |
| `Golden/GoldenRecordingTests.swift` | `writeManifest` | | | deleted: the recorder stays at `v1-final`; superseded by the golden regression |

### Changed behaviour

- 2.0 checks a regex example against its pattern before the run (see "Regex matchers"). 1.x checked when it encoded the pact, but by substring (`range(of:options: .regularExpression)`); 2.0 checks the whole value with the core's matcher, so D15's UUID, which 1.x accepted, had to change. `regexExampleNotMatchingItsPattern` and `unparsableRegex` expect that `invalidInteraction`.
- D1, D1b, D1c: `eachKeyLike` writes the `values` matcher at the map, which 1.x did not. A nested `eachKeyLike` entry is a matcher, so `$.*` of `eachKeyLikeNested` changes from `type` to `values`. Several entries add equal `type` or `integer` matchers to one rule, which changes nothing.
- D2, D2b: every generator written with `verification: .exactExample` gets an `equality` matcher beside it, because the core ignores a generator alone. Where 1.x had no rule at or above the value, this verifies as 1.x did (D2). Inside an `eachLike`, 1.x's `type` rule on the array cascaded to the elements, so 1.x verified those values by type, and 2.0's `.exactExample` verifies them by equality (D2b: `eachLikeObjectsGenerators`, the `list orders` response of the generators scenario, and in the sanity file `array_of_arrays[*][2]` and the bug example's `key_for_datetime_expression`). That last value is a `today + 1 day` date, so a provider that verifies this contract has to return exactly that date.
- D3: `randomDate`, `randomTime` and `randomDateTime` always write a `format`.
- D4: `includes(combine: .or)` is the regex `.*(Jane|John).*`.
- D5: a part with a JSON body gets `Content-Type: application/json` where 1.x wrote no header.
- D6: `somethingLikeArray` is written as a plain array, so the `$.value` type rule is gone.
- D7: `objectMixed` scopes the `eachKeyLike` to its key `lookup`. 1.x replaced the key with `*`, so its rules covered every member of the object.
- D8: `headerQuerySomethingLikeInt-query` holds `42`. 1.x wrote the text `"[42]"` (a bug).
- D9: the interaction at `/animals1` of `pactContractTests-sanity.json` is renamed to `a request for animals with children, first of two`, because 2.0 rejects a reused description with the same states.
- D10, D11: the examples of `dateTimeExpression` and `randomDecimal` are masked in the comparison, as are all random and clock-based examples, but their JSON type and shape are compared. 1.x wrote "now" for `dateTimeExpression` and so does 2.0. 1.x wrote an integer example for `randomDecimal` (`842488`) and 2.0 writes digits around a decimal point (`32.1619`), which is the one type difference (D11).
- D12: none. `.exactExample` drops the matcher's regex, and a `regex` key in a generator file would be a bug.
- D13: `oneOf` escapes `-`, so `mid-day` becomes `mid\-day`.
- D14: the core writes a key that is not a plain identifier (it starts with a digit, or contains `-`, for example `3rd_level_nested`) in bracket form, `$.array_of_arrays[*][3][*]['3rd_level_nested']`. 1.x passed its own path strings, and pact_models 1.1.9 kept them as given, so it wrote `.3rd_level_nested`. The location and the matchers are the same.
- D15: the UUID example of `a request for roles with sub-roles` has 12 digits in its last group. 1.x's had 13, which its pattern `[0-9a-f]{12}` matches only as a substring; 2.0 checks the whole value since the regex check.
- Observed, not a difference: 2.0 writes fixed examples, the same for the request and the response of one interaction, where 1.x wrote random ones. The examples are masked.
- U1: `dateTime(format:example:)` has the fixed example `2020-09-13` in both versions, so it is compared and not masked.
- N1: `oneOf([1, 2])` matches the text `"1"` too, because a regex on a number matches its text. Pinned by `oneOfIntegerMatchesItsTextAsAString`.

## Deleted Objective-C tests (29)

The Objective-C API is removed in 2.0 (Swift only), so these tests have no replacement.

| 1.x file | 1.x test | Status |
|---|---|---|
| `Matchers/ObjCMatcherTests.swift` | `testObjCMatcher_InitsWith_DecimalLike` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjCMatcher_InitsWith_EachLike` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjCMatcher_InitsWith_EachLike_MinMax` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_EachKeyLike` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjCMatcher_InitsWith_EqualTo` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjCMatcher_InitsWith_IncludesLikeAll` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjCMatcher_InitsWith_IncludesLikeAny` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_InitsWith_IntegerLike` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_InitsWith_MatchNull` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_InitsWith_RegexLike` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_InitsWith_SomethingLike` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_InitsWith_OneOf` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_FromProviderState_String` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_FromProviderState_Int` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_FromProviderState_Bool` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_FromProviderState_Decimal` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_FromProviderState_Float` | deleted: Objective-C API removed |
| `Matchers/ObjCMatcherTests.swift` | `testObjcMatcher_FromProviderState_Double` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerator_InitsWith_RandomBool` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerator_InitsWith_RandomDate` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerator_InitsWith_DateTime` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_Decimal` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_Hexadecimal` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_Int` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_RandomString` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_RandomRegexString` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_RandomTime` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_RandomUUID` | deleted: Objective-C API removed |
| `ExampleGenerators/ObjCExampleGeneratorTests.swift` | `testObjCExampleGenerators_InitsWith_RandomUUIDFormat` | deleted: Objective-C API removed |

## Changed behaviour recorded while porting

- `EachLikeTests.testMatcher_EachLike_InitsWithValue`: the 1.x test read `value` as an array; 2.0 asserts the encoded array.
- `IncludesLikeTests.testInitsWith_VariadicArgument`: three OR values were three rules in 1.x and are one escaped regex `.*(Foo|Bar|Baz).*` in 2.0.
- `OneOfTests.testMatcher_OneOf_InitsWithDecimal` and `_InitsWithFloat`: the pattern escapes the dot (`100\.15`), where 1.x did not.
- `OneOfTests.testMatcher_OneOf_InitsWithFloat`: `Float` input is `Double` in 2.0.
- `MatchNullTests.testMatcher_MatchNull`: the value is JSON `null`; the 1.x sentinel is gone.
- `EachKeyLikeTests`: the argument is the whole map, written as the `values` matcher.
- `DateTimeTests.testDateTimeExampleGenerator`: the format is `yyyy-MM-dd HH:mm`, since 1.x `YYYY-MM-DD` meant week-year and day of year.
- `DecimalLikeTests.testMatcher_DecimalLike_InitsWithValue` and the `RandomDecimal` tests: the example always has a fractional part (`1234` is `1234.0`), because the Pact core's decimal rule rejects whole numbers.
- `RandomDateTests`, `RandomTimeTests`, `RandomDateTimeTests`: a `format` key is always written, with the defaults `yyyy-MM-dd`, `HH:mm:ssXXX` and `yyyy-MM-dd'T'HH:mm:ssXXX`, so the 1.x "no format key" assertions became assertions on those defaults.
- `EachKeyLikeTests`: the argument is a `[String: PactValue]`, so a non-object no longer compiles.
- `IntegrationJSON.parameter` writes scalar `value`s as strings for headers, queries and paths, and maps `.null` to no value.

## Model

The 1.x model tests that are kept and rewritten number 10: `InteractionTests` (3), `MetadataTests` (2), `PacticipantTests` (2), `PactHTTPMethodTests` (1) and `TransferProtocolTests` (2). `ToolboxTests` (3) and `PactTests` (12) are deleted. Everything new in the model port is listed after the table of 1.x tests.

| 1.x file | 1.x test | 2.0 file | 2.0 test | Status |
|---|---|---|---|---|
| `Model/InteractionTests.swift` | `testConvenienceInit_WithDescription` | `Pact/InteractionTests.swift` | `initsWithDescription` | rewritten |
| `Model/InteractionTests.swift` | `testGivenState_WithArray` | `Pact/InteractionTests.swift` | `givenWithArray` | rewritten |
| `Model/InteractionTests.swift` | `testGivenState_WithVariadicParameter` | `Pact/InteractionTests.swift` | `givenVariadic` | rewritten |
| `Model/MetadataTests.swift` | `testMetadata_SetsPactSpecificationVersion` | `Pact/RunTests.swift` | `passingRunWritesTheFile` (`metadata.pactSpecification.version`) | rewritten |
| `Model/MetadataTests.swift` | `testMetadata_SetsPactSwiftVersion` | `Pact/RunTests.swift` | `passingRunWritesTheFile` (`metadata.pactSwift.version`) | rewritten |
| `Model/PacticipantTests.swift` | `testPacticipant_ReturnsConsumerName` | `Pact/RunTests.swift` | `passingRunWritesTheFile` (consumer name) | rewritten |
| `Model/PacticipantTests.swift` | `testPacticipant_ReturnsProviderName` | `Pact/RunTests.swift` | `passingRunWritesTheFile` (provider name) | rewritten |
| `Model/PactHTTPMethodTests.swift` | `testPactHTTPMethods` | `Pact/InteractionTests.swift` | `methodRawValuesAreUpperCase` | rewritten |
| `Model/TransferProtocolTests.swift` | `testTransferProtocol` | `Pact/RunTests.swift` | `servesOverHTTPS` | rewritten |
| `Model/TransferProtocolTests.swift` | `testTransferProtocolBridge` | | | deleted: there is no `PactSwiftMockServer` to bridge to |
| `Model/ToolboxTests.swift` | `testMerge_ReturnsNil` | | | deleted: `Toolbox.merge` is gone; values are encoded to integration JSON (see "Matchers and generators") and the core merges |
| `Model/ToolboxTests.swift` | `testMerge_HandlesArguments` | | | deleted: as above |
| `Model/ToolboxTests.swift` | `testProcess_Throws_NonEncodable` | | | deleted: `PactValue` has no non-encodable case |
| `Model/PactTests.swift` | `testPact_SetsProvider` | | | deleted: the 1.x `Pact` model is gone; the pact file is read back in `RunTests` |
| `Model/PactTests.swift` | `testPact_SetsConsumer` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsMetadata` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsInteractionDescription` | | | deleted: the model encoding is replaced by the payload tests and the core round trip |
| `Model/PactTests.swift` | `testPact_SetsInteractionRequestMethod` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsInteractionRequestPath` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsInteractionRequestHeaders` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsInteractionReqeustQuery` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsProviderState` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsProviderStates` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsInteractionResponseStatusCode` | | | deleted: as above |
| `Model/PactTests.swift` | `testPact_SetsRequestBody` | | | deleted: as above |

New in the model port, with no 1.x test: payload validation, ordering and content type (`InteractionTests`, `BodyContentTypeTests`), the error mapping (`PactErrorMappingTests`), the run and the file writer (`RunTests`, `PactFileWriterTests`, `ParallelRunTests`), both test runners (`XCTestRunTests`), and the integration JSON through the real core (`CoreSmokeTests` on the `roundTrip` helper in `Support/RoundTrip.swift`). In `Tests/PactFFITests`: `RegexExampleTests` and two tests in `MockServerTests`. The fixed examples of the generators: `Values/FixedExampleTests` and `Pact/FixedExampleRunTests`.

### Changed behaviour

- `PactHTTPMethod` is `Interaction.Method`, and the raw values are upper case, as in the golden files. Being nested, it cannot clash with another module's `HTTPMethod`.
- There is no write mode: every run merges, as 1.x's default (`merge: true`) did. 1.x `merge: false` has no equivalent: delete the pact directory before the test run.
- A failing or throwing run writes nothing. In 1.x a failed test could still leave its interaction in the file.
- An object key that starts with `pact:` in a body or in provider-state parameters is rejected, because the core would read it as integration JSON.
- Only one value of a query parameter can carry a matcher or generator.
- Within one process, a different interaction that reuses a description (and provider-state names) already written to the same pact file throws. The core would keep the last one silently.
- Failures are thrown at the test's own `try await`; the library no longer calls `XCTFail`. A failure of the pact is a `PactError`; an error thrown by the test body comes back unchanged, unless the mock server had received a wrong request first (see "Errors thrown by the test body").
- The pact file is written on physical iOS devices too (1.x skipped the write there). Pass a writable `directory:` there, such as the temporary directory.
- The pact directory is required: `Pact(consumer:provider:directory:)`. `PACT_OUTPUT_DIR` is no longer read, and the 1.x defaults (`~/Documents` on macOS, `/tmp/pacts` on iOS) are gone, so the location is always the one the test names. The 1.x `MockServiceWithDirectoryPathTests` cases for the environment variable have nothing left to test.
- Within one process, an interaction without provider states and one with provider states cannot share a description in the same pact file, in either order; `run` throws, normally before it starts a mock server. The same-description check of the previous bullets also runs before the server now. New tests: `Pact/PactFileConflictTests`, `Pact/PactFileMergeTests` (how the core merges, and a 72-interaction file with shared descriptions).
- A consumer or provider name with `/` or NUL, and a `directory` that is not an absolute file URL, or that has user information, a port, a query, a fragment, or an encoded `/` or NUL in its path, throw `PactError.invalidPact` (1.x wrote into a subdirectory, or relative to the working directory). Within a process, two different consumer and provider pairs that give one pact file name in a directory (ignoring case), and a file name over 255 bytes, throw it too. New tests: `Pact/PactNameAndDirectoryTests` (including `fileURLThatTheDirectoryWouldNotKeep` and `fileURLWithoutAuthorityDoesNotRepeatCredentials`).

## Consumer suite

The 40 end-to-end tests of 1.x reconcile to 35 kept (ported or rewritten) and 5 deleted (the `Retry` tests). The 3 `PFMockServiceTests` are outside the 40: they are deleted with the Objective-C bridge. `MockServiceWithDirectoryPathTests` has one 1.x test, ported. No 1.x test covered `PACT_OUTPUT_DIR` or the default directories; their removal is the bullet on the required directory (see "Model"). The 12 1.x `AnyEncodableTests` are not mapped here.

| 1.x file | Tests | Kept (ported or rewritten) | Deleted |
|---|---|---|---|
| `MockServiceTests` | 25 | 20 | 5 (Retry) |
| `AsyncMockServiceTests` | 4 | 4 | 0 |
| `PactContractTests` | 10 | 10 | 0 |
| `MockServiceWithDirectoryPathTests` | 1 | 1 | 0 |
| **Plan's 40** | **40** | **35** | **5** |
| `PFMockServiceTests` (deleted with the Objective-C bridge) | 3 | 0 | 3 |

| 1.x file | 1.x test | 2.0 file | 2.0 test | Status |
|---|---|---|---|---|
| `Services/MockServiceTests.swift` | `testMockService_SimpleGetRequest` | `Consumer/MockServiceTests.swift` | `simpleGetRequest` | ported |
| `Services/MockServiceTests.swift` | `testMockService_SuccessfulGETRequest` | `Consumer/MockServiceTests.swift` | `successfulGETRequest` | ported |
| `Services/MockServiceTests.swift` | `testMockService_SuccessfulGETRequest_OverSSL` | `Consumer/MockServiceTests.swift` | `successfulGETRequestOverHTTPS` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Fails_WhenRequestMissing` | `Consumer/MockServiceTests.swift` | `failsWhenRequestMissing` | rewritten: thrown error instead of "Missing request" text |
| `Services/MockServiceTests.swift` | `testMockService_Fails_WhenRequestPathInvalid` | `Consumer/MockServiceTests.swift` | `failsWhenRequestPathInvalid` | rewritten: thrown error instead of reported text, as `failsWhenRequestMissing` |
| `Services/MockServiceTests.swift` | `testMockService_Fails_WhenUnexpectedQuery` | `Consumer/MockServiceTests.swift` | `failsWhenUnexpectedQuery` | rewritten: thrown error instead of reported text, as `failsWhenRequestMissing` |
| `Services/MockServiceTests.swift` | `testMockService_Fails_WhenBodyMismatch` | `Consumer/MockServiceTests.swift` | `failsWhenBodyMismatch` | rewritten: thrown error instead of reported text, as `failsWhenRequestMissing`, plus the header deviation |
| `Services/MockServiceTests.swift` | `testMockService_Fails_WhenBodyIsEmptyObject` | `Consumer/MockServiceTests.swift` | `failsWhenBodyIsEmptyObject` | rewritten: thrown error instead of reported text, as `failsWhenRequestMissing` |
| `Services/MockServiceTests.swift` | `testMockService_Fails_WhenRequestBodyMissing` | `Consumer/MockServiceTests.swift` | `failsWhenRequestBodyMissing` | rewritten: thrown error instead of reported text, as `failsWhenRequestMissing` |
| `Services/MockServiceTests.swift` | `testMockService_Fails_WithHeaderMismatch` | `Consumer/MockServiceTests.swift` | `failsWithHeaderMismatch` | rewritten: thrown error instead of reported text, as `failsWhenRequestMissing` |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_ForGetWithMatcherInRequestPath` | `Consumer/MockServiceTests.swift` | `matcherInRequestPath` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_ForPOSTRequestWithMatchersInRequestBody` | `Consumer/MockServiceTests.swift` | `matchersInPOSTBodyAndDateTimeExpression` | rewritten: 1.x compared exact text at minute precision, which is flaky at a minute boundary; now a window from the minute of the clock before the run to the minute of the clock after it, plus one hour |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_WithMatchersInRequestBody` | `Consumer/MockServiceTests.swift` | `matchersInRequestBody` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_WithMatchersInEachLike` | `Consumer/MockServiceTests.swift` | `matchersInEachLike` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_WithMatchers` | `Consumer/MockServiceTests.swift` | `responseMatchers` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_WithMatcherInHeaders` | `Consumer/MockServiceTests.swift` | `matcherInHeaders` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_WithMatchersInRequestQuery` | `Consumer/MockServiceTests.swift` | `matchersInRequestQuery` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_WithMatcherFromProviderState` | `Consumer/MockServiceTests.swift` | `matcherFromProviderState` | ported |
| `Services/MockServiceTests.swift` | `testMockService_Succeeds_WithGenerators` | `Consumer/MockServiceTests.swift` | `generators` | rewritten: the core regenerates `specificDateTime` as now (a 1.x quirk), so it is parsed in the local zone and compared with the clock within a window of 120 s before to 1 s after, instead of 1.x's comparison of the text at minute precision (which used the odd format `YYYY-MM-DD`); the shape is checked too |
| `Services/MockServiceTests.swift` | `testMockService_Writes_PactContract` | `Consumer/MockServiceTests.swift` | `writesThePactContract` | ported |
| `Services/MockServiceTests.swift` | `testRetry_ReturnsFirstSuccess_WithoutRetrying` | | | deleted: 2.0 binds port 0 and reports a start failure once, as `PactError.serverStartFailed`; the `Retry` helper is gone |
| `Services/MockServiceTests.swift` | `testRetry_RetriesUntilSuccess_WhenErrorIsWorthRetrying` | | | deleted: as `testRetry_ReturnsFirstSuccess_WithoutRetrying` |
| `Services/MockServiceTests.swift` | `testRetry_ReturnsLastFailure_WhenOutOfAttempts` | | | deleted: as `testRetry_ReturnsFirstSuccess_WithoutRetrying` |
| `Services/MockServiceTests.swift` | `testRetry_DoesNotRetry_WhenErrorIsNotWorthRetrying` | | | deleted: as `testRetry_ReturnsFirstSuccess_WithoutRetrying` |
| `Services/MockServiceTests.swift` | `testRetry_RunsOperationOnce_WhenMaxAttemptsIsLessThanOne` | | | deleted: as `testRetry_ReturnsFirstSuccess_WithoutRetrying` |
| `Services/AsyncMockServiceTests.swift` | `testMockService_SimpleGetRequest_InsideTask` | `Consumer/AsyncRunTests.swift` | `requestFromAnUnstructuredTask` | ported |
| `Services/AsyncMockServiceTests.swift` | `testMockService_SimpleGetRequest_RunAsync` | `Consumer/AsyncRunTests.swift` | `asyncBody` | ported |
| `Services/AsyncMockServiceTests.swift` | `testMockService_SimpleGetRequest_RunAsyncTimesOut` | `Consumer/AsyncRunTests.swift` | `cancelledBodyThrowsAndWritesNothing` | rewritten: 2.0 has no `timeout:` (gap G1), so cancellation stands in |
| `Services/AsyncMockServiceTests.swift` | `testMockService_SimpleGetRequest_RunAsyncThrows` | `Consumer/AsyncRunTests.swift` | `bodyErrorIsThrownAndWritesNothing` | rewritten: the body's error is rethrown unchanged instead of the `errorCapture` text |
| `Services/PactContractTests.swift` | `testBugExample` | `Consumer/PactContractTests.swift` | `bugExample` | rewritten: the tearDown check moved into the test |
| `Services/PactContractTests.swift` | `testExample_AnimalsWithChildren` | `Consumer/PactContractTests.swift` | `animalsWithChildren` | rewritten: the tearDown check moved into the test |
| `Services/PactContractTests.swift` | `testExample_AnimalsWithChildrenMultipleInteractionsInOneTest` | `Consumer/PactContractTests.swift` | `twoInteractionsInOneRun` | rewritten: the tearDown check moved into the test, and the first description is renamed |
| `Services/PactContractTests.swift` | `testExample_ArrayOnRoot` | `Consumer/PactContractTests.swift` | `eachLikeAtTheRoot` | rewritten: the tearDown check moved into the test; the UUID example has 12 digits in its last group (D15) |
| `Services/PactContractTests.swift` | `testPactContract_WritesMatchersAndGenerators` | `Consumer/PactContractTests.swift` | `writesMatchersAndGenerators` | rewritten: the tearDown check moved into the test |
| `Services/PactContractTests.swift` | `testPactContract_ArrayAsRoot` | `Consumer/PactContractTests.swift` | `explicitArrayAtTheRoot` | ported |
| `Services/PactContractTests.swift` | `testPactContract_WithMatcherInRequestBody` | `Consumer/PactContractTests.swift` | `matcherInRequestBodyAndProviderStatePath` | rewritten: the tearDown check moved into the test |
| `Services/PactContractTests.swift` | `testPactContract_WithTwoMatchersOfSameType` | `Consumer/PactContractTests.swift` | `twoMatchersOfTheSameType` | rewritten: the tearDown check moved into the test |
| `Services/PactContractTests.swift` | `testPactContract_WithEachKeyLikeMatcher` | `Consumer/PactContractTests.swift` | `nestedEachKeyLike` | rewritten: the tearDown check moved into the test, with the whole-map form |
| `Services/PactContractTests.swift` | `testPactContract_WithSimplerEachKeyLikeMatcher` | `Consumer/PactContractTests.swift` | `eachKeyLike` | rewritten: the tearDown check moved into the test, with the whole-map form |
| `Services/MockServiceWithDirectoryPathTests.swift` | `testRunAPactTest` | `Consumer/ExplicitDirectoryTests.swift` | `writesToTheGivenDirectory` | ported |
| `Services/PFMockServiceTests.swift` | `testSimpleGETRequest` | | | deleted: `PFMockService` is the Objective-C bridge, which 2.0 removes |
| `Services/PFMockServiceTests.swift` | `testSimplePOSTRequestWithTimeout` | | | deleted: `PFMockService` is the Objective-C bridge, which 2.0 removes |
| `Services/PFMockServiceTests.swift` | `testTwoRequestsInOneTest` | | | deleted: `PFMockService` is the Objective-C bridge, which 2.0 removes |

New in the consumer suite, with no 1.x test: `theContractHoldsEveryInteraction` (`Consumer/PactContractTests.swift`), which replaces the 1.x class `tearDown`. Under XCTest the library is covered by `Pact/XCTestRunTests.swift`; the consumer suite adds no XCTest file.

### Changed behaviour

- `run` has no `timeout:`. Use the test framework's limit (`.timeLimit` in Swift Testing, `executionTimeAllowance` in XCTest) or cancel the task. A cancelled body throws `CancellationError` and writes nothing.
- There is no start retry: a start failure throws `serverStartFailed` once.
- The `errorReporter:` / `ErrorCapture` injection is gone. Failures are thrown, and tests assert on `PactError.Mismatch` fields instead of message text.
- 1.x shared one `MockService` across a test class and wrote one file. In 2.0 each test calls `Pact.run`, and runs that use the same consumer, provider and directory merge into one file (always merged; for 1.x `merge: false`, delete the pact directory before the test run).
- The 1.x `PactContractTests` wrote two different interactions under "a request for animals with children" with the same state. 2.0 rejects that within one process (see "Model"), so the first interaction of the two-interaction test is renamed "..., first of two".
- A request with a body should set its `Content-Type`. Without one, `URLSession` on Apple platforms sends `application/x-www-form-urlencoded`, and the core reports `BodyTypeMismatch` instead of comparing the bodies. `failsWhenBodyMismatch` therefore sends `application/json`, where 1.x sent no header.
- 1.x `["key": EachKeyLike(x)]` is `.eachKeyLike(["key": x])`.
- The pact file is written before `run` returns.
- `DateTime` with a fixed date is still regenerated as now by the core, so `generators` compares it with the clock within a window instead of with the example.

## Deprecated completion-handler run

`Pact.run(_:timeout:testFunction:)` keeps the 1.x `run { baseURL, done in }` body through the 2.x releases. It is deprecated in favour of `run(_:body:)` and will be removed in 3.0 (never in a 2.x release; tracked in the 2.0 CHANGELOG).

| 1.x | 2.0 |
|---|---|
| `mockService.run(timeout: 5) { baseURL, done in ... }` in a sync test, wrapped in an `XCTestExpectation` | `try await pact.run(interaction, timeout: 5) { baseURL, done in ... }` in an `async throws` test; drop the expectation |
| `URL(string: "\(baseURL)/users")!` (`baseURL` was a `String`) | `baseURL.appending(path: "users")` (`baseURL` is a `URL`). `appending(path:)` percent-encodes `?`, so `"\(baseURL)/users?page=2"` becomes `baseURL.appending(path: "users").appending(queryItems: [URLQueryItem(name: "page", value: "2")])` |
| `run(verify: [a, b], ...)` | `run([a, b], ...)` or `run(a, b, ...)` |
| `run(_ file:, line:, ...)` | gone: failures are thrown at the test's `try await` |
| a missed `done()` fails the test through `XCTFail` after 10 s | throws `Pact.CompletionTimeout` after `timeout` seconds (10 by default); its `seconds` is the timeout; the mock server is stopped and removed from the Pact core |
| `mockService.run(timeout:) { baseURL in async }` | the new `run(interaction) { server in ... }`; use `server.baseURL`. It has no `timeout`. For a time limit, use Swift Testing's `.timeLimit`, or XCTest's `executionTimeAllowance` (it applies only when test timeouts are enabled) |
| `PFMockService.run` (Objective-C) | no replacement (Objective-C API dropped) |
| a sync test, so the body ran on the main thread | mark the test `@MainActor` if the body uses main-actor state; the body then runs on the main actor |
| `run(timeout:)` with any value | `timeout` must be finite and in `0 < timeout ≤ 86400`, else `PactError.invalidPact` |

New tests, with no 1.x test: `Deprecated/CompletionRunTests` (18 tests, on the non-deprecated `completionRun`) and `Deprecated/CompletionRunXCTests` (2 tests, on the public deprecated overloads).

### Changed behaviour

- The completion-handler `run` is `async`: the calling test is `async throws`, and the run waits for `done()` without blocking a thread. There is no blocking variant.
- `baseURL` is a `URL`, not a `String`.
- A missed `done()` throws `Pact.CompletionTimeout`, a throwing test function's error is rethrown unchanged, and a cancelled test throws `CancellationError`; after a wrong request each becomes the `bodyError` of `PactError.verificationFailed`. Nothing calls `XCTFail`, so the failure shows under Swift Testing too.
- Calling `done()` twice, or after the timeout, has no effect.
- `timeout` is limited to `0 < timeout ≤ 86400` seconds (1.x accepted any value). It exists on this deprecated form only.
- Under Swift Testing, check values after `run` returns rather than with `#expect` on a callback thread.

## HTTPS trust

- An `https` mock server is trusted through `MockServer.trustCredential(for:)` or `MockServer.TrustDelegate`, for `127.0.0.1` and the server's port only. The test helper `send` in `Support/HTTP.swift` uses the delegate, so `RunTests.servesOverHTTPS` and `MockServiceTests.successfulGETRequestOverHTTPS` exercise it; the test-only `LoopbackTrustDelegate` of `PactSwiftTests` is gone. `PactFFITests/MockServerTests.servesOverHTTPS` no longer reads the core's "CA certificate", which signs nothing; `RunningServer.tlsCACertificate()` and `FFIError.tlsCertificateUnavailable` (both package API) are removed. New tests: `Pact/HTTPSTrustTests` (8).
- The completion-handler `run` gives its body only a `URL`, so it cannot build a `MockServer.TrustDelegate`. With `.https`, move to the `run` whose body receives a `MockServer`, or keep a delegate of your own that trusts `127.0.0.1` on that port.
- `MockServer.TrustDelegate` does not conform to `URLSessionTaskDelegate`, so it is not a per-task delegate; that is deferred, and adding the conformance later is additive.

## Pact core executor

Calls that start, query, write or stop mock servers run on one serial executor (`PactCoreActor`, default QoS), never on the caller's thread or Swift's cooperative pool. `Pact.run` stops the mock server and removes it from the Pact core on every path before it returns or throws; the core closes the port asynchronously.

New tests, with no 1.x test: `PactFFITests/CoreExecutorTests` (4), `Pact/CoreExecutorRunTests` (2: one with 4 arguments, and `runsWaitForTheCoreWithoutHoldingThreads`), and the compile-failure fixtures `CoreCallOffTheExecutor` and `HandleOffTheExecutor`. `MockServerTests.freesServerAndHandleOnDeinit` is split into `shutdownFreesServerAndHandle` and `failedStartFreesTheHandle`. `CompletionRunTests.missingDoneTimesOut` now checks, in the core's own cleanup job, that the run stopped its server and that the core no longer knows the server or its pact handle.

## Errors thrown by the test body

`Pact.run` no longer wraps the test body's error. 1.x reported it through `XCTFail`. Before beta.1, 2.0 wrapped it in `PactError.body`, which turned `XCTSkip` and `Test.cancel()` into failures, reported a failed `#require` or `XCTUnwrap` twice, and hid the error from `#expect(throws:)`.

- When the body throws, `run` rethrows that error unchanged.
- **Mismatches win.** When the mock server had received a request that no interaction expects or that did not match (`request-not-found`, `request-mismatch`), `run` throws `PactError.verificationFailed(_:)`, whose `VerificationFailure` holds `mismatches` and `bodyError`, instead. That error carries the body's error and every mismatch, because a wrong request is the usual cause of the body's error (a 500 that the client cannot decode). In that case the mismatch wins over a skip too: `XCTSkip` and `Test.cancel()` are replaced by the `verificationFailed` failure, not reported as a skip or a cancellation (under xcodebuild, `Test.cancel()` also records "Test cancelled"); a failed `#require` or `XCTUnwrap` shows two failures, and `#expect(throws: DecodingError.self)` around the run fails.
- Expected requests that have not arrived yet (`missing-request`) do not count, so a body that skips or stops before its requests gets its own error back. The rule also depends on what the core records: it answers 500 but records no mismatch for an unexpected `OPTIONS` request (filtered as a CORS preflight) and for a header value with non-ASCII bytes, so in those cases the body's error comes back alone.
- `run`'s `throws` is untyped. Catch `PactError` for the pact's failures and the body's own types for the rest.
- The deprecated completion-handler `run` throws `Pact.CompletionTimeout` for a missed `done()`, matched by type, and a plain `CancellationError` when cancelled.

New tests, with no 1.x test: `Pact/BodyErrorTests` (Swift Testing: rethrow, `#expect(throws:)`, cancellation, `#require` issue counts, the wrong-request cases), `Pact/XCTestBodyErrorTests` (`XCTSkip` reaches XCTest unchanged), `PactErrorMappingTests.verificationFailureNamesTheBodyError`, `CompletionRunTests.timeoutAfterAWrongRequestIsVerificationFailed`. `RunTests.bodyErrorCarriesMismatchesAndWritesNothing` is now `bodyErrorAfterAWrongRequestIsVerificationFailed`, and `CompletionRunTests.throwingTestFunctionIsABodyError` is now `throwingTestFunctionErrorIsRethrown`. How each framework reports a skip, a cancel, `XCTUnwrap` and `#require` was checked on macOS 27.2 with Xcode 27.2 against this change (`swift test` and xcodebuild); a skipped or cancelled test cannot be part of the suite.

## Parallel test processes

- `.resetOnFirstWrite` is removed; every run merges. It reset the file once per process, so a run with more than one process lost interactions: it was measured under `swift test` (XCTest and Swift Testing run in separate processes), `swift test --parallel` and xcodebuild's parallel testing.
- `PactFileWriterTests`: `resetOnFirstWriteReplacesThenMerges` is deleted (the merge is covered by `mergeKeepsExistingInteractions`); `resetOnFirstWriteIntoAMissingDirectory` is `mergeIntoAMissingDirectory`; `failedFirstResetStillResets` is `aFailedWriteRecordsNothing`.
- `ParallelRunTests.twoHundredParallelRunsResetOnce` is `twoHundredParallelRunsKeepTheStaleInteraction`: merging keeps an interaction from an earlier run.
- `PactFileConflictTests.mixedStatesThrowWithResetOnFirstWrite` is deleted; `statelessAfterStatefulThrowsBeforeTheBody` covers the rule.
- `PactContractTests` writes with `.merge`. Every scenario writes into a fresh directory, so its files are unchanged.
- New: `Tests/ProcessHarness`, run by `Scripts/check-parallel-processes`: in CI with `swift test --parallel --num-workers 16` (20 writers in 17 processes, at least 2 processes writing at once), and on the Mac with xcodebuild's parallel testing on macOS (at least 2 processes) and the iOS simulator (at least 1 process: Xcode does not always start a second clone, so that leg proves the files are complete, not overlap). 5 runs per writer, over three sessions: each session's 100 interactions are all in the file, a second session keeps the first's, and deleting the directory starts the file again.
- A description reused with a different interaction is detected within one process only; across processes it is not (deferred to 2.x).

## Provider verification

The 34 1.x verifier tests reconcile to 29 kept (rewritten) and 5 deleted. 2.0 paths are relative to `Tests/PactSwiftVerifierTests/`; 1.x paths are relative to `Tests/` at tag `v1-final`. The 1.x tests asserted the command-line argument string. Their ports assert the exact `VerifierCall` each option becomes, without the Pact core, and the end-to-end tests check the core's behaviour against an in-process stub on 127.0.0.1 (a provider, a provider-state endpoint, a pact URL and a Pact Broker). The 1.x tests that used `.directories` without a provider name gain `Provider(name:)`, because the Pact core verifies a directory's pacts for one provider only.

| 1.x file | 1.x test | 2.0 file | 2.0 test | Status |
|---|---|---|---|---|
| `Model/PactBrokerTests.swift` | `testDoesNotSetPublishVerificationResults` | `PactBrokerTests.swift` | `brokerWithoutPublishing` | rewritten: broker URL and name, token, no `setPublishOptions`, no provider tags, pending 0, WIP NULL (rows 3, 7, 9, 12, 13, 15) |
| `Model/PactBrokerTests.swift` | `testSetsPublishVerificationResultsDetails` | `PactBrokerTests.swift` | `publishingSetsVersionAndTags` | rewritten: tags on `PactBroker`; `setPublishOptions` version and tags; pending 0, WIP NULL (rows 15, 16) |
| `Model/PactBrokerTests.swift` | `testUsernamePasswordAuthOption` | `PactBrokerTests.swift` | `basicAuthGoesToTheBrokerSource` | rewritten (row 8) |
| `Model/PactBrokerTests.swift` | `testPactBrokerSetsProviderTags` | `PactBrokerTests.swift` | `consumerSelectorsGoToTheBrokerSource` | rewritten: tags removed; `.branch` and `.deployed` selectors are the broker call's JSON (row 10) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithConfiguredProvider` | `OptionsPlanTests.swift` | `providerURLAndPort` | rewritten: scheme `https`, host `localhost`, port 1234; adds `Provider(name:)` (rows 1, 2) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWhenPactSourceIsDirectories` | `OptionsPlanTests.swift` | `directorySource` | rewritten: file URLs; adds `Provider(name:)` (rows 1, 5) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWhenPactsSourceIsFiles` | `OptionsPlanTests.swift` | `fileSources` | rewritten: file URLs (rows 1, 4) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWhenPactsSourceIsURLs` | `OptionsPlanTests.swift` | `urlSource` | rewritten (rows 1, 6) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithStateChangeURL` | `OptionsPlanTests.swift` | `stateChangeURL` | rewritten: also asserts teardown 0, body 1; adds `Provider(name:)` (row 23) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithLogLevel` | | | deleted: `logLevel` is removed; the core's log level is process-wide (`PACT_LOG_LEVEL`) (row 24) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithFilterProviderStates` | `OptionsPlanTests.swift` | `filterNoState` | rewritten: adds `Provider(name:)` (row 19) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithFilterStates` | `OptionsPlanTests.swift` | `filterStates` | rewritten: one call, `(?:state A)\|(?:state B)`; adds `Provider(name:)` (row 20) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithFilterDescriptions` | `OptionsPlanTests.swift` | `filterDescriptions` | rewritten: adds `Provider(name:)` (row 21) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithFilterConsumers` | `OptionsPlanTests.swift` | `filterConsumers` | rewritten: adds `Provider(name:)` (row 22) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithPactBrokerUsingToken` | `OptionsPlanTests.swift` | `brokerWithToken` | rewritten (rows 3, 7, 9) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithPactBrokerBasicAuth` | `OptionsPlanTests.swift` | `brokerWithBasicAuth` | rewritten (row 8) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsPublishingVerification` | `OptionsPlanTests.swift` | `publishing` | rewritten: tags on `PactBroker`, in both calls (rows 15, 16) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsPublishingVerificationWithoutTags` | `OptionsPlanTests.swift` | `publishingWithoutTags` | rewritten: empty tags in both calls (rows 15, 16) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsBrokerWithConsumerTags` | `OptionsPlanTests.swift` | `brokerWithConsumerSelectors` | rewritten: tags removed; exact sorted JSON of a `.branch` and a `.deployed` selector (row 10) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsBrokerWithPendingPacts` | `OptionsPlanTests.swift` | `brokerWithPendingPacts` | rewritten: `includePending` is a `Bool` (row 12) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsBrokerDefaultsNotIncludePendingPacts` | `OptionsPlanTests.swift` | `brokerDefaultsToNoPendingPacts` | rewritten: `includePending` is a `Bool` (row 12) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsBrokerDefaltsNotIncludeWIPPacts` | `OptionsPlanTests.swift` | `brokerDefaultsToNoWIPPacts` | rewritten: `includePending` is a `Bool` (rows 12, 13) |
| `Model/ProviderVerifier+OptionsTests.swift` | `testArgsBrokerIncludeWIPPacts` | `OptionsPlanTests.swift` | `brokerWithWIPPacts` | rewritten: pending 1, the day, and the provider branch WIP needs; the provider-version assertion is dropped (rows 13, 14) |
| `Model/VersionSelectorTests.swift` | `testVersionSelectorInitializes` | `ConsumerVersionSelectorTests.swift` | `defaults` | rewritten: tags removed; `.branch` through the JSON |
| `Model/VersionSelectorTests.swift` | `testVersionSelectorSetsFallbackTag` | | | deleted: tags removed; `.branch` has no fallback, because Pact Broker versions before 2.123.0 ignore `fallbackBranch` |
| `Model/VersionSelectorTests.swift` | `testVersionSelectorSetsLatest` | | | deleted: tags removed; 2.0 has no `latest` (the broker rejects a branch with `latest: false`) |
| `Model/VersionSelectorTests.swift` | `testVersionSelectorSetsConsumer` | `ConsumerVersionSelectorTests.swift` | `consumer` | rewritten: tags removed; `.branch(_:consumer:)` |
| `Model/VersionSelectorTests.swift` | `testVersionSelectorJSONString` | `ConsumerVersionSelectorTests.swift` | `jsonString` | rewritten: tags removed; exact sorted text of a `.branch` with a consumer (row 10) |
| `Model/WIPPactsTests.swift` | `testWIPPactsInitializesWithDate` | `WIPPactsTests.swift` | `sinceDateIsSentAsADay` | rewritten: the day in the broker call, with the provider branch that WIP needs (row 13) |
| `Model/WIPPactsTests.swift` | `testWIPPactsInitializesWithProviderVersion` | | | deleted: `WIPPacts` has no provider version; the core sends none when it fetches pacts (row 14) |
| `Services/ProviderVerifierTests.swift` | `testVerifyProviderReturnsSuccess` | `ProviderVerifierTests.swift` | `verifyReturnsTheReportOnSuccess` | rewritten: a real verification against the stub, not a mock verifier |
| `Services/ProviderVerifierTests.swift` | `testVerifyProviderReturnsError` | `ProviderVerifierTests.swift` | `invalidOptionsThrowBeforeTheCore` | rewritten: a thrown `invalidOptions`, not an `ErrorReporter` message |
| `Services/ProviderVerifierTests.swift` | `testVerifyingProviderTriggersCompletionBlock` | | | deleted: there is no completion block; `verify` is `async` and returning is completion |
| `Services/ProviderVerifierTests.swift` | `testVerifyingProviderFailureTriggersCompletionBlock` | `ProviderVerifierTests.swift` | `failedVerificationThrowsWithTheMismatch` | rewritten: the failure is thrown with the mismatch; the completion-block part is deleted with the block |

### Option mapping

"Plan test" asserts the `VerifierCall` value in `options.plan().calls`, without the core. "End-to-end" runs the core against the stub. The call order is fixed and asserted by `exactFilePlan` and `exactBrokerPlan`: `setProviderInfo`, the sources in the order given, `setFilterInfo` or `setConsumerFilters` (if any), `setProviderState` (if any), `setVerificationOptions`, `setPublishOptions` (if publishing), `setColouredOutput(false)`. `setProviderInfo` comes first because the core copies the provider name into a broker source when the source is added.

| # | 1.x option (command-line argument) | 2.0 FFI call and argument | Plan test | End-to-end test |
|---|---|---|---|---|
| 1 | `Provider.port` (`--port N`) | `set_provider_info` `port = N` (validated 1...65535) | `OptionsPlanTests.providerURLAndPort`, `.directorySource`, `.portFromTheURL`, `.portOnlyProvider` | every `VerificationTests` run (stub port) |
| 2 | `Provider.url` (`--hostname <absoluteString>`, which the 1.x CLI read as a host name) | `set_provider_info` `scheme` = URL scheme, `host` = `url.host(percentEncoded: false)`, `path` = URL path or NULL when empty or `/`; no URL: all three NULL (core defaults `http`, `localhost`, `/`) | `providerURLAndPort`, `providerWithoutURL` | every run (`http://127.0.0.1`) |
| 3 | `PactBroker.providerName` (`--provider-name`, broker only) | `set_provider_info` `name` = broker name; for other sources `Provider.name` or NULL | `brokerWithToken` | `verifiesADirectory` (name selects the pact) |
| 4 | `.files([String])` (`--file p`, each) becomes `.files([URL])` | `add_file_source(url.path(percentEncoded: false))`, one call per file, in order. User information, a port, a query or fragment, and an encoded `/` or NUL are rejected, not dropped. The URL rules are tested by `ruleSourcesAreAbsoluteFileURLs` and `fileURLsThatAreAccepted` | `fileSources` | `ProviderVerifierTests.verifyReturnsTheReportOnSuccess` |
| 5 | `.directories([String])` (`--dir d`) becomes `.directories([URL])` | `add_directory_source(url.path(percentEncoded: false))`, one call per directory, in order. The URL rules are tested as for row 4 | `directorySource` | `verifiesADirectory`, `emptyDirectoryFails`, `wrongProviderNameFails` |
| 6 | `.urls` (`--url u`) | `url_source(u.absoluteString, NULL, NULL, NULL)` | `urlSource` | `verifiesAPactFromAURL` |
| 7 | broker URL (`--broker-url`) | `broker_source_with_selectors` `url` = `url.absoluteString`; this variant is used for every broker source. The core GETs `/`, GETs the pacts-for-verification link, then POSTs to it | `brokerWithToken` | `BrokerRequestTests` (both) |
| 8 | `.auth(SimpleAuth)` (`--user`, `--password`) | `username`, `password`; `token` NULL | `brokerWithBasicAuth` | `brokerSendsBasicAuth` (`Authorization: Basic …`) |
| 9 | `.token(APIToken)` (`--token`) | `token`; `username`, `password` NULL | `brokerWithToken` | `brokerSendsTokenSelectorsPendingAndWIP` (`Authorization: Bearer …`) |
| 10 | `consumerTags: [VersionSelector]` (`--consumer-version-selectors <json>`, each) becomes `consumerVersionSelectors: [PactBroker.ConsumerVersionSelector]` | `consumer_version_selectors` = one JSON object per selector, `JSONEncoder` with `.sortedKeys` and `.withoutEscapingSlashes`, nil fields omitted. Tags removed: 1.x tag selectors have no 2.0 form | `brokerWithConsumerSelectors`, `ConsumerVersionSelectorTests.*` | `brokerSendsTokenSelectorsPendingAndWIP` (body `consumerVersionSelectors`), `everySelectorKindReachesTheBroker` |
| 11 | none | `consumer_version_tags` always empty | `exactBrokerPlan` | none |
| 12 | `includePending: true` (`--enable-pending true`); now `Bool`, default `false` | `enable_pending` 1; false: 0 | `brokerWithPendingPacts`, `brokerDefaultsToNoPendingPacts` | `brokerSendsBasicAuth` (`includePendingStatus` false) |
| 13 | `includeWIP` (`--enable-pending true`, `--include-wip-pacts-since YYYY-MM-dd`) | `enable_pending` 1 and `include_wip_pacts_since` = `yyyy-MM-dd` of the date in the current time zone (1.x's `YYYY` was the week-based year: fixed). Needs a provider branch or provider tags (`ruleWIPNeedsAProviderBranchOrTags`) | `brokerWithWIPPacts`, `WIPPactsTests.sinceDateIsSentAsADay`, `wipDayUsesTheCalendarYear`, `ruleWIPNeedsAProviderBranchOrTags` | `brokerSendsTokenSelectorsPendingAndWIP` (`includePendingStatus` true, `includeWipPactsSince`) |
| 14 | `WIPPacts.providerVersion` (`--provider-version`, when not publishing) | none: the core sends no provider version when it fetches pacts. Removed. | (1.x test deleted) | none |
| 15 | `publishResults` (`--publish`, `--provider-version v`) | `set_publish_options(v, build_url, PactBroker.providerTags, PactBroker.providerBranch)`. The core publishes with these values (`publishUsesThePublishOptionsBranchAndTags`) | `publishing`, `publishingWithoutTags` | `publishUsesThePublishOptionsBranchAndTags`, `publishesTheProviderBranchAndTags` |
| 16 | `PactBroker.providerTags` (was `VerificationResults.providerTags`; `--provider-tags a,b`), in a deprecated initialiser, removed in 3.0 | `provider_tags` = [a, b] of both `broker_source_with_selectors` and `set_publish_options`, with or without publishing | `publishing` | `brokerSendsTokenSelectorsPendingAndWIP` (`providerVersionTags`) |
| 17 | new: `PactBroker.providerBranch` | `provider_branch` of both `broker_source_with_selectors` and `set_publish_options`. The fetch uses the source's value and the publish uses the publish options' value | `providerBranchWithoutPublishing`, `publishingWithBranchAndBuildURL` | `providerBranchIsSentWithoutPublishing`, `publishUsesThePublishOptionsBranchAndTags`, `brokerSendsTokenSelectorsPendingAndWIP` (`providerVersionBranch`) |
| 18 | new: `VerificationResults.buildURL` | `set_publish_options` `build_url` = `absoluteString` | `publishingWithBranchAndBuildURL` | none |
| 19 | `.noState` (`--filter-no-state true`) | `set_filter_info(NULL, NULL, 1)` | `filterNoState` | none |
| 20 | `.states(s)` (`--filter-state x`, each) | `set_filter_info(NULL, state, 0)`; one value as given, several as `(?:a)\|(?:b)` | `filterStates`, `filterOneStateIsPassedAsGiven` | `filtersByState`, `filtersByStateAlternation` |
| 21 | `.descriptions(d)` (`--filter-description x`, each) | `set_filter_info(description, NULL, 0)`, joined the same way | `filterDescriptions` | `filtersByDescriptions` |
| 22 | `.consumers(c)` (`--filter-consumer x`, each) | `set_consumer_filters([c…])` | `filterConsumers` | `filtersByConsumer` |
| 23 | `stateChangeURL` (`--state-change-url u`; CLI defaults: body, no teardown) | `set_provider_state(u.absoluteString, teardown 0, body 1)` | `stateChangeURL` | `postsProviderStateChanges` |
| 24 | `logLevel` (`--loglevel l`) | none: the core's log level is process-wide, from `PACT_LOG_LEVEL`. Removed. | (1.x test deleted) | none |
| 25 | none (CLI default 5000 ms) | `set_verification_options(0, ms)`; `requestTimeout` default `.seconds(5)`. Also bounds the state-change requests | `requestTimeoutDefaultsToFiveSeconds`, `requestTimeoutIsInMilliseconds` | `slowProviderFailsAtTheRequestTimeout` |
| 26 | none | `set_coloured_output(0)`, and `pactffi_verifier_output(handle, 1)` | `exactFilePlan` | `VerifierExecutorTests.outputHasNoEscapeCodes`, `statusMismatchHasNoEscapeCodes` |
| 27 | none | `set_no_pacts_is_error` not called. For brokers, the core's default already makes "no pacts" an error. For directories and files the core passes a run with no pacts whatever the flag says; PactSwift fails a run that verified no interaction | none | `emptyDirectoryFails`, `wrongProviderNameFails`, `filterThatSelectsNothingFails`; brokers: `BrokerRequestTests` |
| 28 | none | `pactffi_verifier_new_for_application("PactSwift", PactSwiftVersion.current)` | not asserted (no observable effect without publishing) | none |
| 29 | none | Not called: `add_custom_header`, `set_follow_redirects`, `add_provider_transport`, `broker_source`, `pactffi_verifier_logs*` | `exactFilePlan`, `exactBrokerPlan` (no such call) | none |

### New tests with no 1.x test

- `OptionsPlanTests`: `exactFilePlan`, `exactBrokerPlan`, `providerWithoutURL`, `providerURLWithABasePath`, `filterOneStateIsPassedAsGiven`, `publishingWithBranchAndBuildURL`, `providerBranchWithoutPublishing`, `wipDayUsesTheCalendarYear`, `requestTimeoutDefaultsToFiveSeconds`, `requestTimeoutIsInMilliseconds`, one test for each validation rule (`rulePortZero`, `ruleURLPortIsInRange`, `ruleSchemeIsHTTP`, `ruleHostQueryAndFragment`, `ruleURLPortMatchesThePort`, `ruleDirectoryNeedsAProviderName`, `ruleBrokerProviderName`, `ruleSourcesAreNotEmpty`, `ruleSourcesAreAbsoluteFileURLs`, `theSchemeMessageDoesNotRepeatCredentials`, `fileURLsThatAreAccepted`, `ruleFilterValuesAreNotEmpty`, `ruleProviderVersionIsNotEmpty`, `ruleSelectorValuesAreNotBlank`, `ruleMatchingBranchNeedsTheProviderBranch`, `ruleWIPNeedsAProviderBranchOrTags`, `ruleRequestTimeoutIsAtLeastOneMillisecond`) and `emptyValuesTheCoreWouldDropAreRejected`.
- `ConsumerVersionSelectorTests`: `everySelectorEncodes`, `selectorsKeepTheirOrder`, `slashesAreNotEscaped`, `quotesAndBackslashesAreEscaped`, `equalityFollowsTheSelector`. The 1.x-only `VersionSelectorTests.encodingMatchesOneX` is removed: there is nothing left to compare.
- `VerificationReportTests`: decoding of five reports recorded from the Pact core (a passing run, a status mismatch, a body mismatch, a broker without pacts, a run that verified nothing), the fallbacks when the JSON is missing, malformed or undecodable, and the text of every `VerificationError`.
- `VerificationTests`: `bodyMismatchNamesThePath`, `statusMismatchHasNoEscapeCodes`, `verifiesADirectory`, `verifiesAPactFromAURL`, `missingPactFileIsListed`, `emptyDirectoryFails`, `wrongProviderNameFails`, `filterThatSelectsNothingFails`, `invalidStateRegexVerifiesNothing`, `postsProviderStateChanges`, `filtersByState`, `filtersByStateAlternation`, `filtersByDescriptions`, `filtersByConsumer`.
- `BrokerRequestTests`: `brokerSendsTokenSelectorsPendingAndWIP`, `brokerSendsBasicAuth`, `everySelectorKindReachesTheBroker`, `providerBranchIsSentWithoutPublishing`, `publishUsesThePublishOptionsBranchAndTags`, `aFilteredVerificationPublishesNothing`, `aFilterThatKeepsEveryInteractionStillPublishes`.
- `ThreadingTests`: `mockServersRunDuringAVerification`, `parallelVerificationsAllPass`, `cancelledBeforeStartThrowsCancellationError`, `slowProviderFailsAtTheRequestTimeout`.
- `PactFFITests/VerifierExecutorTests`: `nulInAFileSourceIsRejected`, `tooManyConsumerFiltersAreRejected`, `missingPactFileFails`, `emptyArraysAreAccepted`, `outputHasNoEscapeCodes`; and the compile-failure fixture `VerifierExecuteOffTheExecutor`.
- The client package: `VerifierBrokerOptions.swift` (compile-only) and the compile-failure fixtures `ConsumerVersionSelectorInit` and `ConsumerVersionSelectorCodable`. The broker check (`Scripts/broker-check`, manual, with Docker): `BrokerRoundTripTests.migratedConsumerIsSelected`.

The failure path is a thrown error, so no XCTest file is added; `Pact/XCTestRunTests.swift` already shows that a thrown error fails a test under XCTest.

### Changed behaviour

- Provider verification is a separate product: depend on `PactSwiftVerifier` and `import PactSwiftVerifier`.
- `verify(options:)` is `async throws` (a `VerificationError`, or `CancellationError` for a task cancelled before the run) and returns a `VerificationReport`. The `file:`, `line:` and `completionBlock:` parameters and the `Result<Bool, VerificationError>` return are gone; the library never calls `XCTFail`.
- `VerificationError.error(String)` is replaced by `invalidOptions`, `verificationFailed(VerificationReport)`, and `coreFailure`.
- A verification that verifies no interaction fails: an empty directory, a directory with no pact for `Provider(name:)`, a filter that selects nothing, or a pact with no interactions throws `verificationFailed`. The Pact core alone would pass such a run. 1.x directory sources never passed `--provider-name`, so the 1.x command line looked only for the pacts of a provider named `provider`; 2.0 requires the name and fails a run that verified nothing.
- A run in which the Pact core catches a panic throws `coreFailure` with the core's message, not `verificationFailed`. A filter that is not a valid regular expression is not such a run: core 0.5.14 accepts it, matches no interaction and returns 0, so the run fails as one that verified nothing (`verificationFailed` with an empty report).
- The Pact core prints the verifier's text to standard output during a run, in addition to the report's `output`.
- `Options(logLevel:)` and `Options.LogLevel` are removed: set `PACT_LOG_LEVEL` for the process.
- `Options(requestTimeout:)` is new (default 5 s, the 1.x command-line default).
- `Provider(name:url:port:)`: `name` is new. A `.directories` source needs it, because the core verifies only that provider's pacts. `url` is split into scheme, host and base path (1.x passed the whole URL as a host name, which the command line did not accept as such). A URL with a query or a fragment is rejected. (Since 2.0.0-beta.1 the port is the URL's port, and `Provider(name:url:port:)` takes `port: UInt16?`; see MIGRATION.md, "From 2.0.0-beta.1".)
- `PactBroker.Either<SimpleAuth, APIToken>` is `PactBroker.Authentication`; the cases `.auth` and `.token` are unchanged. Since 2.0.0-beta.1 `auth:` is optional and defaults to nil for a broker without authentication (see MIGRATION.md, "From 2.0.0-beta.1").
- The provider tags are deprecated: `PactBroker(…, providerTags:, …)` is a separate initialiser that warns and will be removed in 3.0 (never in a 2.x release; tracked in the 2.0 CHANGELOG, as for the completion-handler `run`). New test: `PactBrokerProviderTagsTests.deprecatedInitialiserForwardsEveryArgument` (client package).
- Consumer versions are selected by branch or environment with `PactBroker.ConsumerVersionSelector`; tag selectors are removed. The provider's branch and tags are on `PactBroker` and sent with or without publishing; `matchingBranch` and WIP pacts need them.
- `WIPPacts(since:providerVersion:)` is `PactBroker.WIPPacts(since:)`. The WIP day is the calendar year (`yyyy-MM-dd`); 1.x used the week-based year, which gave the wrong year in the last days of December.
- Every broker source uses the core's pacts-for-verification request (with selectors when given). Without selectors, the broker applies its own default selection.
- Publishing with an empty provider version throws; 1.x skipped publishing silently.
- A pact whose interactions were not all verified gets no published result and no provider branch or tag PUT (Pact core 0.5.14: a `.noState`, `.states` or `.descriptions` filter that leaves an interaction out). The core writes a warning into the output. `.consumers` and a filter that keeps every interaction still publish. Pact core 0.5.13 published such a run's result as if it had verified the whole pact. Tests: `aFilteredVerificationPublishesNothing`, `aFilterThatKeepsEveryInteractionStillPublishes`.
- Several `.states` or `.descriptions` values are one regular-expression alternation (`(?:a)|(?:b)`): an interaction is verified when any of them matches. Each value matches anywhere in the text, as on the 1.x command line.
- Pact files and directories are absolute file URLs.
- Options are validated before the core runs: see the reasons in the DocC of `Options`. New rejections include an empty provider name, provider tag or provider branch, which the core would drop or rewrite silently, and an IPv6 provider host.

## Public API before beta.1

The public API was fixed before beta.1; from 2.0.0 on, `Scripts/check-api-breaks` compares each release with it.

- `PactError`, `PactError.Mismatch.Kind`, `Pact.Transport`, `Interaction.Method`, `PactValue.UUIDFormat` and `PactValue.GeneratorVerification` are `@nonexhaustive`. A test that switches over one of them adds `@unknown default:`. Inside PactSwift's own package the attribute has no effect, so `Tests/ClientPackage/CompileFailures` checks it from another package (`Scripts/check-compile-failures`), and `Tests/ClientPackage/Tests/UserClientTests/PublicEnumSwitches.swift` shows the switches a client writes. The same goes for PactSwiftVerifier's `ProviderVerifier.VerificationError`, `ProviderVerifier.Options.PactsSource`, `ProviderVerifier.Options.FilterPacts` and `PactBroker.Authentication` (`VerifierEnumSwitches.swift`), so the client package's tests also depend on the `PactSwiftVerifier` product.
- `run` has no `isolation:` parameter, and its body is labelled `body:` (the completion-handler `run` has no `isolation:` either). New tests: `Pact/RunIsolationTests` (actor callers of both overloads, and `@MainActor` and nonisolated callers of the array overload; `RunTests.mainActorBody` and `nonSendableCapture` cover the variadic overload there), compile-only callers in the client package (`RunIsolationCallers.swift`, from the main actor and an actor, without PactSwift's upcoming-feature flags), `CompletionRunTests.actorTestFunctionRunsOnTheActor`, and compile pins for the public completion overloads from an actor and the main actor.
- `Matcher` and `Generator` are internal; `includes(_:combine:generate:)` takes `PactValue.Combine`.
- `Pact.init` has no write-mode parameter; `PactFileWriter` is internal and `WriteMode` is gone. The pact-file conflict rules are documented on `Pact`. The package-level `RunningServer.writePact` in PactFFI has no `overwrite:` parameter either: it always merges, and every caller that passed `overwrite: true` writes into a fresh directory: the PactFFI tests (`CStringTests`, `MockServerTests`), `Tests/CompileFailures/CoreCallOffTheExecutor.swift`, and the PactSwiftTests helpers `seedPact` (`Support/HTTP.swift`), `coreExchange` (`Support/CoreRoundTrip.swift`), `Golden.readExamples` and the `writeFile` helper in `HeaderQueryValueTests`.
