# Proposal: command vocabulary, version 1

Status: RULED 2026-12-01: the owner accepted every recommendation (CV-1 to CV-13, CV-17). The ruled definition is
`vocabulary/v1.md`; this proposal is kept for the reasoning and the alternatives. One rule was added while applying the
rulings: an optional text key written empty means the same as absent (`vocabulary/v1.md` rule 2.7), because a Silica
program cannot write a key on some commands of a tag and not on others. The owner confirmed it, and the note on images in
Silica (`vocabulary/v1.md` section 6), the same day.

Original status: PROPOSAL, 2026-12-01. It turns requirement section 6 (and 7 to 10) into an exact
definition: every command's tag, its keys, their types and bounds, and what the viewer does with each kind of fault.
Where requirements do not settle a point, the text gives a recommendation and a question numbered CV-n (section 9).
When the questions are ruled, the definition moves to `vocabulary/v1.md` (requirement 6.4), the provisional
`testnet/data/vocab.py` is brought into line with it, and the conformance set (requirement 14.1) is finished from
section 8.

Starting point: vocabulary v0 in `testnet/data/vocab.py` and the replies in `testnet/data/gen.py`. Section 10 lists where
v0 differs from this proposal.

## 1. Terms

- **Reply**: the term a bridge returns for a request for commands: a proper list of commands.
- **Part reply**: the term returned for an image part request (section 6). It is one binary, not a list of commands.
- **Command**: a 2-tuple `{Tag, Map}`. `Tag` is an atom from this document. `Map` has atom keys.
- **Text**: a binary holding UTF-8. Everything an author supplies is text: words, region names, field names, addresses.
- **Request**: a map `#{name => Text, args => [Text]}`, with an optional `into => Text` (CV-5).
- **Render**: what one tab shows for one address: the first reply and every reply to requests it caused.
- **Root region**: the region named `main`. It exists, empty, at the start of every render. No command may make or remove it.

## 2. Data rules (every reply)

1. A reply is decoded with bounds applied during decoding (requirement 6.1.1). Only these ETF terms may appear: lists
   (proper only), maps, tuples, binaries, small and big integers within signed 64 bits, and atoms. Anything else
   (pids, ports, references, funs, floats, improper lists, bit strings that are not whole bytes) refuses the reply.
2. Atoms may appear only as command tags, run and field tags, map keys, and the values `true` and `false`. An atom
   anywhere else refuses the command it is in (CV-9).
3. A map key not defined for its command is ignored (requirement 6.2: a new optional key must not break an old
   reader). Its value must still be data under rule 1 and counts toward the limits.
4. A text value must be valid UTF-8 and at most the text limit (64 KB, section 11). Invalid UTF-8 refuses the command.
   Over the limit refuses the reply (the v0 case `text_too_long`).
5. A reader must not depend on the order of keys in a map.
6. Names (CV-17): a region name, a field name, a choice value and a request name are 1 to 64 bytes. A request name
   uses only `a-z`, `0-9` and `_`, the same as the `name` of an address (requirement 3.4).
7. The size of a reply is bounded by the frame (131072 bytes), so lists inside a command (runs, items, rows, options)
   need no count limit of their own. Section 11's limits apply as well: commands in one reply (fallback commands
   count), region nesting depth, text length.

## 3. Verdicts

The viewer reaches one of these for each reply. The conformance set records the verdict it expects.

| Verdict | What the viewer does |
| --- | --- |
| `accept` | Carries out every command in order. |
| `use_fallback` | An unknown display command had a fallback; the fallback's commands are carried out in its place. The rest is carried out. |
| `skip_with_note` | An unknown display command had no fallback; it is skipped and a visible note ("something was left out") is put where it would have gone. The rest is carried out. |
| `refuse_command` | One known command is not carried out; a visible note saying why is put in its region. The rest is carried out. |
| `refuse_reply` | Nothing in the reply is carried out. The region that was waiting shows "could not be fetched", or for a reply refused for a newer version, "this page needs a newer viewer" (requirement 6.1.3). |

A reply is checked whole before anything is carried out (requirement 6.1). Checking that depends on state (does
region `x` exist? is it inside the region this reply may touch?) is done against the display as it would be after the
earlier commands of the same reply.

What refuses the reply:

- not a proper list; an element that is not a 2-tuple of an atom and a map (`not_a_list`, `untagged_command`);
- a non-data term (`pid_in_reply`);
- a limit of section 11 passed (`too_many_commands`, `too_deep`, `text_too_long`);
- the first command is not `vocabulary`, or its version is newer than the viewer's (CV-1; `no_version`, `newer_version`);
- an unknown action command (CV-2; `unknown_action`);
- a reply tied to a region that names a region outside it (CV-10).

