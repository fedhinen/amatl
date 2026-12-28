use serde::{Deserialize, Serialize};
use std::ops::Range;
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum Kind {
    Text,
    Heading { level: u8 },
    Bullet,
    Numbered,
    Todo { checked: bool },
    Toggle { open: bool },
    Callout,
    Quote,
    Divider,
    Table { rows: Vec<Vec<String>> },
    /// Legacy block-level link to note `target`; `Note::migrate` turns it into inline `[[target]]`.
    Relation { target: String },
}

impl Kind {
    /// Kinds whose Enter continues the same kind and whose empty Enter exits the list.
    pub fn is_list(&self) -> bool {
        matches!(self, Kind::Bullet | Kind::Numbered | Kind::Todo { .. } | Kind::Toggle { .. })
    }

    pub fn has_text(&self) -> bool {
        !matches!(self, Kind::Divider | Kind::Table { .. })
    }

    /// Kind of the block created by Enter after (or above) this one.
    pub fn continued(&self) -> Kind {
        match self {
            Kind::Bullet | Kind::Numbered => self.clone(),
            Kind::Todo { .. } => Kind::Todo { checked: false },
            _ => Kind::Text,
        }
    }

    pub fn new_table() -> Kind {
        Kind::Table { rows: vec![vec![String::new(); 3]; 2] }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Block {
    pub id: u64,
    pub kind: Kind,
    #[serde(default)]
    pub text: String,
    #[serde(default)]
    pub indent: u8,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Note {
    pub id: String,
    pub title: String,
    pub updated_at: u64,
    pub blocks: Vec<Block>,
}

pub fn now_millis() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

/// An inline link in block text: `[[#id]]`, optionally followed (directly or after one space) by `(caption)`.
#[derive(Debug, PartialEq)]
pub struct Link<'a> {
    pub token: Range<usize>,
    pub id: &'a str,
    /// Bytes of the caption including its parentheses; plain, editable text.
    pub caption: Option<Range<usize>>,
}

impl Link<'_> {
    /// The caption without its parentheses.
    pub fn caption_text<'t>(&self, text: &'t str) -> Option<&'t str> {
        self.caption.clone().map(|r| &text[r.start + 1..r.end - 1])
    }
}

/// Every inline link in `text`. The `#` sets stored ids apart from names typed by hand ("[[Proyecto]]").
// shortcut: a literal "[[#abc]]" typed by hand also counts as a link; escape it if that ever bites.
pub fn links(text: &str) -> Vec<Link<'_>> {
    let mut out = vec![];
    let mut from = 0;
    while let Some(i) = text[from..].find("[[#").map(|i| from + i) {
        let id_len = text[i + 3..].bytes().take_while(u8::is_ascii_alphanumeric).count();
        let end = i + 3 + id_len;
        if id_len == 0 || !text[end..].starts_with("]]") {
            from = i + 1;
            continue;
        }
        let after = end + 2;
        let open = if text[after..].starts_with('(') { Some(after) } else { text[after..].starts_with(" (").then_some(after + 1) };
        let caption = open.and_then(|o| text[o..].find(')').map(|c| o..o + c + 1));
        out.push(Link { token: i..after, id: &text[i + 3..end], caption });
        from = after;
    }
    out
}

/// `text` with every link token shown as its note's title ("Nota eliminada" when `title_of` has none).
pub fn expand(text: &str, title_of: impl Fn(&str) -> Option<String>) -> String {
    let mut out = String::new();
    let mut last = 0;
    for l in links(text) {
        out.push_str(&text[last..l.token.start]);
        out.push_str(&title_of(l.id).unwrap_or_else(|| "Nota eliminada".into()));
        last = l.token.end;
    }
    out + &text[last..]
}

/// Blocks of other notes linking to note `id`: (source id, source title, the link's caption or else
/// the raw block text).
pub fn incoming(notes: &[Note], id: &str) -> Vec<(String, String, String)> {
    notes
        .iter()
        .filter(|n| n.id != id)
        .flat_map(|n| {
            n.blocks.iter().filter_map(move |b| {
                let to_id: Vec<_> = links(&b.text).into_iter().filter(|l| l.id == id).collect();
                if to_id.is_empty() {
                    return None;
                }
                let caption = to_id.iter().find_map(|l| l.caption_text(&b.text)).unwrap_or(&b.text);
                Some((n.id.clone(), n.title.clone(), caption.to_string()))
            })
        })
        .collect()
}

/// Markdown shortcut typed at the start of a paragraph: (kind, prefix length in bytes).
pub fn markdown_prefix(text: &str) -> Option<(Kind, usize)> {
    // Any "N. " starts a numbered list (pasted lists carry 2., 3., …).
    let digits = text.bytes().take_while(u8::is_ascii_digit).count();
    if digits > 0 && text[digits..].starts_with(". ") {
        return Some((Kind::Numbered, digits + 2));
    }
    const PREFIXES: [&str; 12] = ["#### ", "### ", "## ", "# ", "- [ ] ", "- [x] ", "- ", "* ", "[] ", "[ ] ", "> ", "---"];
    let p = PREFIXES.into_iter().find(|p| text.starts_with(p))?;
    let kind = match p {
        "# " | "## " | "### " | "#### " => Kind::Heading { level: p.len() as u8 - 1 },
        "- [x] " => Kind::Todo { checked: true },
        "- " | "* " => Kind::Bullet,
        "[] " | "[ ] " | "- [ ] " => Kind::Todo { checked: false },
        "> " => Kind::Quote,
        _ => Kind::Divider,
    };
    Some((kind, p.len()))
}

/// A pasted line's markdown kind and remaining text. "---" counts only as the whole line.
fn markdown_line(line: &str) -> Option<(Kind, &str)> {
    let (kind, len) = markdown_prefix(line)?;
    (kind != Kind::Divider || line.len() == len).then(|| (kind, &line[len..]))
}

/// What the editor should do after Enter.
pub enum EnterResult {
    /// Focus block `idx` with the cursor at the start.
    Focus(usize),
    /// The block changed in place (kind/indent); keep focus where it is.
    Stay,
}

impl Note {
    pub fn new() -> Self {
        let mut note = Note { id: format!("{:x}", now_millis()), title: String::new(), updated_at: now_millis(), blocks: vec![] };
        note.blocks.push(note.block(Kind::Text, String::new(), 0));
        note
    }

    /// Turn legacy `Relation` blocks into text blocks with an inline link.
    pub fn migrate(&mut self) {
        for b in &mut self.blocks {
            if let Kind::Relation { target } = &b.kind {
                b.text = if b.text.is_empty() { format!("[[#{target}]]") } else { format!("[[#{target}]]({})", b.text) };
                b.kind = Kind::Text;
            }
        }
    }

    pub fn next_id(&self) -> u64 {
        self.blocks.iter().map(|b| b.id).max().unwrap_or(0) + 1
    }

    pub fn block(&self, kind: Kind, text: String, indent: u8) -> Block {
        Block { id: self.next_id(), kind, text, indent }
    }

    pub fn index_of(&self, id: u64) -> Option<usize> {
        self.blocks.iter().position(|b| b.id == id)
    }

    /// End (exclusive) of the block at `idx` plus every following block nested deeper than it.
    pub fn subtree_end(&self, idx: usize) -> usize {
        let indent = self.blocks[idx].indent;
        (idx + 1..self.blocks.len()).find(|&j| self.blocks[j].indent <= indent).unwrap_or(self.blocks.len())
    }

    /// Indices of blocks not hidden inside a closed toggle.
    pub fn visible(&self) -> Vec<usize> {
        let mut out = vec![];
        let mut hide_deeper_than: Option<u8> = None;
        for (i, b) in self.blocks.iter().enumerate() {
            if let Some(limit) = hide_deeper_than {
                if b.indent > limit {
                    continue;
                }
                hide_deeper_than = None;
            }
            out.push(i);
            if b.kind == (Kind::Toggle { open: false }) {
                hide_deeper_than = Some(b.indent);
            }
        }
        out
    }

    /// 1-based number of a numbered-list item, counting siblings at the same indent.
    pub fn number_for(&self, idx: usize) -> usize {
        let indent = self.blocks[idx].indent;
        let mut n = 1;
        for b in self.blocks[..idx].iter().rev() {
            if b.indent > indent {
                continue;
            }
            if b.indent < indent || b.kind != Kind::Numbered {
                break;
            }
            n += 1;
        }
        n
    }

    /// Enter pressed in block `idx` with the cursor at byte `offset`.
    pub fn enter(&mut self, idx: usize, offset: usize) -> EnterResult {
        let b = &self.blocks[idx];
        if b.kind.is_list() && b.text.is_empty() {
            let b = &mut self.blocks[idx];
            if b.indent > 0 {
                b.indent -= 1;
            } else {
                b.kind = Kind::Text;
            }
            return EnterResult::Stay;
        }
        if offset == 0 && !b.text.is_empty() {
            // Notion-style: Enter at the start pushes an empty paragraph above.
            let new = self.block(b.kind.continued(), String::new(), b.indent);
            self.blocks.insert(idx, new);
            return EnterResult::Focus(idx + 1);
        }
        let (kind, indent, at) = match &b.kind {
            Kind::Toggle { .. } => {
                self.blocks[idx].kind = Kind::Toggle { open: true };
                (Kind::Text, self.blocks[idx].indent + 1, idx + 1)
            }
            k if k.is_list() => (k.continued(), b.indent, self.subtree_end(idx)),
            k => (k.continued(), b.indent, idx + 1),
        };
        let tail = self.blocks[idx].text.split_off(offset);
        let new = self.block(kind, tail, indent);
        self.blocks.insert(at, new);
        EnterResult::Focus(at)
    }

    /// Backspace at the start of block `idx`. Returns (block to focus, cursor offset), if focus moves.
    pub fn backspace_at_start(&mut self, idx: usize) -> Option<(usize, usize)> {
        let b = &mut self.blocks[idx];
        if b.kind != Kind::Text {
            b.kind = Kind::Text;
            return None;
        }
        if b.indent > 0 {
            b.indent -= 1;
            return None;
        }
        let visible = self.visible();
        let pos = visible.iter().position(|&i| i == idx)?;
        let prev = *visible.get(pos.checked_sub(1)?)?;
        match self.blocks[prev].kind {
            Kind::Divider => {
                self.blocks.remove(prev);
                Some((idx - 1, 0))
            }
            Kind::Table { .. } => None,
            _ => {
                let text = self.blocks.remove(idx).text;
                let len = self.blocks[prev].text.len();
                self.blocks[prev].text.push_str(&text);
                Some((prev, len))
            }
        }
    }

    /// Paste several lines at byte `offset` of block `idx`: the first joins the block, the rest
    /// become new blocks, and the old tail follows the last line. Markdown prefixes ("# ", "- ",
    /// "1. ", "---"…) set the kind of new blocks, and of the block itself when it is an empty
    /// paragraph. Returns (last block, cursor).
    pub fn paste_lines(&mut self, idx: usize, offset: usize, lines: &[String]) -> (usize, usize) {
        let Some((first, rest)) = lines.split_first() else { return (idx, offset) };
        let tail = self.blocks[idx].text.split_off(offset);
        let (cont, indent) = (self.blocks[idx].kind.continued(), self.blocks[idx].indent);
        let b = &mut self.blocks[idx];
        match markdown_line(first) {
            Some((kind, text)) if b.kind == Kind::Text && b.text.is_empty() && tail.is_empty() => {
                b.kind = kind;
                b.text = text.to_string();
            }
            _ => b.text.push_str(first),
        }
        for (n, line) in rest.iter().enumerate() {
            let (kind, text) = markdown_line(line).unwrap_or((cont.clone(), line));
            let new = self.block(kind, text.to_string(), indent);
            self.blocks.insert(idx + 1 + n, new);
        }
        let mut last = idx + rest.len();
        // A divider can't hold the cursor or the tail: continue in a paragraph after it.
        if self.blocks[last].kind == Kind::Divider {
            let new = self.block(Kind::Text, String::new(), indent);
            last += 1;
            self.blocks.insert(last, new);
        }
        let cursor = self.blocks[last].text.len();
        self.blocks[last].text.push_str(&tail);
        (last, cursor)
    }

    /// Move block `id` with its nested children before block `before` (or to the end), taking the
    /// target's indent. No-op when the target is the block itself or one of its children.
    pub fn move_block(&mut self, id: u64, before: Option<u64>) {
        let Some(from) = self.index_of(id) else { return };
        let end = self.subtree_end(from);
        if before.is_some_and(|b| self.blocks[from..end].iter().any(|x| x.id == b)) {
            return;
        }
        let moved: Vec<Block> = self.blocks.drain(from..end).collect();
        let (at, indent) = match before.and_then(|b| self.index_of(b)) {
            Some(i) => (i, self.blocks[i].indent),
            None => (self.blocks.len(), 0),
        };
        let base = moved[0].indent;
        self.blocks.splice(at..at, moved.into_iter().map(|mut b| {
            b.indent = b.indent - base + indent;
            b
        }));
    }

    /// Tab / Shift-Tab: moves the block and its nested children together.
    pub fn indent(&mut self, idx: usize, deeper: bool) {
        let end = self.subtree_end(idx);
        let cur = self.blocks[idx].indent;
        if deeper {
            let max = if idx == 0 { 0 } else { self.blocks[idx - 1].indent + 1 };
            if cur >= max {
                return;
            }
        } else if cur == 0 {
            return;
        }
        for b in &mut self.blocks[idx..end] {
            b.indent = if deeper { b.indent + 1 } else { b.indent - 1 };
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn note(blocks: &[(Kind, &str, u8)]) -> Note {
        let mut n = Note { id: "t".into(), title: String::new(), updated_at: 0, blocks: vec![] };
        for (k, t, i) in blocks {
            let b = n.block(k.clone(), t.to_string(), *i);
            n.blocks.push(b);
        }
        n
    }

    #[test]
    fn enter_splits_and_continues_lists() {
        let mut n = note(&[(Kind::Bullet, "hola mundo", 0)]);
        assert!(matches!(n.enter(0, 4), EnterResult::Focus(1)));
        assert_eq!(n.blocks[0].text, "hola");
        assert_eq!(n.blocks[1].text, " mundo");
        assert_eq!(n.blocks[1].kind, Kind::Bullet);

        let mut n = note(&[(Kind::Heading { level: 1 }, "T", 0)]);
        n.enter(0, 1);
        assert_eq!(n.blocks[1].kind, Kind::Text);

        let mut n = note(&[(Kind::Todo { checked: true }, "x", 0)]);
        n.enter(0, 1);
        assert_eq!(n.blocks[1].kind, Kind::Todo { checked: false });
    }

    #[test]
    fn enter_on_empty_list_item_exits_list() {
        let mut n = note(&[(Kind::Bullet, "", 1)]);
        n.enter(0, 0);
        assert_eq!((n.blocks[0].indent, &n.blocks[0].kind), (0, &Kind::Bullet));
        n.enter(0, 0);
        assert_eq!(n.blocks[0].kind, Kind::Text);
    }

    #[test]
    fn enter_in_toggle_adds_child_and_opens() {
        let mut n = note(&[(Kind::Toggle { open: false }, "t", 0)]);
        n.enter(0, 1);
        assert_eq!(n.blocks[0].kind, Kind::Toggle { open: true });
        assert_eq!(n.blocks[1].indent, 1);
    }

    #[test]
    fn backspace_converts_outdents_then_merges() {
        let mut n = note(&[(Kind::Text, "ab", 0), (Kind::Quote, "cd", 1)]);
        assert_eq!(n.backspace_at_start(1), None);
        assert_eq!(n.blocks[1].kind, Kind::Text);
        assert_eq!(n.backspace_at_start(1), None);
        assert_eq!(n.blocks[1].indent, 0);
        assert_eq!(n.backspace_at_start(1), Some((0, 2)));
        assert_eq!(n.blocks.len(), 1);
        assert_eq!(n.blocks[0].text, "abcd");
    }

    #[test]
    fn backspace_removes_divider_but_never_table() {
        let mut n = note(&[(Kind::Divider, "", 0), (Kind::Text, "x", 0)]);
        assert_eq!(n.backspace_at_start(1), Some((0, 0)));
        assert_eq!(n.blocks.len(), 1);

        let mut n = note(&[(Kind::new_table(), "", 0), (Kind::Text, "x", 0)]);
        assert_eq!(n.backspace_at_start(1), None);
        assert_eq!(n.blocks.len(), 2);
    }

    #[test]
    fn closed_toggle_hides_children() {
        let n = note(&[
            (Kind::Toggle { open: false }, "t", 0),
            (Kind::Text, "child", 1),
            (Kind::Text, "grandchild", 2),
            (Kind::Text, "after", 0),
        ]);
        assert_eq!(n.visible(), vec![0, 3]);
    }

    #[test]
    fn numbering_restarts_and_skips_children() {
        let n = note(&[
            (Kind::Numbered, "a", 0),
            (Kind::Numbered, "a.1", 1),
            (Kind::Numbered, "b", 0),
            (Kind::Text, "p", 0),
            (Kind::Numbered, "c", 0),
        ]);
        assert_eq!([n.number_for(0), n.number_for(1), n.number_for(2), n.number_for(4)], [1, 1, 2, 1]);
    }

    #[test]
    fn indent_moves_subtree_and_is_bounded() {
        let mut n = note(&[(Kind::Text, "a", 0), (Kind::Toggle { open: true }, "t", 0), (Kind::Text, "c", 1)]);
        n.indent(1, true);
        assert_eq!([n.blocks[1].indent, n.blocks[2].indent], [1, 2]);
        n.indent(1, true); // can't go deeper than prev + 1
        assert_eq!(n.blocks[1].indent, 1);
        n.indent(0, true); // first block can't indent
        assert_eq!(n.blocks[0].indent, 0);
    }

    #[test]
    fn markdown_prefixes() {
        assert_eq!(markdown_prefix("## x"), Some((Kind::Heading { level: 2 }, 3)));
        assert_eq!(markdown_prefix("#### "), Some((Kind::Heading { level: 4 }, 5)));
        assert_eq!(markdown_prefix("- "), Some((Kind::Bullet, 2)));
        assert_eq!(markdown_prefix("[ ] "), Some((Kind::Todo { checked: false }, 4)));
        assert_eq!(markdown_prefix("---"), Some((Kind::Divider, 3)));
        assert_eq!(markdown_prefix("#x"), None);
        assert_eq!(markdown_prefix("12. x"), Some((Kind::Numbered, 4)));
        assert_eq!(markdown_prefix("- [ ] x"), Some((Kind::Todo { checked: false }, 6)));
        assert_eq!(markdown_prefix("2.x"), None);
    }

    #[test]
    fn paste_lines_splits_into_blocks() {
        let mut n = note(&[(Kind::Bullet, "abXY", 1), (Kind::Text, "z", 0)]);
        let lines: Vec<String> = ["1", "2", "3"].map(String::from).into();
        assert_eq!(n.paste_lines(0, 2, &lines), (2, 1));
        let texts: Vec<_> = n.blocks.iter().map(|b| (b.text.as_str(), b.indent)).collect();
        assert_eq!(texts, [("ab1", 1), ("2", 1), ("3XY", 1), ("z", 0)]);
        assert_eq!(n.blocks[2].kind, Kind::Bullet);
    }

    #[test]
    fn paste_markdown_lines_become_blocks() {
        let mut n = note(&[(Kind::Text, "", 0)]);
        let lines: Vec<String> = ["# h", "- a", "- [x] t", "2. n", "plain", "---"].map(String::from).into();
        assert_eq!(n.paste_lines(0, 0, &lines), (6, 0));
        let got: Vec<_> = n.blocks.iter().map(|b| (b.kind.clone(), b.text.as_str())).collect();
        assert_eq!(got, [
            (Kind::Heading { level: 1 }, "h"),
            (Kind::Bullet, "a"),
            (Kind::Todo { checked: true }, "t"),
            (Kind::Numbered, "n"),
            (Kind::Text, "plain"),
            (Kind::Divider, ""),
            (Kind::Text, ""),
        ]);
        // Into a non-empty block the first line stays literal; "---x" isn't a divider.
        let mut n = note(&[(Kind::Text, "ab", 0)]);
        n.paste_lines(0, 2, &["# x".into(), "---x".into()]);
        assert_eq!((n.blocks[0].text.as_str(), &n.blocks[1].kind, n.blocks[1].text.as_str()), ("ab# x", &Kind::Text, "---x"));
    }

    #[test]
    fn move_block_carries_subtree_and_reindents() {
        let mut n = note(&[(Kind::Text, "a", 0), (Kind::Toggle { open: true }, "t", 1), (Kind::Text, "c", 2), (Kind::Text, "d", 0)]);
        let (t, c, a, d) = (n.blocks[1].id, n.blocks[2].id, n.blocks[0].id, n.blocks[3].id);
        n.move_block(t, Some(c)); // into itself: no-op
        assert_eq!(n.blocks[1].id, t);
        n.move_block(t, None);
        let order: Vec<_> = n.blocks.iter().map(|b| (b.id, b.indent)).collect();
        assert_eq!(order, [(a, 0), (d, 0), (t, 0), (c, 1)]);
        n.move_block(d, Some(a));
        assert_eq!(n.blocks[0].id, d);
    }

    #[test]
    fn serde_round_trip_all_kinds() {
        let n = note(&[
            (Kind::Text, "t", 0),
            (Kind::Heading { level: 1 }, "h1", 0),
            (Kind::Heading { level: 4 }, "h4", 0),
            (Kind::Bullet, "b", 0),
            (Kind::Numbered, "n", 1),
            (Kind::Todo { checked: true }, "td", 0),
            (Kind::Toggle { open: false }, "tg", 0),
            (Kind::Callout, "c", 0),
            (Kind::Quote, "q", 0),
            (Kind::Divider, "", 0),
            (Kind::Table { rows: vec![vec!["a".into(), "ñ".into()]] }, "", 0),
            (Kind::Relation { target: "abc".into() }, "depende de", 0),
        ]);
        let json = serde_json::to_string(&n).unwrap();
        assert_eq!(serde_json::from_str::<Note>(&json).unwrap(), n);
    }

    #[test]
    fn incoming_lists_inline_links_from_other_notes() {
        let mut a = note(&[
            (Kind::Text, "usa [[#b]]", 0),
            (Kind::Text, "x [[b]]", 0),
            (Kind::Text, "[[#c]](no)", 0),
            (Kind::Bullet, "cita [[#b]] y [[#b]] (depende de)", 0),
        ]);
        a.id = "a".into();
        a.title = "A".into();
        let mut b = note(&[(Kind::Text, "yo mismo [[#b]]", 0)]);
        b.id = "b".into();
        let got = incoming(&[a, b], "b");
        let s = |x: &str| x.to_string();
        assert_eq!(got, [(s("a"), s("A"), s("usa [[#b]]")), (s("a"), s("A"), s("depende de"))]);
    }

    #[test]
    fn links_and_expand() {
        let t = "ñ [[#ab1]](usa) [[#c]] (cita) [[#d]]  (no) [[#e]](abierto [[ab1]] [[#]] [[[#f]] fin";
        let got: Vec<_> = links(t).into_iter().map(|l| (&t[l.token.clone()], l.id, l.caption_text(t))).collect();
        assert_eq!(got, [
            ("[[#ab1]]", "ab1", Some("usa")),
            ("[[#c]]", "c", Some("cita")),
            ("[[#d]]", "d", None),
            ("[[#e]]", "e", None),
            ("[[#f]]", "f", None),
        ]);
        let title = |id: &str| (id == "ab1").then(|| "Proyecto".to_string());
        assert_eq!(expand("ver [[#ab1]](usa) y [[#zz]]", title), "ver Proyecto(usa) y Nota eliminada");
    }

    #[test]
    fn migrate_turns_relation_blocks_into_links() {
        let mut n = note(&[(Kind::Relation { target: "b".into() }, "depende", 1), (Kind::Relation { target: "c".into() }, "", 0)]);
        n.migrate();
        let got: Vec<_> = n.blocks.iter().map(|b| (b.kind.clone(), b.text.as_str(), b.indent)).collect();
        assert_eq!(got, [(Kind::Text, "[[#b]](depende)", 1), (Kind::Text, "[[#c]]", 0)]);
    }
}
