# Shared by Scripts/generate-third-party-notices and notice.jq.
def clean: gsub("\r"; "") | sub("^\\s*\n"; "") | sub("\\s+$"; "");
