# Input (jq -s): the cargo-about JSON of the macOS target, the JSON of the iOS targets, and one
# object built by the generator: {header, files, synth, linked, buildlinked, lua, std}.
include "lib";

def key: "\(.name) \(.version)";
def rule: "--------------------------------------------------------------------------------";
.[-1] as $extra | .[:-1] as $docs
| ($extra.linked) as $linked
| ($extra.buildlinked) as $bl
| ($docs | map(.licenses[] | .id as $id | .used_by[].crate | {k: key, id: $id})
    | group_by(.k) | map({key: .[0].k, value: (map(.id) | unique | join(", "))}) | from_entries) as $ids
| ($docs | map(.crates[].package | {k: key, name, version, authors,
    license: (.license | gsub("\\s+"; " "))}) | unique_by(.k) | sort_by(.name, .version)) as $crates
| ($docs | map(.licenses[] | select(.source_path != null)) | group_by([.id, (.text | clean)])
    | map({id: .[0].id, name: .[0].name, text: (.[0].text | clean),
           users: ([.[].used_by[].crate | key] | unique)})
    | sort_by(.id, .users[0])) as $texts
| def marker($c):
    if ($linked | index($c.k)) != null then ""
    elif $bl[$c.name] != null then " (build dependency; its \($bl[$c.name]) is linked)"
    else " (compile time only: build script or proc macro)" end;
  def authors($c): if ($c.authors | length) == 0 then "none listed" else ($c.authors | join(", ")) end;
  [ ($extra.header | clean), "",
    rule, "Crates (\($crates | length))", rule, "",
    ($crates[] | "\(.k): \(.license) (used under \($ids[.k])); authors: \(authors(.))\(marker(.))"), "",
    ($texts[] | rule, "\(.name) (\(.id))", "Used by: \(.users | join(", "))", rule, "", .text, ""),
    # One section per crate that has files of its own: a crate whose text cargo-about synthesised,
    # or a crate with extra files. (ring is "Apache-2.0 AND ISC": its section title lists every id.)
    ($extra.files | to_entries | sort_by(.key)[] | . as $e
      | (if ($extra.synth | index($e.key)) != null
         then "\($e.key) (\($ids[$e.key])): licence files"
         else "\($e.key): additional licence files" end) as $title
      | rule, $title, rule, "",
        ($e.value[] | "== \(.label)", "", (.text | clean), "")),
    rule, "Lua \($extra.luaversion) (compiled by lua-src, linked into every slice)", rule, "", ($extra.lua | clean), "",
    ($extra.std | clean) ]
| join("\n")
