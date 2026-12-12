// files handed to kanae on the command line, or forwarded by a second instance,
// that the qml side has not opened yet (see PlayerController::open_pending).

use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant};

// explorer starts one process per selected file, so the files of one
// multi-selection arrive as separate requests this close together
const BURST: Duration = Duration::from_millis(700);

struct Pending {
    paths: Vec<String>,
    /// the waiting paths belong after the ones opened before them
    append: bool,
    first_push: Option<Instant>,
    last_push: Option<Instant>,
    /// last push of the batch handed out before
    prev_batch: Option<Instant>,
}

static PENDING: Mutex<Pending> = Mutex::new(Pending {
    paths: Vec::new(),
    append: false,
    first_push: None,
    last_push: None,
    prev_batch: None,
});

/// queue paths to open. `append` is set by a second instance that was started
/// while this one was still coming up, so both came from the same selection.
pub fn push(paths: Vec<String>, append: bool) {
    if paths.is_empty() {
        return;
    }
    let mut p = PENDING.lock().unwrap();
    let now = Instant::now();
    if p.paths.is_empty() {
        p.first_push = Some(now);
        p.append = append;
    }
    p.last_push = Some(now);
    p.paths.extend(paths);
}

/// the waiting paths, and whether they continue the previous batch rather
/// than replace it.
pub fn take() -> Option<(Vec<String>, bool)> {
    let mut p = PENDING.lock().unwrap();
    if p.paths.is_empty() {
        return None;
    }
    let close = match (p.prev_batch, p.first_push) {
        (Some(prev), Some(first)) => first.saturating_duration_since(prev) < BURST,
        _ => false,
    };
    let append = p.append || close;
    p.prev_batch = p.last_push;
    p.append = false;
    Some((std::mem::take(&mut p.paths), append))
}

/// the existing file and folder arguments, made absolute so a running instance
/// with another working directory can still open them.
pub fn from_args() -> Vec<String> {
    std::env::args_os()
        .skip(1)
        .filter(|a| !a.to_string_lossy().starts_with('-'))
        .filter_map(|a| std::path::absolute(Path::new(&a)).ok())
        .filter(|p| p.exists())
        .map(|p| p.to_string_lossy().into_owned())
        .collect()
}