Any other fault in a known command refuses that command only (CV-9).

## 4. Telling display from action (CV-2)

An unknown command whose map has the key `into` is an unknown **display** command: it is skipped with a note, or its
`fallback` is used. Any other unknown command is an unknown **action** command and refuses the reply. Every
display command in this version has `into`, and no action command has it except `fetch` and `refresh`, which are known.
A future action command must not use the key `into`.

`fallback` (on an unknown display command only): a list of known display commands, each with the same `into` as the
command it replaces. No fallback may hold an unknown command or a fallback of its own. A fallback that breaks these
rules is treated as no fallback.

## 5. The commands

Types: `text`, `name` (text with rule 2.6), `int`, `bool` (`true` or `false`), `runs` (section 5.3), `request`.
"Region" means a region that exists at that point in the reply. Every key is required unless marked optional.

### 5.1 About the render

| Tag | Keys | Meaning |
| --- | --- | --- |
| `vocabulary` | `version`: int ≥ 1 | Must be the first command of every reply (CV-1). Version 1 is this document. A lower version than the viewer's is read by the viewer's rules for that version. |
| `title` | `text`: text | The tab's title. Allowed only in the first reply of a render; in a reply tied to a region it is refused. |
| `language` | `tag`: text, a BCP 47 language tag | The language of the render, or of the region when in a reply tied to a region. See CV-8 for a render that states none. |
| `keep` | `seconds`: int, 0 to 86400 | How long this reply may be kept (requirement 12.1). Absent means 0: not kept. Over 86400 is treated as 86400 (CV-13). |

### 5.2 Regions

| Tag | Keys | Meaning |
| --- | --- | --- |
| `region` | `into`: name of a region; `name`: name | Makes an empty region named `name` as the last thing in `into`. A name already used in the render refuses the command. |
| `clear` | `region`: name | Empties the region and keeps it. Stops any refresh set on it or inside it. |
| `remove` | `region`: name | Removes the region and everything inside it, and their refreshes. `main` cannot be removed. |

Replacing a region's content (requirement 6.5) is how a reply to a request tied to that region is applied (CV-3): the
viewer empties the region when it accepts the reply and then carries out the reply's commands. There is no `replace`
command.

`region`, `clear` and `remove` are display commands for checking (`region` has `into`); `clear` and `remove` are
known, so the display/action rule of section 4 does not apply to them.

### 5.3 Runs (inline text)

A `runs` value is a non-empty list of runs:

| Run | Form |
| --- | --- |
| plain | `{plain, Text}` |
| emphasis | `{emph, Text}` |
| strong emphasis | `{strong, Text}` |
| code | `{code, Text}` |
| link | `{link, #{text => Text, to => Address}}` |

Runs do not nest. An unknown run tag refuses the command that holds it. `to` follows the link rules of section 5.6.

### 5.4 Content

All add to the end of the region named by `into`.

| Tag | Keys | Meaning |
| --- | --- | --- |
| `heading` | `into`; `level`: int 1 to 6; `text`: text | A heading. |
| `paragraph` | `into`; `runs` | A paragraph. |
| `list` | `into`; `items`: non-empty list of runs; `ordered`: bool, optional, default `false` | A list, one item per element. Lists do not nest in version 1. |
| `quotation` | `into`; `runs`; `cite`: text, optional | A quotation and, if given, its source. |
| `preformatted` | `into`; `text`: text | Text shown as given, in a fixed-width face, line breaks kept. |
| `rule` | `into` | A rule between parts. |
| `link_block` | `into`; `text`: text; `to`: address | A link on its own line. |
| `table` | `into`; `caption`: text, not empty; `columns`: non-empty list of text; `rows`: list of rows, each a list of text with as many cells as `columns` | A table (level 3). Cells are plain text (CV-4). A row of the wrong length refuses the command. |
| `image` | see section 6 | An image (level 2). |

### 5.5 Things the person acts on

| Tag | Keys | Meaning |
| --- | --- | --- |
| `button` | `into`; `label`: text, not empty; `request` | A button. Pressing it sends `request` (CV-5). |
| `form` | `into`; `fields`: non-empty list of fields; `submit`: request; `label`: text, not empty | A form with a submit button labelled `label`. |

Fields:

| Field | Form |
| --- | --- |
| text | `{text, #{name => Name, label => Text, value => Text}}`; `value` optional, default empty. One line. |
| choice | `{choice, #{name => Name, label => Text, options => [#{value => Name, label => Text}], value => Name}}`; `options` non-empty, values distinct; `value` optional, and if given must be one of the option values. |
| tick | `{tick, #{name => Name, label => Text, value => Bool}}`; `value` optional, default `false`. |

Field names are distinct within one form. A field with an empty label refuses the command (CV-8). On submit the
viewer sends `submit` with its own `args` followed by each field's name and value in the order of the form; a tick box
is `<<"true">>` or `<<"false">>`, an unchosen choice is empty (requirement 5.6).

### 5.6 Links and addresses (CV-6)

An address in `to` is a full `tempus://host[:port]/name?arguments` address (requirement 3.2). There is no relative form
in version 1. Any other scheme refuses the command (`link_not_tempus`). When the person follows a link:

- to a host of the same network: it is followed as if the person typed it, starting a new render in the tab;
- to a host of another added network: it is treated as an outside link (requirement 5.3, the mark query of 5.11);
- to a host of no added network: the message of requirement 4.1.

### 5.7 Action commands

| Tag | Keys | Meaning |
| --- | --- | --- |
| `fetch` | `into`: name of a region; `request` | Sends `request` automatically; its reply is applied to `into` (CV-3). `into` shows "loading" until the reply arrives. The request must be look-only (requirement 5.4) and counts against the automatic requests for one render (20, section 11); a `fetch` beyond that is refused. A `request` key `into` inside a `fetch` is ignored. |
| `refresh` | `into`: name of a region; `every_s`: int ≥ 1; `request` | Sends `request` for `into` again every `every_s` seconds, applying each reply to `into`, while the region exists. Below the minimum interval (5 s) it is raised to the minimum (CV-12). A later `refresh` on the same region replaces the earlier one. Not sent while a field inside the region has been edited (requirement 9.3). Setting one counts once against the automatic requests for the render. |

`goto` (an automatic move to another address) is not in this proposal (CV-7).

Look-only: whether a name is look-only is the bridge's answer to the mark query (OI-3), not anything in the reply.
How the viewer holds those answers (for example, once per name per network while the app is open) is outside the
vocabulary, but `fetch` and `refresh` cannot be carried out until it is settled.

## 6. Images (CV-11)

`image`: `into`; `alt`: text, not empty (CV-8); `width`, `height`: int 1 to 16384, the size in points the viewer lays
out before the image arrives; and exactly one of:

- `data`: binary, the whole image in the reply (it fits, since the reply fits one frame);
- `source`: a request, and `size`: int ≥ 1, the image's whole length in bytes.

With `source`, the viewer sends `source` once for each part, with its `args` followed by the offset and the length as
decimal text, in order, one or two at a time (requirement 8.4), each part at most the part size (131000 bytes). Each part
reply must be one binary of exactly the length asked for (the last may be shorter only if `size` says so). A part reply
that is not a binary, or is the wrong length, fails the image: it shows "could not be fetched". If `size` would take
the render over the total image cap (5 MB), the viewer shows "too large" and fetches nothing. The `source` request must be
look-only and its parts are automatic requests; they do not count against the 20 for the render, since the cap and the
part size bound them.

Formats: PNG and JPEG only, recognised by their first bytes. Anything else, or bytes that do not decode, shows "could
not be shown" with `alt`. A decoded image is scaled to fit `width` by `height`.

## 7. Requests tied to a region (CV-3, CV-10)

A reply to `fetch`, `refresh`, or a button or form whose request has `into`, is tied to that region R.

1. When it is accepted, R is emptied, then its commands are carried out.
2. Every `into` and `region` key in it must name R or a region inside R (including ones it makes). Any other name
   refuses the reply.
3. `title` is refused in it; `language` applies to R.
4. When two replies are due for one region, the reply to the latest request wins; an earlier one arriving later is
   dropped (requirement 7.5).

## 8. Conformance cases to add

Beyond the 20 in `testnet/data/out/cases`, once the questions are ruled:

- `version_not_first`: `vocabulary` second: refuse reply.
- `unknown_key_ignored`: a `heading` with an extra key: accept.
- `bad_utf8`: a paragraph with invalid UTF-8: refuse command.
- `missing_key`: a `heading` with no `level`: refuse command.
- `level_out_of_range`: `level => 7`: refuse command.
- `atom_as_text`: `text => hello` (an atom): refuse command.
- `duplicate_region`: two `region` commands with one name: refuse command (the second).
- `remove_main`: refuse command.
- `region_reply_outside`: a reply tied to `status` writes into `main`: refuse reply.
- `title_in_region_reply`: refuse command.
- `fallback_wrong_region`: a fallback whose command has another `into`: skip with note.
- `fallback_nested_unknown`: skip with note.
- `table_row_length`: a row with one cell too many: refuse command.
- `choice_value_not_an_option`: refuse command.
- `duplicate_field_name`: refuse command.
- `image_data_and_source`: both: refuse command.
- `image_too_large`: `size` over the cap: accept, shows "too large".
- `refresh_below_minimum`: `every_s => 1`: accept, refreshed every 5 s.
- `fetch_over_limit`: 21 `fetch` commands: the 21st refused.
- `improper_list`, `float_in_reply`: refuse reply.
- `link_relative`: `to => <<"/home">>`: refuse command.

Each part of the vocabulary that changes a verdict gets a case at its limit and one past it, as the v0 cases do.

## 9. Questions for the owner

- **CV-1. Where does `vocabulary` go?** Recommended: first command of every command reply, region replies included.
  Alternative: anywhere in the reply. First makes the version known before anything else is read.
- **CV-2. How is an unknown display command told from an unknown action?** Recommended: by the key `into` (section 4),
  as the v0 cases already assume. Alternatives: every command carries `kind => display | action`; or a
  fixed list of tags reserved for future actions. The `into` rule costs nothing, and a wrong guess is safe: an unknown
  action taken for display is skipped, and nothing is done.
- **CV-3. How does a reply tied to a region replace its content?** Recommended: the viewer empties the region when it
  accepts the reply. Alternative: the reply clears it itself (v0 does `clear` first in some replies and not
  others). The recommended way makes refresh and "latest wins" well defined and removes a way to get it wrong.
- **CV-4. Tables: paging and cells.** Recommended: no `table_rows` in version 1. A long table is paged by replacing
  a region with one page and links or buttons to the next and previous pages (as `events` does). Cells are plain
  text. Alternative: a named table and a `table_rows` command that appends to it, which conflicts with CV-3 and
  needs a name space for tables; and cells holding runs, which allows a link per row.
- **CV-5. Where does the reply to a button or a form go?** Recommended: the request may name `into`. With it, the reply
  is applied to that region (section 7). Without it, the reply starts a new render in the tab and a history
  entry. Going back to a render that came from a does-something request shows a note that it was the result of an
  action and is not asked again (requirement 12.3). v0 does not say.
- **CV-6. Links.** Recommended: full addresses only, no relative form. A link to the same network is followed as
  if typed. A link to another added network is treated as an outside link. Alternatives: allow a relative
  `name?args` meaning the same host; or forbid links to other networks.
- **CV-7. Is `goto` (moving to another address with no action by the person) in version 1?** Recommended: no. Links
  and buttons cover going to an address when the person acts. An automatic move needs its own loop and allowance
  rules for little gain. Requirement 6.7 lists "go to an address" as a behaviour; links satisfy it. If yes:
  first reply only, same network, look-only, one per reply, counted as an automatic request.
- **CV-8. Missing accessibility information.** Requirement 10.1 says "refused or shown with a visible mark".
  Recommended: an image with no `alt`, or a field or button with no label, refuses the command with a visible note
  (as the v0 cases do). A render whose first reply states no language is shown, the system language is assumed, and
  the details panel says so.
- **CV-9. A fault in a known command.** Recommended: a missing required key, a wrong type, a value out of range, an atom
  where text belongs, or invalid UTF-8 refuses that command only. Alternative: refuse the whole reply, which is stricter
  and makes one mistake blank a whole screen.
- **CV-10. A reply tied to a region that touches another region.** Recommended: refuse the whole reply, because it is
  either a bug or a reply trying to reach outside its place (requirement 7.2).
- **CV-11. Images.** Recommended: the image names the request for its parts (`source`), the viewer appends offset and
  length, a part reply is one binary; small images may come inline as `data`; PNG and JPEG only. Alternative: a fixed
  published name for parts (v0's `image_part`), which every network would have to export under that name.
- **CV-12. A refresh below the minimum interval.** Recommended: raise it to the minimum. Alternative: refuse the command.
- **CV-13. The longest a reply may be kept.** Recommended: 86400 seconds; more is treated as 86400.
- **CV-17. Name rules.** Recommended: names of 1 to 64 bytes; request names `[a-z0-9_]`. The same rule applies to the
  `name` of an address, which requirement 3.4 does not yet bound.

(CV-14 to CV-16 were considered and need no ruling: runs stay `{Tag, Text}` as in v0; a text field is one line in
version 1; the form's `name` key is dropped, since nothing used it.)

## 10. Changes from v0 (`testnet/data/vocab.py`)

- `form` loses `name`. `request` may carry `into` (CV-5).
- `table_rows` removed (CV-4); `samples` pages become pages that replace a region, with next and previous links.
- `image` gains `data` or `source` (CV-11); `gallery` and the `image_part` node change to match.
- `goto` removed (CV-7).
- Replies tied to a region stop starting with `clear` (CV-3): `nodes_table`, `clock`.
- `node` and `restart_node` write into `main` but are reached by a button in region `table`: the button gains
  `into` or the reply becomes a new render (CV-5).
- The description of `search_results` says the fields arrive as one map; since OI-17 they are a flat list.
