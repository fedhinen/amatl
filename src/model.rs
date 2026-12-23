use serde::{Deserialize, Serialize};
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
        ]);
        let json = serde_json::to_string(&n).unwrap();
        assert_eq!(serde_json::from_str::<Note>(&json).unwrap(), n);
    }
}
