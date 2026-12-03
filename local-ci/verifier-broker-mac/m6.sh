          xcodebuild build -scheme PactSwift -configuration Release -destination 'generic/platform=iOS Simulator' \
            ARCHS=arm64 SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet

