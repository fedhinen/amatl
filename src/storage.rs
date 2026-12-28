use crate::model::Note;
use std::{fs, io, path::{Path, PathBuf}};

pub fn notes_dir() -> PathBuf {
    let home = std::env::var_os("HOME").unwrap_or_default();
    PathBuf::from(home).join("Library/Application Support/amatl/notes")
}

/// Loads every `*.json` note in `dir`, newest first. Unreadable files are skipped, never deleted.
pub fn load_all(dir: &Path) -> Vec<Note> {
    let Ok(entries) = fs::read_dir(dir) else { return vec![] };
    let mut notes: Vec<Note> = entries
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|e| e == "json"))
        .filter_map(|p| match fs::read(&p).map_err(|e| e.to_string()).and_then(|b| serde_json::from_slice(&b).map_err(|e| e.to_string())) {
            Ok(mut note) => {
                Note::migrate(&mut note);
                Some(note)
            }
            Err(e) => {
                eprintln!("amatl: no se pudo leer {}: {e}", p.display());
                None
            }
        })
        .collect();
    notes.sort_by(|a: &Note, b: &Note| b.updated_at.cmp(&a.updated_at));
    notes
}

/// Atomic write (temp file + rename) so a crash mid-save never leaves a truncated note.
pub fn save(dir: &Path, note: &Note) -> io::Result<()> {
    fs::create_dir_all(dir)?;
    let path = dir.join(format!("{}.json", note.id));
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, serde_json::to_vec_pretty(note)?)?;
    fs::rename(tmp, path)
}

pub fn delete(dir: &Path, id: &str) -> io::Result<()> {
    match fs::remove_file(dir.join(format!("{id}.json"))) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        r => r,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn save_load_delete() {
        let dir = std::env::temp_dir().join(format!("amatl-test-{}", std::process::id()));
        let mut a = Note::new();
        a.id = "a".into();
        a.updated_at = 1;
        a.title = "Primera".into();
        let mut b = Note::new();
        b.id = "b".into();
        b.updated_at = 2;
        save(&dir, &a).unwrap();
        save(&dir, &b).unwrap();
        fs::write(dir.join("roto.json"), "{").unwrap();

        let loaded = load_all(&dir);
        assert_eq!(loaded, vec![b.clone(), a.clone()]);

        delete(&dir, "a").unwrap();
        delete(&dir, "a").unwrap();
        assert_eq!(load_all(&dir), vec![b]);
        assert!(dir.join("roto.json").exists());
        fs::remove_dir_all(dir).unwrap();
    }
}
