          xcodebuild build-for-testing -scheme PactSwift-Package -destination "id=$UDID" \
            SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet

